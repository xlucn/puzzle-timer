// The shared application state behind the widgets.
//
// `core` deliberately knows nothing about caching or threads; this class is
// where the process keeps its one `Store`, its one `SessionLibrary` and the
// loaded sessions, so every widget reads the same objects. It holds no GTK.
//
// One `Session` per id is cached for the whole run. Caching is not an
// optimisation: a change to a session that is *not* active still has to reach
// disk (an undo toast can outlive the switch that followed it), and a switch
// must not re-read a file whose write is still inside the store's debounce
// window.

using PuzzleTimer.Core;
using PuzzleTimer.Platform;

namespace PuzzleTimer {

    /// Which source a store notice came from. Each has its own headline toast;
    /// the detail is for stderr and never shown.
    public enum NoticeKind {
        /// The session index could not be read, and was rebuilt from the files.
        SESSION_LIST,
        /// One session file could not be read; the store moved it aside.
        SESSION_FILE,
        /// The preferences could not be read; defaults are in use.
        SETTINGS,
    }

    /// Where a notice goes once the window can toast it.
    public delegate void NoticeSink (NoticeKind kind);

    public class AppState : GLib.Object {
        /// The store, shared with every session's save listener.
        public Store store { get; private set; }
        public SessionLibrary library { get; private set; }
        public Preferences preferences { get; private set; }

        private GLib.HashTable<string, Session> sessions;
        /// Notes from before the window could toast, drained by it once it can.
        private GLib.GenericArray<NoticeKind> notices;
        /// Where later notices go — a session file is toasted the first time it
        /// is opened, which may be long after startup.
        private NoticeSink? notice_sink = null;
        /// The pending debounced write, if one is queued (0 when none).
        private uint save_clock = 0;

        /// Load the index and the preferences; a notice from either is kept for
        /// the window to report once it exists.
        public AppState () {
            store = new Store ();
            sessions = new GLib.HashTable<string, Session> (
                GLib.str_hash, GLib.str_equal
            );
            notices = new GLib.GenericArray<NoticeKind> ();

            var index = store.load_index ();
            if (index.notice != null) {
                stderr.printf ("[store] %s\n", index.notice);
                notices.add (NoticeKind.SESSION_LIST);
            }
            library = new SessionLibrary (index.sessions, index.active_id);
            if (index.rebuilt) {
                // First run, migration or recovery: the library was rebuilt
                // from the session files, so write that list back once.
                store.save_index (library.entries (), library.active_id);
            }

            var loaded = store.load_preferences ();
            if (loaded.notice != null) {
                stderr.printf ("[store] %s\n", loaded.notice);
                notices.add (NoticeKind.SETTINGS);
            }
            preferences = loaded.preferences;
        }

        /// Where notices go once the window exists. Anything the store reports
        /// after this is delivered at once; the startup ones are already queued.
        public void set_notice_sink (owned NoticeSink sink) {
            notice_sink = (owned) sink;
        }

        /// Log a notice and hand it to the window, or queue it while there is no
        /// window to toast in yet.
        private void report (NoticeKind kind, string detail) {
            stderr.printf ("[store] %s\n", detail);
            if (notice_sink != null) {
                notice_sink (kind);
            } else {
                notices.add (kind);
            }
        }

        public string active_id {
            get { return library.active_id; }
        }

        /// Replace the preferences and write them. Field validation already
        /// happened in the dialog (`normalize_preferences` on load, direct
        /// values from the widgets), so this is the one write path.
        public void apply_preferences (Preferences next) {
            preferences = next;
            store.save_preferences (next);
        }

        /// The session behind `id`, loading it on first use and subscribing its
        /// save. The listener writes through the store, which coalesces the
        /// writes and flushes them on close.
        public Session session (string id) {
            var cached = sessions.lookup (id);
            if (cached != null) {
                return cached;
            }

            var loaded = store.load_session (id);
            if (loaded.notice != null) {
                report (NoticeKind.SESSION_FILE, loaded.notice);
            }
            var session = new Session (loaded.solves);
            session.changed.connect ((change) => {
                store.schedule_save (id, session.solves ());
                arm_save ();
            });
            sessions.insert (id, session);
            return session;
        }

        /// Put a freshly imported session into the cache, with the same save
        /// subscription every loaded session has. Called from the importer's
        /// before-announce hook, so the first UI reaction already reads the
        /// imported solves rather than an empty file.
        public void seed_session (string id, Solve[] solves) {
            var session = new Session (solves);
            session.changed.connect ((change) => {
                store.schedule_save (id, session.solves ());
                arm_save ();
            });
            sessions.insert (id, session);
            // The seeded solves have no file yet, and a cache subscription only
            // writes on the next edit. Queue them now so an import survives a
            // quit before the user touches the session (the Rust port leaves
            // this write to the first solve). The caller flushes.
            store.schedule_save (id, solves);
            arm_save ();
        }

        public Session active_session () {
            return session (active_id);
        }

        /// Persist the index. Called after a create / rename / delete / switch
        /// / reorder / retype, so this only has to write.
        public void save_index () {
            store.save_index (library.entries (), library.active_id);
        }

        /// Drop a deleted session from the cache and forget its queued write.
        public void forget_session (string id) {
            sessions.remove (id);
            store.drop_pending (id);
        }

        /// Write everything that is waiting, e.g. on window close. The pending
        /// tick is dropped first: the clock has nothing left to do.
        public void flush () {
            if (save_clock != 0) {
                GLib.Source.remove (save_clock);
                save_clock = 0;
            }
            store.flush ();
        }

        /// Take the notices queued before the window was ready.
        public NoticeKind[] take_notices () {
            NoticeKind[] copy = {};
            for (uint i = 0; i < notices.length; i++) {
                copy += notices[i];
            }
            notices = new GLib.GenericArray<NoticeKind> ();
            return copy;
        }

        /// Arm the store's write clock unless it is already running. The bytes
        /// were serialised by `schedule_save`, so a later edit cannot change
        /// what is written; cancelling and re-arming would only postpone the
        /// flush.
        private void arm_save () {
            if (save_clock != 0) {
                return;
            }
            save_clock = GLib.Timeout.add (SAVE_DELAY_MS, () => {
                // One shot: the tick is spent.
                save_clock = 0;
                store.flush ();
                return false;
            });
        }
    }
}
