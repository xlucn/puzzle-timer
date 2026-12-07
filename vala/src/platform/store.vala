//! Persistence for sessions and their solves — the Vala port of
//! `src/platform/store.rs`.
//!
//! The OS/IO layer (invariant 2): file access and the XDG environment live
//! here, never in `core`. The XDG data directory is read from `XDG_DATA_HOME`
//! when it is absolute (per the spec a relative value is ignored), otherwise
//! `~/.local/share`.
//!
//! Layout:
//!
//! ```text
//!   ~/.local/share/puzzle-timer/prefs.json               app settings
//!   ~/.local/share/puzzle-timer/sessions/_index.json     which sessions exist + which is active
//!   ~/.local/share/puzzle-timer/sessions/default.json    one file of solves per session
//! ```
//!
//! The index is the source of truth for names and the active session; each
//! session file keeps the original shape (`{version: 1, solves}`), so a
//! pre-index `default.json` *is* the migration — a missing index is rebuilt
//! from whatever session files are on disk, which is also the recovery path
//! when an index is corrupted or hand-edited. `_index.json` cannot be mistaken
//! for a session file: generated ids never start with `_`.
//!
//! Writes are atomic — the bytes go to `<file>.tmp` first and are renamed over
//! the target, so a crash mid-write can never truncate a session. Solves are
//! also queued: `schedule_save()` serialises *now* and `flush()` writes
//! whatever is pending, so a solve every few seconds does not deserve a write
//! each time and a solve recorded a millisecond before quitting still
//! survives. Saves are tracked per file, so switching sessions cannot make one
//! session's queued write land in another's file.
//!
//! A file that cannot be parsed is moved aside (`*.corrupt-<timestamp>`) and
//! reported instead of being overwritten — losing a whole session silently
//! would be the worst possible failure for a timer.

namespace PuzzleTimer.Platform {

    using PuzzleTimer.Core;

    /// Bumped only when a session file's shape changes incompatibly.
    public const uint64 SESSION_FILE_VERSION = 1;
    /// Bumped only when the index shape changes incompatibly.
    public const uint64 INDEX_FILE_VERSION = 1;

    private const string APP_DIR = "puzzle-timer";
    private const string SESSION_SUBDIR = "sessions";
    private const string INDEX_FILE = "_index.json";
    private const string PREFERENCES_FILE = "prefs.json";
    private const string DEFAULT_SESSION = "default";

    /// Coalesces the writes that arrive while a solve is being recorded.
    public const uint SAVE_DELAY_MS = 250;

    /// Solves read from disk.
    public class LoadResult : GLib.Object {
        /// Solves read from disk — empty when there is no file (or it was
        /// unreadable).
        public Solve[] solves = {};
        /// Human-readable note when the file had to be moved aside or partly
        /// skipped.
        public string? notice = null;
    }

    public class IndexResult : GLib.Object {
        /// The sessions on disk, possibly rebuilt from the session files.
        public SessionEntry[] sessions = {};
        /// The session to open first; null only when there are no session
        /// files at all.
        public string? active_id = null;
        /// Human-readable note when the index had to be rebuilt or partly
        /// skipped.
        public string? notice = null;
        /// True when the list came from the session files rather than a
        /// readable index, so the caller has to write the rebuilt one back.
        public bool rebuilt = false;
    }

    public class PreferencesResult : GLib.Object {
        /// Preferences from disk, field-validated; defaults when there is no
        /// file.
        public Preferences preferences;
        /// Human-readable note when the file had to be moved aside.
        public string? notice = null;

        public PreferencesResult () {
            preferences = new Preferences ();
        }
    }

    /// The store for one XDG data home.
    public class Store : GLib.Object {
        private string home;
        /// Absolute file path → serialised JSON, one entry per file with an
        /// unsaved change.
        private GLib.HashTable<string, string> pending;

        /// The store at the user's XDG data home.
        public Store () {
            this.with_data_home (xdg_data_home ());
        }

        /// The store rooted at `data_home` — the tests' seam.
        public Store.with_data_home (string home) {
            this.home = home;
            this.pending = new GLib.HashTable<string, string> (
                GLib.str_hash, GLib.str_equal
            );
        }

        public string data_home () {
            return home;
        }

