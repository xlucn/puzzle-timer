//! The solve list: record, delete, restore — the Vala port of
//! `src/core/session.rs`.
//!
//! Pure code: persistence lives in `src/platform/store`, this module only
//! knows about arrays, so every rule below is unit-testable.
//!
//! Ordering and identity:
//!   - solves are stored oldest → newest, and that order *is* the solve
//!     numbering (#1 is the first solve of the session);
//!   - `id` is a small integer assigned here and persisted as-is, so a solve
//!     keeps its identity through deletes and restarts;
//!   - ids are never reused while the session lives: `next_id` only climbs.
//!
//! Deletion is always two-step — `remove()` hands back the solve *and* the
//! position it had, and `restore()` puts it back exactly there.

namespace PuzzleTimer.Core {

    /// Longest comment accepted, shared by the editor dialog and the loader.
    public const uint MAX_COMMENT_LENGTH = 500;

    /// One solve as stored.
    public class Solve : GLib.Object {
        public uint64 id { get; set; default = 0; }
        /// Measured time in milliseconds.
        public double time_ms { get; set; default = 0.0; }
        /// The scramble this solve was performed on ("" if none was ready).
        public string scramble { get; set; default = ""; }
        /// Scramble type id, e.g. "333".
        public string scramble_type { get; set; default = ""; }
        /// Wall-clock time the solve finished, in ms since the epoch.
        public double created_at_ms { get; set; default = 0.0; }
        /// WCA-style result penalty; null means OK.
        public Penalty? penalty { get; set; default = null; }
        /// Free-text note shown next to the time.
        public string? comment { get; set; default = null; }

        public NewSolve to_new () {
            var next = new NewSolve () {
                time_ms = time_ms,
                scramble = scramble,
                scramble_type = scramble_type,
                created_at_ms = created_at_ms,
                penalty = penalty,
                comment = comment,
            };
            return next;
        }
    }

    /// What the timer hands over when a solve finishes.
    public class NewSolve : GLib.Object {
        public double time_ms { get; set; default = 0.0; }
        public string scramble { get; set; default = ""; }
        public string scramble_type { get; set; default = ""; }
        public double created_at_ms { get; set; default = 0.0; }
        public Penalty? penalty { get; set; default = null; }
        public string? comment { get; set; default = null; }

        public static NewSolve create (double time_ms, string scramble,
                                       string scramble_type, double created_at_ms) {
            return new NewSolve () {
                time_ms = time_ms,
                scramble = scramble,
                scramble_type = scramble_type,
                created_at_ms = created_at_ms,
            };
        }
    }

    /// A removed solve plus where it belongs, so `restore()` can undo it.
    public class RemovedSolve : GLib.Object {
        public Solve solve { get; construct; }
        /// Chronological index the solve occupied when it was removed.
        public uint position { get; construct; }

        public RemovedSolve (Solve solve, uint position) {
            Object (solve: solve, position: position);
        }
    }

    /// Every mutation the session announces.
    public class SessionChange : GLib.Object {
        public enum Kind {
            ADDED,
            REMOVED,
            RESTORED,
            PENALTY,
            COMMENT,
        }

        public Kind kind { get; construct; }
        /// The solve the change is about (for a removal, the removed solve).
        public Solve solve { get; construct; }
        /// The chronological index the solve now has (or had, for a removal).
        public uint position { get; construct; }
        /// Only for `REMOVED`: the undo record.
        public RemovedSolve? removed { get; construct; default = null; }

        public SessionChange (Kind kind, Solve solve, uint position,
                              RemovedSolve? removed = null) {
            Object (kind: kind, solve: solve, position: position, removed: removed);
        }
    }

    public class Session : GLib.Object {
        /// Emitted after every real change. A listener can read `solves`.
        public signal void changed (SessionChange change);

        private GLib.GenericArray<Solve> items = new GLib.GenericArray<Solve> ();
        private uint64 next_id = 1;

