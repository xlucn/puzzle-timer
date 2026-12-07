//! The list of sessions *around* the solve lists — the Vala port of
//! `src/core/session_library.rs`.
//!
//! The library owns only metadata (`id` + `name` + the session's scramble
//! type) and which entry is active; the solves themselves stay in `Session` and
//! on disk, so everything below is unit-testable.
//!
//! Identity vs. display:
//!   - `id` is the file name (`sessions/<id>.json`), so it is stable forever:
//!     renaming a session changes `name` only, and the file is never touched.
//!     It is derived from the name, lowercase and hyphenated ('Meet weekly' →
//!     'meet-weekly'), with a numeric suffix when that collides.
//!   - `name` is what the UI shows. Names are unique case-insensitively — the
//!     header lists them as a radio group, and two "Practice" rows would make
//!     that list useless.
//!
//! Invariant: the library is never empty. A fresh install constructs it with no
//! entries at all and gets a 'Default' session, so callers can always read
//! `active`; the last session cannot be deleted.
//!
//! Every mutation emits — `create()` emits created *and* switched, because a
//! new session also becomes the active one — and listeners are expected to do
//! one idempotent re-render per change rather than branching on the kind.

namespace PuzzleTimer.Core {

    /// One session as the index on disk knows it.
    public class SessionEntry : GLib.Object {
        /// File id: lowercase, hyphenated, unique, never changes.
        public string id;
        /// Display name: trimmed, non-empty, unique case-insensitively.
        public string name;
        /// The scramble type this session solves (e.g. `"444wca"`); null means
        /// the app default. Remembered per session so switching restores the
        /// type dropdown.
        public string? scramble_type;

        public SessionEntry (string id, string name, string? scramble_type = null) {
            this.id = id;
            this.name = name;
            this.scramble_type = scramble_type;
        }
    }

    public class LibraryChange : GLib.Object {
        public enum Kind {
            CREATED,
            RENAMED,
            DELETED,
            SWITCHED,
            /// The session's scramble type changed (the index save persists it).
            RETYPED,
            /// The entries were reordered; the index save persists the new
            /// order.
            REORDERED,
        }

        public Kind kind;
        /// Created/renamed/deleted/retyped entry, when the change carries one.
        public SessionEntry? entry;
        public string? id;
        public string? previous_id;

        public LibraryChange (Kind kind, SessionEntry? entry = null,
                              string? id = null, string? previous_id = null) {
            this.kind = kind;
            this.entry = entry;
            this.id = id;
            this.previous_id = previous_id;
        }
    }

    /// Why a display name cannot be used (`except_id` aside).
    public enum NameError {
        EMPTY,
        LONG,
        DUPLICATE,
    }

    /// Long enough for a real name, short enough for the header button.
    public const uint MAX_NAME_LENGTH = 40;

    /// Used when a name slugifies to nothing (e.g. a purely non-Latin name).
    private const string FALLBACK_SLUG = "session";

    private bool is_mark (unichar ch) {
        var kind = ch.type ();
        return kind == GLib.UnicodeType.NON_SPACING_MARK
            || kind == GLib.UnicodeType.ENCLOSING_MARK
            || kind == GLib.UnicodeType.SPACING_MARK;
    }