        private string app_dir () {
            return GLib.Path.build_filename (home, APP_DIR);
        }

        public string sessions_dir () {
            return GLib.Path.build_filename (app_dir (), SESSION_SUBDIR);
        }

        /// Absolute path of the index that lists the sessions.
        public string index_path () {
            return GLib.Path.build_filename (sessions_dir (), INDEX_FILE);
        }

        /// Absolute path of the preferences file (app-wide, next to
        /// `sessions/`).
        public string preferences_path () {
            return GLib.Path.build_filename (app_dir (), PREFERENCES_FILE);
        }

        /// Absolute path of one session's solve file; null for a malformed id.
        public string? session_file_path (string id) {
            if (!valid_id (id)) {
                return null;
            }
            return GLib.Path.build_filename (
                sessions_dir (), id + ".json"
            );
        }

        /// Read one session's solves. Missing file → no solves and no notice
        /// (a session can exist without a file until its first solve);
        /// anything else that cannot be understood is moved aside and
        /// reported.
        public LoadResult load_session (string id) {
            var result = new LoadResult ();
            var file = session_file_path (id);
            if (file == null) {
                result.notice = "invalid session id: \"%s\"".printf (id);
                return result;
            }

            string raw;
            try {
                GLib.FileUtils.get_contents (file, out raw);
            } catch (GLib.FileError error) {
                if (error.code != GLib.FileError.NOENT) {
                    result.notice = "%s could not be read: %s".printf (
                        file, error.message
                    );
                }
                return result;
            }

            var parsed = parse_json (raw);
            if (parsed == null) {
                result.notice = quarantine (file, "not valid JSON");
                return result;
            }
            if (parsed.get_node_type () != Json.NodeType.OBJECT) {
                result.notice = quarantine (file, "unrecognised format");
                return result;
            }
            var object = parsed.get_object ();
            if (json_int (object.get_member ("version"))
                != (int64) SESSION_FILE_VERSION) {
                result.notice = quarantine (file, "unrecognised format");
                return result;
            }
            var entries_node = object.get_member ("solves");
            if (entries_node == null
                || entries_node.get_node_type () != Json.NodeType.ARRAY) {
                result.notice = quarantine (file, "unrecognised format");
                return result;
            }

            uint skipped = 0;
            Solve[] solves = {};
            var elements = entries_node.get_array ().get_elements ();
            if (elements != null) {
                foreach (var entry in elements) {
                    var solve = solve_from (entry);
                    if (solve == null) {
                        skipped++;
                    } else {
                        solves += (!) solve;
                    }
                }
            }
            result.solves = solves;
            if (skipped > 0) {
                result.notice = "%s: skipped %u unreadable solve(s)".printf (
                    file, skipped
                );
            }
            return result;
        }

        /// Read the index. A missing index means "start from the files" (fresh
        /// install or the pre-index layout); anything else that cannot be
        /// understood is moved aside and reported, then the files are used
        /// anyway.
        public IndexResult load_index () {
            var file = index_path ();

            string raw;
            try {
                GLib.FileUtils.get_contents (file, out raw);
            } catch (GLib.FileError error) {
                if (error.code == GLib.FileError.NOENT) {
                    // A missing index is the pre-index layout or a fresh
                    // install; the files are the truth and the caller writes
                    // the rebuilt index.
                    return rebuilt_index (null);
                }
                return rebuilt_index ("%s could not be read: %s".printf (
                    file, error.message
                ));
            }

            var parsed = parse_json (raw);
            if (parsed == null) {
                return rebuilt_index (quarantine (file, "not valid JSON"));
            }
            if (parsed.get_node_type () != Json.NodeType.OBJECT) {
                return rebuilt_index (quarantine (file, "unrecognised format"));
            }
            var object = parsed.get_object ();
            if (json_int (object.get_member ("version"))
                != (int64) INDEX_FILE_VERSION) {
                return rebuilt_index (quarantine (file, "unrecognised format"));
            }
            var entries_node = object.get_member ("sessions");
            if (entries_node == null
                || entries_node.get_node_type () != Json.NodeType.ARRAY) {
                return rebuilt_index (quarantine (file, "unrecognised format"));
            }

            var result = new IndexResult ();
            var seen = new GLib.HashTable<string, string> (
                GLib.str_hash, GLib.str_equal
            );
            SessionEntry[] sessions = {};
            uint skipped = 0;
            var elements = entries_node.get_array ().get_elements ();
            if (elements != null) {
                foreach (var entry in elements) {
                    var candidate = entry_from (entry);
                    if (candidate == null) {
                        skipped++;
                        continue;
                    }
                    var item = (!) candidate;
                    if (seen.contains (item.id)) {
                        skipped++;
                        continue;
                    }
                    seen.insert (item.id, item.id);
                    sessions += item;
                }
            }
            result.sessions = sessions;

            if (sessions.length == 0) {
                return rebuilt_index (
                    "%s listed no usable sessions; rebuilt from the files on disk".printf (
                        file
                    )
                );
            }

            var active_node = object.get_member ("active");
            string? active = active_node == null
                ? null
                : json_string (active_node);
            string? known_active = null;
            if (active != null) {
                if (seen.contains (active)) {
                    known_active = active;
                }
            }
            result.active_id = known_active != null
                ? known_active
                : sessions[0].id;
            if (skipped > 0) {
                result.notice = "%s: skipped %u unreadable session(s)".printf (
                    file, skipped
                );
            }
            // A dropped active id or a skipped entry leaves a file that does
            // not describe what the app is showing, so write it back.
            result.rebuilt = skipped > 0 || known_active == null;
            return result;
        }

