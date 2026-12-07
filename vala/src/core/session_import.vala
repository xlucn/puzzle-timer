//! Turn parsed csTimer sessions into library entries — the Vala port of
//! `src/core/session_import.rs`.
//!
//! The codec answers "what is in the file"; this module answers "how does it
//! become sessions here": one new session per file session, names deduped by
//! the library's own rules, the file's scramble type attached before the
//! single final switch, and the imported solves handed to a callback that
//! seeds the caller's session cache before any listener hears about the new
//! id.
//!
//! The callback runs inside `SessionLibrary.create`'s before-announce hook.
//! That ordering is load-bearing: the list subscribes to library changes, and
//! if it loaded the new id from disk first it would bind to an empty file that
//! the seed then replaces.

namespace PuzzleTimer.Core {

    public class SessionImportSummary : GLib.Object {
        public uint session_count;
        public uint solve_count;
        /// The first created session, made active at the end; null for an empty
        /// file.
        public string? first_id;

        public SessionImportSummary (uint session_count, uint solve_count,
                                     string? first_id) {
            this.session_count = session_count;
            this.solve_count = solve_count;
            this.first_id = first_id;
        }
    }

    /// Seeds the caller's cache for one created session.
    public delegate void ImportSeed (SessionEntry entry, Solve[] solves);

    /// The first `max` characters (not bytes) of `text`.
    private string import_take_chars (string text, uint max) {
        var builder = new GLib.StringBuilder ();
        int offset = 0;
        unichar ch = 0;
        uint count = 0;
        while (count < max && text.get_next_char (ref offset, out ch)) {
            builder.append_unichar (ch);
            count++;
        }
        return builder.str;
    }

    /// A name the library will accept: trimmed, capped, and unique with a
    /// suffix.
    private string unique_session_name (SessionLibrary library, string raw) {
        var stem = import_take_chars (raw.strip (), MAX_NAME_LENGTH);
        if (stem == "") {
            stem = "Imported session";
        }
        if (library.name_error (stem, null) == null) {
            return stem;
        }
        for (uint suffix = 2; ; suffix++) {
            var tail = " (%u)".printf (suffix);
            var tail_length = tail.char_count ();
            var head = import_take_chars (
                stem, MAX_NAME_LENGTH > tail_length
                    ? MAX_NAME_LENGTH - tail_length
                    : 0
            );
            var candidate = "%s%s".printf (head, tail);
            if (library.name_error (candidate, null) == null) {
                return candidate;
            }
        }
    }

    /// The parsed solves as this app's `Solve` records; ids start at 1.
    private Solve[] imported_solves (ImportedSession imported) {
        Solve[] solves = {};
        for (uint index = 0; index < imported.solves.length; index++) {
            var solve = imported.solves[index];
            solves += new Solve () {
                id = (uint64) index + 1,
                time_ms = solve.time_ms,
                scramble = solve.scramble,
                scramble_type = imported.scramble_type,
                created_at_ms = solve.created_at_ms,
                penalty = solve.penalty,
                comment = solve.comment,
            };
        }
        return solves;
    }

    /// Create one session per imported session and make the first one active.
    /// Returns what was created so the caller can report a summary.
    ///
    /// `on_session` seeds the caller's cache; it runs before the library
    /// announces each new entry.
    public SessionImportSummary import_into_library (SessionLibrary library,
                                                     ImportedSession[] sessions,
                                                     ImportSeed on_session) {
        string? first_id = null;
        uint session_count = 0;
        uint solve_count = 0;

        foreach (var imported in sessions) {
            var solves = imported_solves (imported);
            var name = unique_session_name (library, imported.name);
            var entry = library.create (name, (created) => {
                on_session (created, solves);
            }, false);
            if (entry == null) {
                continue;
            }
            // Attach the file's type before the final switch; a pre-type
            // session then opens on the type it was imported with.
            library.set_scramble_type (entry.id, imported.scramble_type);
            session_count++;
            solve_count += solves.length;
            if (first_id == null) {
                first_id = entry.id;
            }
        }

        if (first_id != null) {
            library.switch_to (first_id);
        }
        return new SessionImportSummary (session_count, solve_count, first_id);
    }
}