        public Session (Solve[]? initial = null) {
            if (initial != null) {
                foreach (var solve in initial) {
                    items.add (solve);
                    if (solve.id >= next_id) {
                        next_id = solve.id + 1;
                    }
                }
            }
        }

        /// The solves, oldest first, as a snapshot. Mutate through the methods
        /// below so listeners always see a change event.
        public Solve[] solves () {
            Solve[] copy = {};
            for (uint i = 0; i < items.length; i++) {
                copy += items[i];
            }
            return copy;
        }

        public uint length {
            get { return items.length; }
        }

        public bool is_empty {
            get { return items.length == 0; }
        }

        /// The solve with this id, or null if it is not (or no longer) there.
        public Solve? find (uint64 id) {
            for (uint i = 0; i < items.length; i++) {
                if (items[i].id == id) {
                    return items[i];
                }
            }
            return null;
        }

        /// Chronological index of a solve, or null.
        public uint? index_of (uint64 id) {
            for (uint i = 0; i < items.length; i++) {
                if (items[i].id == id) {
                    return i;
                }
            }
            return null;
        }

        /// Append a finished solve; returns it with its assigned id.
        public Solve add (NewSolve next) {
            var stored = new Solve () {
                id = next_id,
                time_ms = next.time_ms,
                scramble = next.scramble,
                scramble_type = next.scramble_type,
                created_at_ms = next.created_at_ms,
                penalty = next.penalty,
                comment = next.comment,
            };
            next_id++;
            items.add (stored);
            changed (new SessionChange (SessionChange.Kind.ADDED, stored,
                                        items.length - 1));
            return stored;
        }

        /// Remove a solve by id. Returns what was removed, or null if unknown.
        public RemovedSolve? remove (uint64 id) {
            var position = index_of (id);
            if (position == null) {
                return null;
            }
            var solve = items[position];
            items.remove_index (position);
            var removed = new RemovedSolve (solve, position);
            changed (new SessionChange (SessionChange.Kind.REMOVED, solve,
                                        position, removed));
            return removed;
        }

        /// Put a removed solve back where it was. A position beyond the current
        /// end clamps to the end, and a solve already present is left alone —
        /// restore is idempotent, because a toast can outlive its row.
        public Solve? restore (RemovedSolve removed) {
            if (find (removed.solve.id) != null) {
                return null;
            }

            var position = removed.position < items.length
                ? removed.position
                : items.length;
            // An id from before a restart can exceed this run's counter.
            if (removed.solve.id >= next_id) {
                next_id = removed.solve.id + 1;
            }
            items.insert ((int) position, removed.solve);

            changed (new SessionChange (SessionChange.Kind.RESTORED,
                                        removed.solve, position));
            return removed.solve;
        }

        /// Set (or, with null, clear) a solve's penalty. Returns the solve, or
        /// null if the id is unknown. Listeners get a `PENALTY` change so the
        /// row, footer and statistics refresh from one code path.
        public Solve? set_penalty (uint64 id, Penalty? penalty) {
            var position = index_of (id);
            if (position == null) {
                return null;
            }
            var solve = items[position];
            if (solve.penalty == penalty) {
                return solve;
            }
            solve.penalty = penalty;
            changed (new SessionChange (SessionChange.Kind.PENALTY, solve,
                                        position));
            return solve;
        }

        /// Set (or, with null, clear) a solve's comment. Same contract as
        /// `set_penalty` — a `COMMENT` change follows every real change.
        public Solve? set_comment (uint64 id, string? comment) {
            var position = index_of (id);
            if (position == null) {
                return null;
            }
            var next = (comment == null || comment == "") ? null : comment;
            var solve = items[position];
            if (solve.comment == next) {
                return solve;
            }
            solve.comment = next;
            changed (new SessionChange (SessionChange.Kind.COMMENT, solve,
                                        position));
            return solve;
        }
    }
}