        /// Use the session files as the index, marked for writing back.
        private IndexResult rebuilt_index (string? notice) {
            var result = new IndexResult ();
            rebuild_from_files (out result.sessions, out result.active_id);
            result.notice = notice;
            result.rebuilt = true;
            return result;
        }

        /// Write the index now. Rare — only create / rename / delete / switch
        /// change it — so there is nothing to debounce, and an immediate
        /// atomic write means a crash right after deleting a session cannot
        /// leave a ghost entry behind.
        public void save_index (SessionEntry[] sessions, string? active_id) {
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("version");
            builder.add_int_value ((int64) INDEX_FILE_VERSION);
            builder.set_member_name ("active");
            if (active_id == null) {
                builder.add_null_value ();
            } else {
                builder.add_string_value (active_id);
            }
            builder.set_member_name ("sessions");
            builder.begin_array ();
            foreach (var entry in sessions) {
                builder.begin_object ();
                builder.set_member_name ("id");
                builder.add_string_value (entry.id);
                builder.set_member_name ("name");
                builder.add_string_value (entry.name);
                if (entry.scramble_type != null) {
                    builder.set_member_name ("scrambleType");
                    builder.add_string_value (entry.scramble_type);
                }
                builder.end_object ();
            }
            builder.end_array ();
            builder.end_object ();
            write_atomically (index_path (), document (builder));
        }

        /// Read the preferences. A missing file means "defaults"; anything
        /// else that cannot be understood is moved aside and reported, then
        /// the defaults are used anyway. Field-level validation happens in
        /// core.
        public PreferencesResult load_preferences () {
            var result = new PreferencesResult ();
            var file = preferences_path ();

            string raw;
            try {
                GLib.FileUtils.get_contents (file, out raw);
            } catch (GLib.FileError error) {
                if (error.code != GLib.FileError.NOENT) {
                    result.notice = "%s could not be read: %s".printf (
                        file, error.message
                    );
                }
                return result;
            }

            var parsed = parse_json (raw);
            if (parsed == null) {
                result.notice = quarantine (file, "not valid JSON");
                return result;
            }
            if (parsed.get_node_type () != Json.NodeType.OBJECT) {
                result.notice = quarantine (file, "unrecognised format");
                return result;
            }
            var object = parsed.get_object ();
            if (json_int (object.get_member ("version"))
                != (int64) PREFERENCES_FILE_VERSION) {
                result.notice = quarantine (file, "unrecognised format");
                return result;
            }

            result.preferences = normalize_preferences (parsed);
            return result;
        }

        /// Write the preferences now. A few dozen bytes, changed only when the
        /// user moves a setting — nothing to debounce.
        public void save_preferences (Preferences preferences) {
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("version");
            builder.add_int_value ((int64) PREFERENCES_FILE_VERSION);
            build_preferences (builder, preferences);
            builder.end_object ();
            write_atomically (preferences_path (), document (builder));
        }