    /// The file id for a name: lowercase, accents folded, everything that is
    /// not a letter or digit collapsed into single hyphens. Empty result → the
    /// fallback, which `unique_id()` then disambiguates like any other
    /// collision.
    private string slugify (string name) {
        var decomposed = name.normalize (-1, GLib.NormalizeMode.NFKD).down ();
        var slug = new GLib.StringBuilder ();
        bool pending_dash = false;
        int offset = 0;
        unichar ch;
        while (decomposed.get_next_char (ref offset, out ch)) {
            if (is_mark (ch)) {
                continue;
            }
            if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) {
                if (pending_dash && slug.len > 0) {
                    slug.append_c ('-');
                }
                pending_dash = false;
                slug.append_unichar (ch);
            } else {
                pending_dash = true;
            }
        }
        if (slug.len == 0) {
            return FALLBACK_SLUG;
        }
        return slug.str;
    }

    /// Runs after the entry is in the list but before any listener hears about
    /// it; the importer seeds its cache here.
    public delegate void CreateHook (SessionEntry entry);

    public class SessionLibrary : GLib.Object {
        /// Emitted after every real change. Listeners read `entries()` and
        /// `active_id()` for the state that goes with it.
        public signal void changed (LibraryChange change);

        private GLib.GenericArray<SessionEntry> items =
            new GLib.GenericArray<SessionEntry> ();
        private string current_id;

        /// `active_id` is honoured only when it names one of `entries`;
        /// otherwise the first entry wins. Empty `entries` (fresh install)
        /// yields `Default`.
        public SessionLibrary (SessionEntry[]? entries = null,
                               string? active_id = null) {
            if (entries != null) {
                // Copy: the caller keeps its own list, and a later rename must
                // not mutate it behind its back.
                foreach (var entry in entries) {
                    items.add (new SessionEntry (entry.id, entry.name,
                                                 entry.scramble_type));
                }
            }
            if (items.length == 0) {
                items.add (new SessionEntry ("default", "Default"));
            }
            var found = active_id == null ? null : find (active_id);
            current_id = found != null ? found.id : items[0].id;
        }

        /// The sessions, in menu order (creation order, then the manager's
        /// reorder). Never empty.
        public SessionEntry[] entries () {
            SessionEntry[] copy = {};
            for (uint i = 0; i < items.length; i++) {
                copy += items[i];
            }
            return copy;
        }

        public uint length {
            get { return items.length; }
        }

        /// The active session. Non-null by the invariant above.
        public SessionEntry active () {
            var found = find (current_id);
            return found != null ? found : items[0];
        }

        public string active_id {
            get { return active ().id; }
        }

        public SessionEntry? find (string id) {
            for (uint i = 0; i < items.length; i++) {
                if (items[i].id == id) {
                    return items[i];
                }
            }
            return null;
        }

        public bool is_active (string id) {
            return active_id == id;
        }

        /// Why `raw_name` cannot be used for a session (excluding `except_id`
        /// when renaming), or null when it is fine. The name dialog binds its
        /// own sensitivity and its message to this, so the UI and the library
        /// can never disagree about what is acceptable.
        public NameError? name_error (string raw_name, string? except_id = null) {
            var name = raw_name.strip ();
            if (name == "") {
                return NameError.EMPTY;
            }
            if (name.char_count () > MAX_NAME_LENGTH) {
                return NameError.LONG;
            }
            var lowered = name.down ();
            for (uint i = 0; i < items.length; i++) {
                if ((except_id == null || items[i].id != except_id)
                    && items[i].name.down () == lowered) {
                    return NameError.DUPLICATE;
                }
            }
            return null;
        }

        /// Create a session, by default switching to it (a new session is what
        /// you wanted to work in). Returns the entry, or null when the name is
        /// unusable.
        ///
        /// `activate: false` creates without switching. An import uses it so a
        /// file with several sessions switches once at the end instead of once
        /// per session, which would queue a scramble for every type it passed
        /// through.
        public SessionEntry? create (string raw_name,
                                     CreateHook? before_announce = null,
                                     bool activate = true) {
            var name = raw_name.strip ();
            if (name_error (name, null) != null) {
                return null;
            }

            // A new session continues in the type you are solving right now —
            // creating "4x4 practice" from a 4x4 session must not snap the
            // dropdown back to the default.
            var id = unique_id (name);
            var entry = new SessionEntry (id, name,
                                          active ().scramble_type);
            items.add (entry);
            if (before_announce != null) {
                before_announce (entry);
            }
            emit_change (new LibraryChange (LibraryChange.Kind.CREATED, entry));
            if (activate) {
                switch_to (entry.id);
            }
            return entry;
        }

        /// Give a session its own scramble type (the UI calls this when the
        /// user picks one). Emits `RETYPED`; an unchanged value emits nothing —
        /// same rule as `Session::set_penalty`.
        public bool set_scramble_type (string id, string scramble_type) {
            var entry = find (id);
            if (entry == null) {
                return false;
            }
            if (entry.scramble_type == scramble_type) {
                return false;
            }
            entry.scramble_type = scramble_type;
            emit_change (new LibraryChange (LibraryChange.Kind.RETYPED, entry));
            return true;
        }

        /// Rename a session; the id (and so the file) is untouched.
        public bool rename (string id, string raw_name) {
            var entry = find (id);
            if (entry == null) {
                return false;
            }
            var name = raw_name.strip ();
            if (name_error (name, id) != null) {
                return false;
            }
            entry.name = name;
            emit_change (new LibraryChange (LibraryChange.Kind.RENAMED, entry));
            return true;
        }

        /// Move `id` to `to_index` in the menu order. The index is clamped to
        /// the list's bounds; moving a session to where it already is returns
        /// false and emits nothing. The active session stays active —
        /// reordering is display order, not a switch.
        public bool move_entry (string id, int to_index) {
            var from = index_of (id);
            if (from == null) {
                return false;
            }
            var to = to_index;
            if (to < 0) {
                to = 0;
            } else if (to > (int) items.length - 1) {
                to = (int) items.length - 1;
            }
            if (to == (int) from) {
                return false;
            }

            var entry = items[from];
            items.remove_index (from);
            items.insert (to, entry);
            emit_change (new LibraryChange (LibraryChange.Kind.REORDERED));
            return true;
        }

        /// Delete a session. The last one is refused — an empty library would
        /// leave the timer with nowhere to record. Removing the active session
        /// moves the active flag to its neighbour (the next one, else the
        /// previous), so the caller always has a valid session to show
        /// afterwards.
        public bool remove (string id) {
            var index = index_of (id);
            if (index == null) {
                return false;
            }
            if (items.length == 1) {
                return false;
            }

            var entry = items[index];
            items.remove_index (index);
            emit_change (new LibraryChange (LibraryChange.Kind.DELETED, entry));

            if (current_id == id) {
                var previous_id = id;
                current_id = items[index < items.length
                    ? index
                    : items.length - 1].id;
                emit_change (new LibraryChange (
                    LibraryChange.Kind.SWITCHED, null, current_id, previous_id
                ));
            }
            return true;
        }

        /// Make `id` active. Unknown id or no change → false, and no event.
        public bool switch_to (string id) {
            if (is_active (id) || find (id) == null) {
                return false;
            }
            var previous_id = current_id;
            current_id = id;
            emit_change (new LibraryChange (LibraryChange.Kind.SWITCHED, null,
                                            id, previous_id));
            return true;
        }

        private uint? index_of (string id) {
            for (uint i = 0; i < items.length; i++) {
                if (items[i].id == id) {
                    return i;
                }
            }
            return null;
        }

        /// A file id for `name` that no entry is using.
        private string unique_id (string name) {
            var stem = slugify (name);
            if (find (stem) == null) {
                return stem;
            }
            uint suffix = 2;
            while (true) {
                var candidate = "%s-%u".printf (stem, suffix);
                if (find (candidate) == null) {
                    return candidate;
                }
                suffix++;
            }
        }

        private void emit_change (LibraryChange change) {
            changed (change);
        }
    }
}
