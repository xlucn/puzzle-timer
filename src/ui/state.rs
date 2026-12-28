//! The shared application state behind the widgets.
//!
//! `core` deliberately knows nothing about caching or threads; this module is
//! where the process keeps its one `Store`, its one `SessionLibrary` and the
//! loaded sessions, so every widget reads the same objects. It holds no GTK:
//! the widgets borrow it through `Rc`, which keeps the borrowing rules of a
//! single-threaded UI straightforward.
//!
//! One `Session` per id is cached for the whole run. Caching is not an
//! optimisation: a change to a session that is *not* active still has to reach
//! disk (an undo toast can outlive the switch that followed it), and a switch
//! must not re-read a file whose write is still inside the store's debounce
//! window.

use std::cell::RefCell;
use std::collections::HashMap;
use std::rc::Rc;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use gtk4::glib;

use crate::core::preferences::Preferences;
use crate::core::session::{Session, Solve};
use crate::core::session_library::{SessionEntry, SessionLibrary};
use crate::platform::store::{FlushOutcome, SAVE_DELAY_MS, Store};

pub type SharedSession = Rc<RefCell<Session>>;

/// The debounce clock's pending tick, shared with the save listeners.
type SaveClock = Rc<RefCell<Option<glib::SourceId>>>;

struct SaveTask {
    handle: std::thread::JoinHandle<()>,
    outcome: Arc<Mutex<Option<FlushOutcome>>>,
}

type SaveTaskSlot = Rc<RefCell<Option<SaveTask>>>;

fn finish_outcome(store: &Rc<RefCell<Store>>, notices: &Rc<Notices>, outcome: FlushOutcome) {
    store.borrow_mut().restore_failed(outcome.failed);
    if !outcome.all_saved {
        notices.report(
            NoticeKind::SaveFailed,
            "failed to write queued session data".into(),
        );
    }
}

/// Move the pending session writes to a worker thread. Serialisation and
/// fsync no longer run in a frame callback; only taking the solve snapshot
/// does, and failed files go back into the store for retry.
fn start_background_save(
    store: &Rc<RefCell<Store>>,
    clock: &SaveClock,
    task_slot: &SaveTaskSlot,
    notices: &Rc<Notices>,
) {
    let Some(batch) = store.borrow_mut().take_pending_batch() else {
        return;
    };
    let batch_slot = Arc::new(Mutex::new(Some(batch)));
    let worker_batch = Arc::clone(&batch_slot);
    let outcome = Arc::new(Mutex::new(None));
    let worker_outcome = Arc::clone(&outcome);
    let (done_tx, done_rx) = async_channel::bounded::<()>(1);
    let spawned = std::thread::Builder::new()
        .name("session-save".into())
        .spawn(move || {
            let Some(batch) = worker_batch.lock().ok().and_then(|mut slot| slot.take()) else {
                return;
            };
            let result = batch.write();
            if let Ok(mut slot) = worker_outcome.lock() {
                *slot = Some(result);
            }
            let _ = done_tx.send_blocking(());
        });
    let handle = match spawned {
        Ok(handle) => handle,
        Err(error) => {
            eprintln!("[store] could not start the save thread: {error}");
            if let Some(batch) = batch_slot.lock().ok().and_then(|mut slot| slot.take()) {
                finish_outcome(store, notices, batch.write());
            }
            if store.borrow().has_pending() {
                arm_save(store, clock, task_slot, notices);
            }
            return;
        }
    };
    *task_slot.borrow_mut() = Some(SaveTask { handle, outcome });
    let store = Rc::clone(store);
    let clock = Rc::clone(clock);
    let task_slot = Rc::clone(task_slot);
    let notices = Rc::clone(notices);
    glib::spawn_future_local(async move {
        let _ = done_rx.recv().await;
        let task = task_slot.borrow_mut().take();
        let Some(SaveTask { handle, outcome }) = task else {
            return;
        };
        let _ = handle.join();
        let result = outcome.lock().ok().and_then(|mut slot| slot.take());
        if let Some(outcome) = result {
            finish_outcome(&store, &notices, outcome);
            if store.borrow().has_pending() {
                arm_save(&store, &clock, &task_slot, &notices);
            }
        }
    });
}

/// Arm the store's write clock unless a clock or background write is already
/// active. A later edit cannot change the queued snapshot; cancelling and
/// re-arming would only postpone the flush.
fn arm_save(
    store: &Rc<RefCell<Store>>,
    clock: &SaveClock,
    task_slot: &SaveTaskSlot,
    notices: &Rc<Notices>,
) {
    if clock.borrow().is_some() || task_slot.borrow().is_some() {
        return;
    }
    let store = Rc::clone(store);
    let fired = Rc::clone(clock);
    let task_slot = Rc::clone(task_slot);
    let notices = Rc::clone(notices);
    let id = glib::timeout_add_local_once(Duration::from_millis(SAVE_DELAY_MS), move || {
        // One shot: the tick is spent. Dropping the id, not removing it — a
        // source that has already run cannot be removed.
        *fired.borrow_mut() = None;
        start_background_save(&store, &fired, &task_slot, &notices);
    });
    *clock.borrow_mut() = Some(id);
}