        /// Serialise now, write on the next `flush()` — keyed by session id,
        /// so the queued bytes belong to the session they were serialised from
        /// even if another one is active by the time the UI's timer fires.
        /// Serialising eagerly matters: the session keeps changing while the
        /// clock runs, and the JSON that gets written must describe the state
        /// the listener saw.
        public void schedule_save (string id, Solve[] solves) {
            var file = session_file_path (id);
            if (file == null) {
                stderr.printf ("[store] invalid session id: \"%s\"\n", id);
                return;
            }
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("version");
            builder.add_int_value ((int64) SESSION_FILE_VERSION);
            builder.set_member_name ("solves");
            builder.begin_array ();
            foreach (var solve in solves) {
                add_solve (builder, solve);
            }
            builder.end_array ();
            builder.end_object ();
            pending.insert (file, document (builder));
        }

        /// Whether anything is queued — the UI's debounce timer can stop when
        /// not.
        public bool has_pending () {
            return pending.size () > 0;
        }

        /// Write every pending change immediately. Safe when nothing is
        /// pending. A failed write keeps its entry: it is retried at the next
        /// flush rather than dropping the solve that produced it.
        public void flush () {
            var files = new GLib.GenericArray<string> ();
            foreach (var file in pending.get_keys ()) {
                files.add (file);
            }
            foreach (var file in files) {
                var data = pending.lookup (file);
                if (data != null && write_atomically (file, data)) {
                    pending.remove (file);
                }
            }
        }

        /// Forget any queued write for a session — used before its file goes
        /// away.
        public void drop_pending (string id) {
            var file = session_file_path (id);
            if (file != null) {
                pending.remove (file);
            }
        }

        /// Delete a session's file. The queued write is dropped first: a save
        /// that was scheduled a moment before the delete would otherwise
        /// resurrect the file and leave an orphan the index no longer knows
        /// about.
        public void delete_session_file (string id) {
            var file = session_file_path (id);
            if (file == null) {
                return;
            }
            drop_pending (id);
            if (GLib.FileUtils.remove (file) != 0
                && !GLib.FileUtils.test (file, GLib.FileTest.EXISTS)) {
                // A missing file is the same as a deleted one.
                return;
            }
        }

        /// Rebuild the session list from the files themselves. This is both
        /// the first-run path (no index yet — including the pre-index single
        /// `default.json`) and the recovery path after an index was
        /// quarantined: solves are never lost because a list of them broke.
        /// Names fall back to a humanised id, which is the best a file name
        /// can offer.
        private void rebuild_from_files (out SessionEntry[] sessions,
                                         out string? active_id) {
            sessions = {};
            active_id = null;

            var names = new GLib.GenericArray<string> ();
            try {
                var dir = GLib.Dir.open (sessions_dir (), 0);
                while (true) {
                    var name = dir.read_name ();
                    if (name == null) {
                        break;
                    }
                    names.add (name);
                }
            } catch (GLib.FileError error) {
                if (error.code != GLib.FileError.NOENT) {
                    stderr.printf ("[store] could not list %s: %s\n",
                                   sessions_dir (), error.message);
                }
                return;
            }

            var ids = new GLib.GenericArray<string> ();
            foreach (var name in names) {
                var id = session_id_from_file_name (name);
                if (id != null) {
                    ids.add (id);
                }
            }
            ids.sort ((left, right) => GLib.strcmp (left, right));

            SessionEntry[] entries = {};
            foreach (var id in ids) {
                entries += new SessionEntry (id, human_name (id));
            }
            sessions = entries;
            var has_default = false;
            foreach (var entry in entries) {
                if (entry.id == DEFAULT_SESSION) {
                    has_default = true;
                    break;
                }
            }
            if (has_default) {
                active_id = DEFAULT_SESSION;
            } else if (entries.length > 0) {
                active_id = entries[0].id;
            }
        }

