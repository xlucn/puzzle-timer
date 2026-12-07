//! Keeps the next scramble one step ahead of the solver — the Vala port of
//! `src/core/scramble_feed.rs`.
//!
//! Pure data and rules: the actual generation is a request the caller hands to
//! the scramble worker, so a 1.2 s 4x4 scramble never blocks the UI. Everything
//! about *when* to generate, what to display and what to do with a late result
//! is decided here and can be tested by settling requests by hand.
//!
//! Two scrambles exist at any time:
//!
//! ```text
//!   scramble  what the panel shows — the scramble to solve next
//!   warm      pre-generated for the moment the solve finishes
//!
//!   start() / set_type() / refresh() ──▶ scramble = null, generating…
//!        …generation lands ──▶ scramble = text, then warm starts generating
//!   advance()  (a solve finished) ──▶ scramble = warm, warm regenerates
//! ```
//!
//! Results arrive out of order whenever the type changes mid-generation: a
//! request is stamped with a sequence number and dropped unless it is still the
//! newest request for the type that is now selected.

namespace PuzzleTimer.Core {

    public const string EMPTY_SCRAMBLE = "the scrambler returned an empty scramble";

    /// The visible state of the feed.
    public class FeedState : GLib.Object {
        /// Scramble type currently selected.
        public string type_id;
        /// The scramble to solve, or null while one is being generated.
        public string? scramble;
        /// Why no scramble is available (or why the warm one failed), if known.
        public string? error;

        public FeedState (string type_id, string? scramble, string? error) {
            this.type_id = type_id;
            this.scramble = scramble;
            this.error = error;
        }
    }

    /// A job the caller must start on the scramble worker.
    public class ScrambleRequest : GLib.Object {
        /// Stamp the result with this so `settle` can accept it.
        public uint64 seq;
        public string type_id;
        public uint length;

        public ScrambleRequest (uint64 seq, string type_id, uint length) {
            this.seq = seq;
            this.type_id = type_id;
            this.length = length;
        }
    }

    private enum FeedRole {
        CURRENT,
        WARM,
    }

    private class Inflight : GLib.Object {
        public uint64 seq;
        public FeedRole role;

        public Inflight (uint64 seq, FeedRole role) {
            this.seq = seq;
            this.role = role;
        }
    }

    public delegate void FeedListener (FeedState state);

    private class FeedSubscription : GLib.Object {
        public uint64 id;
        public FeedListener listener;

        public FeedSubscription (uint64 id, FeedListener listener) {
            this.id = id;
            this.listener = listener;
        }
    }

    public class ScrambleFeed : GLib.Object {
        private string type_id;
        private uint length;
        private string? scramble = null;
        private string? warm = null;
        private Inflight? inflight = null;
        private string? failure = null;
        private uint64 seq = 0;
        private GLib.GenericArray<FeedSubscription> listeners =
            new GLib.GenericArray<FeedSubscription> ();
        private uint64 next_listener_id = 1;

        public ScrambleFeed (string type_id, uint length) {
            this.type_id = type_id;
            this.length = length;
        }

        public FeedState state () {
            return new FeedState (type_id, scramble, failure);
        }

        public uint64 subscribe (FeedListener listener) {
            var id = next_listener_id;
            next_listener_id++;
            listeners.add (new FeedSubscription (id, listener));
            return id;
        }

        public void unsubscribe (uint64 id) {
            for (uint i = 0; i < listeners.length; i++) {
                if (listeners[i].id == id) {
                    listeners.remove_index (i);
                    return;
                }
            }
        }

        /// Ask for the first scramble. Does nothing if one is under way already.
        public ScrambleRequest? start () {
            if (inflight != null || scramble != null) {
                return null;
            }
            return begin (FeedRole.CURRENT);
        }

        /// A solve finished: show the scramble that was kept warm, and start
        /// warming the one after it. If the warm one is still being generated it
        /// is promoted rather than thrown away; if generation failed, retry once.
        public ScrambleRequest? advance () {
            if (inflight != null) {
                if (inflight.role == FeedRole.WARM) {
                    inflight.role = FeedRole.CURRENT;
                    scramble = null;
                    failure = null;
                    emit ();
                    return null;
                }
                return null; // the displayed scramble is still coming
            }

            if (warm != null) {
                // A failure would have left warm empty, so this carries on clean.
                scramble = warm;
                warm = null;
                emit ();
                return ensure_warm ();
            }

            return begin (FeedRole.CURRENT);
        }

        /// Switch the scramble type (and the length that belongs with it);
        /// anything in flight for the old pair is dropped.
        public ScrambleRequest? set_type (string type_id, uint length) {
            if (type_id == this.type_id && length == this.length) {
                return null;
            }
            this.type_id = type_id;
            this.length = length;
            return restart ();
        }

        /// A new length for the type already selected — the visible and the
        /// prefetched scramble both described the old length, so both go.
        public ScrambleRequest? set_length (uint length) {
            if (length == this.length) {
                return null;
            }
            this.length = length;
            return restart ();
        }

        /// Throw the current scramble away and make a new one of the same type.
        public ScrambleRequest? refresh () {
            return restart ();
        }

        /// Land a result. Ignored unless `seq` is still the newest request for
        /// the type that is now selected. `error` non-null means the generation
        /// failed. Returns the warm-up request when a current scramble landed.
        public ScrambleRequest? settle (uint64 seq, string type_id,
                                        string? text, string? error = null) {
            var current = inflight;
            if (current == null) {
                return null;
            }
            if (current.seq != seq || this.type_id != type_id) {
                return null;
            }
            inflight = null;

            if (error != null) {
                failure = error;
                emit ();
                return null;
            }
            if (text == null || text == "") {
                failure = EMPTY_SCRAMBLE;
                emit ();
                return null;
            }

            if (current.role == FeedRole.CURRENT) {
                scramble = text;
                failure = null;
                emit ();
                return ensure_warm ();
            }
            warm = text; // not part of the visible state
            return null;
        }

        private ScrambleRequest restart () {
            seq++; // in-flight results now belong to a scramble we no longer want
            inflight = null;
            warm = null;
            return begin (FeedRole.CURRENT);
        }

        private ScrambleRequest? ensure_warm () {
            if (scramble == null || warm != null || inflight != null) {
                return null;
            }
            if (failure != null) {
                return null; // a type that just failed: don't hammer it
            }
            return begin (FeedRole.WARM);
        }

        private ScrambleRequest begin (FeedRole role) {
            seq++;
            inflight = new Inflight (seq, role);
            if (role == FeedRole.CURRENT) {
                scramble = null;
                failure = null;
                emit (); // warming up changes no visible state, so it stays quiet
            }
            return new ScrambleRequest (seq, type_id, length);
        }

        private void emit () {
            var current = state ();
            // Copy: a listener may unsubscribe while the signal is being
            // delivered.
            var snapshot = new GLib.GenericArray<FeedSubscription> ();
            for (uint i = 0; i < listeners.length; i++) {
                snapshot.add (listeners[i]);
            }
            for (uint i = 0; i < snapshot.length; i++) {
                snapshot[i].listener (current);
            }
        }
    }
}