/// Which source a store notice came from. Each has its own headline toast;
/// the detail is for stderr and never shown.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NoticeKind {
    /// The session index could not be read, and was rebuilt from the files.
    SessionList,
    /// One session file could not be read; the store moved it aside.
    SessionFile,
    /// The preferences could not be read; defaults are in use.
    Settings,
    /// A store write failed; the path and I/O error are in stderr.
    SaveFailed,
}

/// Where a notice goes once the window can toast it.
pub type NoticeSink = Rc<dyn Fn(NoticeKind)>;

/// Notices share one queue between the window and the store's save listeners:
/// startup notices wait here until the window can toast them, while later ones
/// reach the sink immediately.
struct Notices {
    queued: RefCell<Vec<NoticeKind>>,
    sink: RefCell<Option<NoticeSink>>,
}

impl Notices {
    fn new() -> Rc<Self> {
        Rc::new(Self {
            queued: RefCell::new(Vec::new()),
            sink: RefCell::new(None),
        })
    }

    fn report(&self, kind: NoticeKind, detail: String) {
        eprintln!("[store] {detail}");
        match self.sink.borrow().clone() {
            Some(sink) => sink(kind),
            None => self.queued.borrow_mut().push(kind),
        }
    }

    fn set_sink(&self, sink: NoticeSink) {
        *self.sink.borrow_mut() = Some(sink);
    }

    fn take(&self) -> Vec<NoticeKind> {
        std::mem::take(&mut *self.queued.borrow_mut())
    }
}

pub struct AppState {
    /// The store, shared with every session's save listener.
    store: Rc<RefCell<Store>>,
    library: RefCell<SessionLibrary>,
    sessions: RefCell<HashMap<String, SharedSession>>,
    preferences: RefCell<Preferences>,
    notices: Rc<Notices>,
    /// The pending debounced write, if one is queued.
    save_clock: SaveClock,
    /// The background write in flight, if any.
    save_task: SaveTaskSlot,
}

impl AppState {
    /// Load the index and the preferences; a notice from either is kept for
    /// the window to report once it exists.
    pub fn load() -> Rc<Self> {
        let store = Rc::new(RefCell::new(Store::new()));
        let notices = Notices::new();

        let index = store.borrow().load_index();
        if let Some(detail) = index.notice {
            notices.report(NoticeKind::SessionList, detail);
        }
        let library = SessionLibrary::new(index.sessions, index.active_id.as_deref());
        if index.rebuilt {
            // First run, migration or recovery: the library was rebuilt from
            // the session files, so write that list back once.
            let saved = store
                .borrow()
                .save_index(library.entries(), Some(library.active_id()));
            if !saved {
                notices.report(
                    NoticeKind::SaveFailed,
                    "failed to save the rebuilt session index".into(),
                );
            }
        }

        let loaded = store.borrow().load_preferences();
        if let Some(detail) = loaded.notice {
            notices.report(NoticeKind::Settings, detail);
        }

        Rc::new(Self {
            store,
            library: RefCell::new(library),
            sessions: RefCell::new(HashMap::new()),
            preferences: RefCell::new(loaded.preferences),
            notices,
            save_clock: Rc::new(RefCell::new(None)),
            save_task: Rc::new(RefCell::new(None)),
        })
    }

    /// Where notices go once the window exists. Anything the store reports
    /// after this is delivered at once; the startup ones are already queued.
    pub fn set_notice_sink(&self, sink: NoticeSink) {
        self.notices.set_sink(sink);
    }

    /// Log a notice and hand it to the window, or queue it while there is no
    /// window to toast in yet.
    fn report(&self, kind: NoticeKind, detail: String) {
        self.notices.report(kind, detail);
    }

    pub fn store(&self) -> Rc<RefCell<Store>> {
        Rc::clone(&self.store)
    }

    pub fn preferences(&self) -> Preferences {
        self.preferences.borrow().clone()
    }

    /// Replace the preferences and write them. Field validation already
    /// happened in the dialog (`normalize_preferences` on load, direct values
    /// from the widgets), so this is the one write path.
    pub fn set_preferences(&self, preferences: Preferences) {
        *self.preferences.borrow_mut() = preferences;
        let snapshot = self.preferences.borrow().clone();
        if !self.store.borrow().save_preferences(&snapshot) {
            self.report(NoticeKind::SaveFailed, "failed to save preferences".into());
        }
    }

    /// The active session's id. Read from the library, so it is the same
    /// value every listener just heard.
    pub fn active_id(&self) -> String {
        self.library.borrow().active_id().to_string()
    }