        /// Atomic: bytes to `<file>.tmp`, then renamed over the target.
        private bool write_atomically (string file, string data) {
            var temp = file + ".tmp";
            var parent = GLib.Path.get_dirname (file);
            if (parent != "" && parent != ".") {
                GLib.DirUtils.create_with_parents (parent, 0755);
            }
            try {
                GLib.FileUtils.set_contents (temp, data);
                if (GLib.FileUtils.rename (temp, file) == 0) {
                    return true;
                }
                GLib.FileUtils.remove (temp);
                stderr.printf ("[store] could not write %s\n", file);
                return false;
            } catch (GLib.FileError error) {
                GLib.FileUtils.remove (temp);
                stderr.printf ("[store] could not write %s: %s\n",
                               file, error.message);
                return false;
            }
        }
    }

    /// `XDG_DATA_HOME` when absolute, otherwise the platform's user-data
    /// directory.
    private string xdg_data_home () {
        var xdg = GLib.Environment.get_variable ("XDG_DATA_HOME");
        if (xdg != null && xdg != "" && GLib.Path.is_absolute (xdg)) {
            return xdg;
        }
        var home = GLib.Environment.get_variable ("HOME");
        if (home != null && home != "") {
            return GLib.Path.build_filename (home, ".local", "share");
        }
        return ".";
    }

    /// Ids are generated by `core/session_library`, but they come back off
    /// disk too (the rebuild path reads file names), so they are validated
    /// before they are ever joined into a path: no separators, no dots, no
    /// case tricks.
    private bool valid_id (string id) {
        if (id.length == 0 || id.length > 64) {
            return false;
        }
        var first = id[0];
        if (!((first >= 'a' && first <= 'z')
              || (first >= '0' && first <= '9'))) {
            return false;
        }
        for (int i = 1; i < id.length; i++) {
            var ch = id[i];
            if (!((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')
                  || ch == '-')) {
                return false;
            }
        }
        return true;
    }

    /// Exactly the shape `rebuild_from_files` accepts as a session file name.
    private string? session_id_from_file_name (string name) {
        if (!name.has_suffix (".json")) {
            return null;
        }
        var id = name.substring (0, name.length - ".json".length);
        return valid_id (id) ? id : null;
    }

    /// A JSON number as a double, whichever numeric type the parser chose.
    private double? json_number (Json.Node? node) {
        if (node == null || node.get_node_type () != Json.NodeType.VALUE) {
            return null;
        }
        var value_type = node.get_value_type ();
        if (value_type == typeof (int64)) {
            return (double) node.get_int ();
        }
        if (value_type == typeof (double)) {
            return node.get_double ();
        }
        return null;
    }

    /// A JSON integer, rejecting doubles and booleans.
    private int64? json_int (Json.Node? node) {
        if (node == null || node.get_node_type () != Json.NodeType.VALUE
            || node.get_value_type () != typeof (int64)) {
            return null;
        }
        return node.get_int ();
    }

    /// A JSON string, rejecting every other value type.
    private string? json_string (Json.Node? node) {
        if (node == null || node.get_node_type () != Json.NodeType.VALUE
            || node.get_value_type () != typeof (string)) {
            return null;
        }
        return node.get_string ();
    }

    private Json.Node? parse_json (string raw) {
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (raw);
        } catch (GLib.Error error) {
            return null;
        }
        var root = parser.get_root ();
        return root == null ? null : root.copy ();
    }

    /// One solve as it may legally appear in a session file.
    private Solve? solve_from (Json.Node value) {
        if (value.get_node_type () != Json.NodeType.OBJECT) {
            return null;
        }
        var object = value.get_object ();

        var id_node = json_int (object.get_member ("id"));
        if (id_node == null || id_node < 0) {
            return null;
        }
        var time_node = json_number (object.get_member ("timeMs"));
        if (time_node == null) {
            return null;
        }
        double time_ms = (!) time_node;
        if (!time_ms.is_finite () || time_ms < 0) {
            return null;
        }
        var scramble = json_string (object.get_member ("scramble"));
        var scramble_type = json_string (object.get_member ("scrambleType"));
        if (scramble == null || scramble_type == null) {
            return null;
        }
        var created_node = json_number (object.get_member ("createdAtMs"));
        if (created_node == null) {
            return null;
        }
        double created_at_ms = (!) created_node;
        if (!created_at_ms.is_finite ()) {
            return null;
        }

        // Both fields are optional, so absent is always fine (files written
        // before they existed). A present one must be of the exact shape the
        // rest of the app assumes — an unrecognised penalty would silently
        // become "OK" in the statistics, and an unbounded comment could not be
        // shown meaningfully, so both reject the whole solve and it is skipped
        // with a notice.
        Penalty? penalty = null;
        if (object.has_member ("penalty")) {
            var text = json_string (object.get_member ("penalty"));
            if (text == null) {
                return null;
            }
            penalty = Penalty.from_json (text);
            if (penalty == null) {
                return null;
            }
        }
        string? comment = null;
        if (object.has_member ("comment")) {
            var text = json_string (object.get_member ("comment"));
            if (text == null || text.char_count () > MAX_COMMENT_LENGTH) {
                return null;
            }
            comment = text;
        }

        var solve = new Solve ();
        solve.id = (uint64) (!) id_node;
        solve.time_ms = time_ms;
        solve.scramble = (!) scramble;
        solve.scramble_type = (!) scramble_type;
        solve.created_at_ms = created_at_ms;
        solve.penalty = penalty;
        solve.comment = comment;
        return solve;
    }

    /// A session entry as it may legally appear in the index.
    private SessionEntry? entry_from (Json.Node value) {
        if (value.get_node_type () != Json.NodeType.OBJECT) {
            return null;
        }
        var object = value.get_object ();
        var id = json_string (object.get_member ("id"));
        if (id == null || !valid_id (id)) {
            return null;
        }
        var name = json_string (object.get_member ("name"));
        if (name == null) {
            return null;
        }
        var trimmed = name.strip ();
        if (trimmed == "" || trimmed.char_count () > MAX_NAME_LENGTH) {
            return null;
        }
        // Optional, and shape-checked at load: the index is hand-editable, and
        // a non-string here must not reach the dropdowns.
        string? scramble_type = null;
        var type_node = object.get_member ("scrambleType");
        if (type_node != null) {
            var text = json_string (type_node);
            if (text != null && text != "") {
                scramble_type = text;
            }
        }
        return new SessionEntry (id, trimmed, scramble_type);
    }

    /// 'meet-weekly' → 'Meet weekly' — what a recovered session is called.
    private string human_name (string id) {
        var words = id.replace ("-", " ");
        if (words == "") {
            return words;
        }
        unichar first;
        var offset = 0;
        words.get_next_char (ref offset, out first);
        return first.toupper ().to_string () + words.substring (offset);
    }

    private string quarantine (string file, string why) {
        var millis = (int64) (GLib.get_real_time () / 1000);
        var backup = "%s.corrupt-%s".printf (file, millis.to_string ());
        if (GLib.FileUtils.rename (file, backup) == 0) {
            return "%s was %s; moved to %s".printf (file, why, backup);
        }
        return "%s was %s and could not be moved aside".printf (file, why);
    }

    /// A JSON number the way JavaScript's `JSON.stringify` writes it: whole
    /// numbers as integers, the rest as doubles.
    private void add_number (Json.Builder builder, double value) {
        if (value.is_finite () && value == Math.floor (value)
            && Math.fabs (value) < 9007199254740992.0) {
            builder.add_int_value ((int64) value);
        } else if (value.is_finite ()) {
            builder.add_double_value (value);
        } else {
            builder.add_null_value ();
        }
    }

    private void add_solve (Json.Builder builder, Solve solve) {
        builder.begin_object ();
        builder.set_member_name ("id");
        builder.add_int_value ((int64) solve.id);
        builder.set_member_name ("timeMs");
        add_number (builder, solve.time_ms);
        builder.set_member_name ("scramble");
        builder.add_string_value (solve.scramble);
        builder.set_member_name ("scrambleType");
        builder.add_string_value (solve.scramble_type);
        builder.set_member_name ("createdAtMs");
        add_number (builder, solve.created_at_ms);
        if (solve.penalty != null) {
            builder.set_member_name ("penalty");
            builder.add_string_value (solve.penalty.to_json ());
        }
        if (solve.comment != null) {
            builder.set_member_name ("comment");
            builder.add_string_value (solve.comment);
        }
        builder.end_object ();
    }

    private string document (Json.Builder builder) {
        return pretty_document (builder.get_root ());
    }
}