    /// The session behind `id`, loading it on first use and subscribing its
    /// save. The listener writes through the store, which coalesces the
    /// writes and flushes them on close.
    pub fn session(&self, id: &str) -> SharedSession {
        if let Some(session) = self.sessions.borrow().get(id) {
            return Rc::clone(session);
        }

        let loaded = self.store.borrow().load_session(id);
        if let Some(detail) = loaded.notice {
            self.report(NoticeKind::SessionFile, detail);
        }
        let session = Rc::new(RefCell::new(Session::new(loaded.solves)));

        let store = Rc::clone(&self.store);
        let clock = Rc::clone(&self.save_clock);
        let task_slot = Rc::clone(&self.save_task);
        let notices = Rc::clone(&self.notices);
        let save_id = id.to_string();
        let weak = Rc::downgrade(&session);
        session.borrow_mut().subscribe(move |_change, _solves| {
            if let Some(session) = weak.upgrade() {
                store.borrow_mut().schedule_session_save(&save_id, &session);
                arm_save(&store, &clock, &task_slot, &notices);
            }
        });

        self.sessions
            .borrow_mut()
            .insert(id.to_string(), Rc::clone(&session));
        session
    }

    /// Put a freshly imported session into the cache, with the same save
    /// subscription every loaded session has. Called from the importer's
    /// before-announce hook, so the first UI reaction already reads the
    /// imported solves rather than an empty file.
    pub fn seed_session(&self, id: &str, solves: Vec<Solve>) {
        let session = Rc::new(RefCell::new(Session::new(solves)));
        let store = Rc::clone(&self.store);
        let clock = Rc::clone(&self.save_clock);
        let task_slot = Rc::clone(&self.save_task);
        let notices = Rc::clone(&self.notices);
        let save_id = id.to_string();
        // Seeding does not emit a Session change, so queue it explicitly:
        // otherwise the imported solves would only reach disk if the user
        // later edited that session.
        store.borrow_mut().schedule_session_save(&save_id, &session);
        arm_save(&store, &clock, &task_slot, &notices);
        let weak = Rc::downgrade(&session);
        session.borrow_mut().subscribe(move |_change, _solves| {
            if let Some(session) = weak.upgrade() {
                store.borrow_mut().schedule_session_save(&save_id, &session);
                arm_save(&store, &clock, &task_slot, &notices);
            }
        });
        self.sessions.borrow_mut().insert(id.to_string(), session);
    }

    pub fn active_session(&self) -> SharedSession {
        let id = self.active_id();
        self.session(&id)
    }

    /// Run `f` with the library. The callback must not touch the library
    /// again — it runs while the library is mutably borrowed.
    pub fn with_library<R>(&self, f: impl FnOnce(&mut SessionLibrary) -> R) -> R {
        f(&mut self.library.borrow_mut())
    }

    /// The entries and the active id, copied out for a menu rebuild.
    pub fn library_snapshot(&self) -> (Vec<SessionEntry>, String) {
        let library = self.library.borrow();
        (library.entries().to_vec(), library.active_id().to_string())
    }

    /// Persist the index. Called from the library listener, which receives the
    /// same entries, so this only has to write.
    pub fn save_index(&self, entries: &[SessionEntry], active_id: &str) {
        if !self.store.borrow().save_index(entries, Some(active_id)) {
            self.report(
                NoticeKind::SaveFailed,
                "failed to save the session index".into(),
            );
        }
    }

    /// Copy the library out and write it — the one write path after a
    /// create / rename / delete / switch / reorder / retype.
    pub fn save_library_index(&self) {
        let (entries, active) = self.library_snapshot();
        self.save_index(&entries, &active);
    }

    /// Wait for the background save, restoring failed files to the pending
    /// set. The caller decides whether a failure needs reporting.
    fn wait_for_save_task(&self) {
        let task = self.save_task.borrow_mut().take();
        let Some(SaveTask { handle, outcome }) = task else {
            return;
        };
        let _ = handle.join();
        if let Some(outcome) = outcome.lock().ok().and_then(|mut slot| slot.take()) {
            self.store.borrow_mut().restore_failed(outcome.failed);
        }
    }

    /// Drop a deleted session from the cache and forget its queued write.
    /// Wait for any background write first so it cannot recreate the file
    /// after the delete.
    pub fn forget_session(&self, id: &str) {
        self.wait_for_save_task();
        self.sessions.borrow_mut().remove(id);
        self.store.borrow_mut().drop_pending(id);
    }

    /// Write everything that is waiting, e.g. on window close. The pending
    /// tick is dropped first: the clock has nothing left to do.
    pub fn flush(&self) {
        if let Some(id) = self.save_clock.borrow_mut().take() {
            id.remove();
        }
        self.wait_for_save_task();
        if !self.store.borrow_mut().flush() {
            self.report(
                NoticeKind::SaveFailed,
                "failed to write queued session data".into(),
            );
        }
    }

    /// Take the notices queued before the window was ready.
    pub fn take_notices(&self) -> Vec<NoticeKind> {
        self.notices.take()
    }
}
