//! Persistence for sessions and their solves.
//!
//! The OS/IO layer (invariant 2): `std::fs` and the XDG environment live here,
//! never in `core`. On Linux the data directory is read from `XDG_DATA_HOME`
//! when it is absolute (per the spec a relative value is ignored), otherwise
//! `~/.local/share`. macOS uses `~/Library/Application Support` and Windows
//! `%LOCALAPPDATA%`, each followed by `puzzle-timer/`.
//!
//! Layout:
//!
//! ```text
//!   <data home>/puzzle-timer/prefs.json               app settings
//!   <data home>/puzzle-timer/sessions/_index.json     which sessions exist + which is active
//!   <data home>/puzzle-timer/sessions/default.json    one file of solves per session
//! ```
//!
//! The index is the source of truth for names and the active session; each
//! session file keeps the original shape (`{version: 1, solves}`), so a
//! pre-index `default.json` *is* the migration — a missing index is rebuilt
//! from whatever session files are on disk, which is also the recovery path
//! when an index is corrupted or hand-edited. `_index.json` cannot be mistaken
//! for a session file: generated ids never start with `_`.
//!
//! Writes are atomic — the bytes go to a unique sibling temp file first and
//! are renamed over the target, so a crash mid-write can never truncate a
//! session or make two writers share a temp path. Solves are
//! also queued: [`Store::schedule_save`] / [`Store::schedule_session_save`]
//! record what needs writing and [`Store::flush`] serialises and writes
//! whatever is pending, so a solve every few seconds does not deserve a write
//! each time and a solve recorded a millisecond before quitting still
//! survives. Saves are tracked per file, so switching sessions cannot make one
//! session's queued write land in another's file.
//!
//! A file that cannot be parsed is moved aside (`*.corrupt-<timestamp>`) and
//! reported instead of being overwritten — losing a whole session silently
//! would be the worst possible failure for a timer.

use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::ffi::OsString;
use std::fs;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};
use std::rc::{Rc, Weak};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use serde::de::{DeserializeSeed, Deserializer, IgnoredAny, MapAccess, SeqAccess, Visitor};
use serde_json::Value;
use std::fmt;

use crate::core::preferences::{PREFERENCES_FILE_VERSION, Preferences, normalize_preferences};
use crate::core::scramble_types::is_scramble_type;
use crate::core::session::{MAX_COMMENT_LENGTH, Solve};
use crate::core::session_library::{MAX_ID_LENGTH, MAX_NAME_LENGTH, SessionEntry};

struct ParsedSession {
    version: Option<u64>,
    solves: Option<ParsedSolves>,
}

struct ParsedSolves {
    solves: Vec<Solve>,
    skipped: usize,
}

/// Read a session object one solve at a time: each entry is parsed from a
/// temporary `Value` and consumed immediately, so opening a large session
/// does not retain a second JSON tree alongside the `Solve` records.
impl<'de> serde::Deserialize<'de> for ParsedSession {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        deserializer.deserialize_map(SessionVisitor)
    }
}

struct SessionVisitor;

impl<'de> Visitor<'de> for SessionVisitor {
    type Value = ParsedSession;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("a session object")
    }

    fn visit_map<A>(self, mut map: A) -> Result<Self::Value, A::Error>
    where
        A: MapAccess<'de>,
    {
        let mut version = None;
        let mut solves = None;
        while let Some(key) = map.next_key::<String>()? {
            match key.as_str() {
                "version" => {
                    let value: Value = map.next_value()?;
                    version = value.as_u64();
                }
                "solves" => solves = Some(map.next_value_seed(SolvesSeed)?),
                _ => {
                    map.next_value::<IgnoredAny>()?;
                }
            }
        }
        Ok(ParsedSession { version, solves })
    }
}

struct SolvesSeed;

impl<'de> DeserializeSeed<'de> for SolvesSeed {
    type Value = ParsedSolves;

    fn deserialize<D>(self, deserializer: D) -> Result<Self::Value, D::Error>
    where
        D: Deserializer<'de>,
    {
        deserializer.deserialize_seq(SolvesVisitor)
    }
}

struct SolvesVisitor;

impl<'de> Visitor<'de> for SolvesVisitor {
    type Value = ParsedSolves;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("a list of solves")
    }

    fn visit_seq<A>(self, mut seq: A) -> Result<Self::Value, A::Error>
    where
        A: SeqAccess<'de>,
    {
        let mut solves = Vec::with_capacity(seq.size_hint().unwrap_or(0));
        let mut skipped = 0;
        while let Some(value) = seq.next_element::<Value>()? {
            match solve_from(value) {
                Some(solve) => solves.push(solve),
                None => skipped += 1,
            }
        }
        Ok(ParsedSolves { solves, skipped })
    }
}

/// The index file's shape, written field by field so it reads exactly like
/// v0.3.0's: `version` first. `json!` would sort the keys instead.
#[derive(serde::Serialize)]
struct IndexFile<'a> {
    version: u64,
    active: Option<&'a str>,
    sessions: &'a [SessionEntry],
}

/// A session file: `{"version": 1, "solves": [...]}`.
#[derive(serde::Serialize)]
struct SessionFile<'a> {
    version: u64,
    solves: &'a [Solve],
}

/// The preferences file: `version` first, then the settings in their
/// declaration order.
#[derive(serde::Serialize)]
struct PreferencesFile<'a> {
    version: u32,
    #[serde(flatten)]
    preferences: &'a Preferences,
}

/// One JSON document, pretty-printed with the trailing newline every file
/// this app writes ends with. Returns `None` instead of an empty string when
/// serialisation fails, so a caller can never overwrite a good file with a
/// blank one.
fn document<T: serde::Serialize>(value: &T) -> Option<String> {
    match serde_json::to_string_pretty(value) {
        Ok(mut json) => {
            json.push('\n');
            Some(json)
        }
        Err(error) => {
            eprintln!("[store] could not serialise document: {error}");
            None
        }
    }
}

/// Bumped only when a session file's shape changes incompatibly.
pub const SESSION_FILE_VERSION: u64 = 1;
/// Bumped only when the index shape changes incompatibly.
pub const INDEX_FILE_VERSION: u64 = 1;

const APP_DIR: &str = "puzzle-timer";
const SESSION_SUBDIR: &str = "sessions";
const INDEX_FILE: &str = "_index.json";
const PREFERENCES_FILE: &str = "prefs.json";
const DEFAULT_SESSION: &str = "default";

/// Coalesces the writes that arrive while a solve is being recorded.
pub const SAVE_DELAY_MS: u64 = 250;

/// Ids are generated by `core::session_library`, but they come back off disk
/// too (the rebuild path reads file names), so they are validated before they
/// are ever joined into a path: no separators, no dots, no case tricks.
fn valid_id(id: &str) -> bool {
    let bytes = id.as_bytes();
    if bytes.is_empty() || bytes.len() > MAX_ID_LENGTH {
        return false;
    }
    let first = bytes[0];
    if !(first.is_ascii_lowercase() || first.is_ascii_digit()) {
        return false;
    }
    bytes[1..]
        .iter()
        .all(|byte| byte.is_ascii_lowercase() || byte.is_ascii_digit() || *byte == b'-')
}

/// Exactly the shape `rebuild_from_files` accepts as a session file name.
fn session_id_from_file_name(name: &str) -> Option<&str> {
    let id = name.strip_suffix(".json")?;
    valid_id(id).then_some(id)
}

#[derive(Clone, Debug, PartialEq)]
pub struct LoadResult {
    /// Solves read from disk — empty when there is no file (or it was
    /// unreadable).
    pub solves: Vec<Solve>,
    /// Human-readable note when the file had to be moved aside or partly
    /// skipped.
    pub notice: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct IndexResult {
    /// The sessions on disk, possibly rebuilt from the session files.
    pub sessions: Vec<SessionEntry>,
    /// The session to open first; `None` only when there are no session files
    /// at all.
    pub active_id: Option<String>,
    /// Human-readable note when the index had to be rebuilt or partly skipped.
    pub notice: Option<String>,
    /// True when the list came from the session files rather than a readable
    /// index, so the caller has to write the rebuilt one back.
    pub rebuilt: bool,
}

#[derive(Clone, Debug, PartialEq)]
pub struct PreferencesResult {
    /// Preferences from disk, field-validated; defaults when there is no file.
    pub preferences: Preferences,
    /// Human-readable note when the file had to be moved aside.
    pub notice: Option<String>,
}

/// A session file waiting to be written. The UI state can hand over its shared
/// session so a debounced save reads the latest solves at flush time instead of
/// copying the whole session on every change.
enum PendingSave {
    Solves(Vec<Solve>),
    Session(Weak<RefCell<crate::core::session::Session>>),
}

/// A detached snapshot ready to serialise and write off the UI thread.
pub struct PendingBatch {
    entries: Vec<(PathBuf, Vec<Solve>)>,
    protected: HashSet<PathBuf>,
}

/// What a [`PendingBatch::write`] managed to save.
pub struct FlushOutcome {
    pub all_saved: bool,
    pub failed: Vec<(PathBuf, Vec<Solve>)>,
}

impl PendingBatch {
    pub fn write(self) -> FlushOutcome {
        let mut all_saved = true;
        let mut failed = Vec::new();
        for (file, solves) in self.entries {
            let Some(data) = document(&SessionFile {
                version: SESSION_FILE_VERSION,
                solves: &solves,
            }) else {
                all_saved = false;
                failed.push((file, solves));
                continue;
            };
            if !write_atomically(&file, &data, "session data", &self.protected) {
                all_saved = false;
                failed.push((file, solves));
            }
        }
        FlushOutcome { all_saved, failed }
    }
}

/// The store for one XDG data home.
pub struct Store {
    data_home: PathBuf,
    /// Absolute file path → the pending save for that session.
    pending: HashMap<PathBuf, PendingSave>,
    /// Files that could not be read or moved aside. Writing over them would
    /// destroy data this run never managed to load.
    protected: RefCell<HashSet<PathBuf>>,
}

impl Default for Store {
    fn default() -> Self {
        Self::new()
    }
}

impl Store {
    /// The store at the user's XDG data home.
    pub fn new() -> Self {
        Self::with_data_home(data_home())
    }

    /// The store rooted at `data_home` — the tests' seam.
    pub fn with_data_home(data_home: impl Into<PathBuf>) -> Self {
        Self {
            data_home: data_home.into(),
            pending: HashMap::new(),
            protected: RefCell::new(HashSet::new()),
        }
    }

    pub fn data_home(&self) -> &Path {
        &self.data_home
    }

    fn protect(&self, file: &Path) {
        self.protected.borrow_mut().insert(file.to_path_buf());
    }

    /// Move an unreadable/corrupt file aside; if that fails, protect it from
    /// being overwritten later in this run.
    fn set_aside(&self, file: &Path, why: &str) -> String {
        let (notice, moved) = quarantine(file, why);
        if !moved {
            self.protect(file);
        }
        notice
    }

    fn app_dir(&self) -> PathBuf {
        self.data_home.join(APP_DIR)
    }

    pub fn sessions_dir(&self) -> PathBuf {
        self.app_dir().join(SESSION_SUBDIR)
    }

    /// Absolute path of the index that lists the sessions.
    pub fn index_path(&self) -> PathBuf {
        self.sessions_dir().join(INDEX_FILE)
    }

    /// Absolute path of the preferences file (app-wide, next to `sessions/`).
    pub fn preferences_path(&self) -> PathBuf {
        self.app_dir().join(PREFERENCES_FILE)
    }

    /// Absolute path of one session's solve file. Errors on a malformed id.
    pub fn session_file_path(&self, id: &str) -> Result<PathBuf, String> {
        if !valid_id(id) {
            return Err(format!("invalid session id: {id:?}"));
        }
        Ok(self.sessions_dir().join(format!("{id}.json")))
    }

    /// Read one session's solves. Missing file → no solves and no notice (a
    /// session can exist without a file until its first solve); anything else
    /// that cannot be understood is moved aside and reported.
    pub fn load_session(&self, id: &str) -> LoadResult {
        let file = match self.session_file_path(id) {
            Ok(file) => file,
            Err(message) => {
                return LoadResult {
                    solves: Vec::new(),
                    notice: Some(message),
                };
            }
        };
        let raw = match fs::read_to_string(&file) {
            Ok(raw) => raw,
            Err(error) if error.kind() == ErrorKind::NotFound => {
                return LoadResult {
                    solves: Vec::new(),
                    notice: None,
                };
            }
            Err(error) => {
                let notice = self.set_aside(&file, &format!("unreadable ({error})"));
                return LoadResult {
                    solves: Vec::new(),
                    notice: Some(notice),
                };
            }
        };

        let parsed: ParsedSession = match serde_json::from_str(&raw) {
            Ok(parsed) => parsed,
            Err(error) => {
                let why = match error.classify() {
                    serde_json::error::Category::Syntax | serde_json::error::Category::Eof => {
                        "not valid JSON"
                    }
                    _ => "unrecognised format",
                };
                return LoadResult {
                    solves: Vec::new(),
                    notice: Some(self.set_aside(&file, why)),
                };
            }
        };
        if parsed.version != Some(SESSION_FILE_VERSION) {
            return LoadResult {
                solves: Vec::new(),
                notice: Some(self.set_aside(&file, "unrecognised format")),
            };
        }
        let Some(ParsedSolves { solves, skipped }) = parsed.solves else {
            return LoadResult {
                solves: Vec::new(),
                notice: Some(self.set_aside(&file, "unrecognised format")),
            };
        };

        let notice = (skipped > 0).then(|| {
            // Keep a full copy of the original before any later save replaces
            // the entries this run could not understand.
            let (saved, copied) = preserve_copy(&file, "unreadable solves");
            if !copied {
                self.protect(&file);
            }
            format!(
                "{}: skipped {skipped} unreadable solve(s); {saved}",
                file.display()
            )
        });
        LoadResult { solves, notice }
    }

    /// Read the index. A missing index means "start from the files" (fresh
    /// install or the pre-index layout); anything else that cannot be
    /// understood is moved aside and reported, then the files are used anyway.
    pub fn load_index(&self) -> IndexResult {
        let file = self.index_path();

        let raw = match fs::read_to_string(&file) {
            Ok(raw) => raw,
            // A missing index is the pre-index layout or a fresh install; the
            // files are the truth and the caller writes the rebuilt index.
            Err(error) if error.kind() == ErrorKind::NotFound => {
                return self.rebuilt_index(None);
            }
            Err(error) => {
                let notice = self.set_aside(&file, &format!("unreadable ({error})"));
                let mut index = self.rebuilt_index(Some(notice));
                if self.protected.borrow().contains(&file) {
                    index.rebuilt = false;
                }
                return index;
            }
        };

        let parsed: Value = match serde_json::from_str(&raw) {
            Ok(parsed) => parsed,
            Err(_) => return self.rebuilt_from_bad_index(&file, "not valid JSON"),
        };
        let Some(object) = parsed.as_object() else {
            return self.rebuilt_from_bad_index(&file, "unrecognised format");
        };
        if object.get("version").and_then(Value::as_u64) != Some(INDEX_FILE_VERSION) {
            return self.rebuilt_from_bad_index(&file, "unrecognised format");
        }
        let Some(entries) = object.get("sessions").and_then(Value::as_array) else {
            return self.rebuilt_from_bad_index(&file, "unrecognised format");
        };

        let mut sessions: Vec<SessionEntry> = Vec::with_capacity(entries.len());
        let mut seen: HashSet<String> = HashSet::new();
        let mut seen_names: HashSet<String> = HashSet::new();
        let mut skipped = 0;
        let mut normalised = false;
        for entry in entries {
            let Some((mut candidate, sanitised)) = entry_from(entry) else {
                skipped += 1;
                continue;
            };
            normalised |= sanitised;
            if !seen.insert(candidate.id.clone()) {
                skipped += 1;
                continue;
            }
            if !seen_names.insert(candidate.name.to_lowercase()) {
                let base = candidate.name.clone();
                let mut suffix = 2usize;
                loop {
                    let tail = format!(" ({suffix})");
                    let keep = MAX_NAME_LENGTH.saturating_sub(tail.chars().count());
                    let prefix: String = base.chars().take(keep).collect();
                    let renamed = format!("{}{}", prefix.trim_end(), tail);
                    if seen_names.insert(renamed.to_lowercase()) {
                        candidate.name = renamed;
                        break;
                    }
                    suffix += 1;
                }
                normalised = true;
            }
            sessions.push(candidate);
        }

        if sessions.is_empty() {
            return self.rebuilt_from_bad_index(
                &file,
                "listed no usable sessions; rebuilt from the files on disk",
            );
        }

        let active = object.get("active").and_then(Value::as_str);
        let known_active = active.filter(|active| seen.contains(*active));
        let active_id = known_active
            .map(str::to_string)
            .unwrap_or_else(|| sessions[0].id.clone());

        let mut reasons = Vec::new();
        if skipped > 0 {
            reasons.push(format!("skipped {skipped} unreadable session(s)"));
        }
        if normalised {
            reasons.push("normalised session entries".to_string());
        }
        let notice =
            (!reasons.is_empty()).then(|| format!("{}: {}", file.display(), reasons.join("; ")));
        IndexResult {
            sessions,
            active_id: Some(active_id),
            notice,
            // A dropped active id, a skipped entry or a normalised field
            // leaves a file that does not describe what the app is showing,
            // so write it back.
            rebuilt: skipped > 0 || normalised || known_active.is_none(),
        }
    }

    fn rebuilt_from_bad_index(&self, file: &Path, why: &str) -> IndexResult {
        let notice = self.set_aside(file, why);
        let mut index = self.rebuilt_index(Some(notice));
        if self.protected.borrow().contains(file) {
            index.rebuilt = false;
        }
        index
    }

    /// Use the session files as the index, marked for writing back only when
    /// the directory could be listed completely.
    fn rebuilt_index(&self, notice: Option<String>) -> IndexResult {
        let files = self.rebuild_from_files();
        let notice = match (notice, files.problem) {
            (Some(a), Some(b)) => Some(format!("{a}; {b}")),
            (Some(only), None) | (None, Some(only)) => Some(only),
            (None, None) => None,
        };
        IndexResult {
            sessions: files.sessions,
            active_id: files.active_id,
            notice,
            rebuilt: files.complete,
        }
    }

    /// Write the index now. Rare — only create / rename / delete / switch
    /// change it — so there is nothing to debounce, and an immediate atomic
    /// write means a crash right after deleting a session cannot leave a ghost
    /// entry behind.
    pub fn save_index(&self, sessions: &[SessionEntry], active_id: Option<&str>) -> bool {
        let Some(data) = document(&IndexFile {
            version: INDEX_FILE_VERSION,
            active: active_id,
            sessions,
        }) else {
            return false;
        };
        self.write_atomically(&self.index_path(), &data, "session index")
    }

    /// Read the preferences. A missing file means "defaults"; anything else
    /// that cannot be understood is moved aside and reported, then the defaults
    /// are used anyway. Field-level validation happens in core.
    pub fn load_preferences(&self) -> PreferencesResult {
        let file = self.preferences_path();

        let raw = match fs::read_to_string(&file) {
            Ok(raw) => raw,
            Err(error) if error.kind() == ErrorKind::NotFound => {
                return PreferencesResult {
                    preferences: normalize_preferences(None),
                    notice: None,
                };
            }
            Err(error) => {
                return PreferencesResult {
                    preferences: normalize_preferences(None),
                    notice: Some(self.set_aside(&file, &format!("unreadable ({error})"))),
                };
            }
        };

        let parsed: Value = match serde_json::from_str(&raw) {
            Ok(parsed) => parsed,
            Err(_) => {
                return PreferencesResult {
                    preferences: normalize_preferences(None),
                    notice: Some(self.set_aside(&file, "not valid JSON")),
                };
            }
        };
        let recognised = parsed
            .as_object()
            .and_then(|object| object.get("version"))
            .and_then(Value::as_u64)
            == Some(PREFERENCES_FILE_VERSION as u64);
        if !recognised {
            return PreferencesResult {
                preferences: normalize_preferences(None),
                notice: Some(self.set_aside(&file, "unrecognised format")),
            };
        }

        PreferencesResult {
            preferences: normalize_preferences(Some(&parsed)),
            notice: None,
        }
    }

    /// Write the preferences now. A few dozen bytes, changed only when the user
    /// moves a setting — nothing to debounce.
    pub fn save_preferences(&self, preferences: &Preferences) -> bool {
        let Some(data) = document(&PreferencesFile {
            version: PREFERENCES_FILE_VERSION,
            preferences,
        }) else {
            return false;
        };
        self.write_atomically(&self.preferences_path(), &data, "preferences")
    }

    /// Queue a save from a solve slice, copying it for later. Kept for callers
    /// that do not own a shared [`Session`](crate::core::session::Session).
    pub fn schedule_save(&mut self, id: &str, solves: &[Solve]) {
        let file = match self.session_file_path(id) {
            Ok(file) => file,
            Err(message) => {
                eprintln!("[store] {message}");
                return;
            }
        };
        self.pending
            .insert(file, PendingSave::Solves(solves.to_vec()));
    }

    /// Queue a save backed by the live shared session. [`Store::flush`] reads
    /// the current solves then, so a burst of changes pays for neither a copy
    /// per change nor a JSON snapshot per change. Keyed by file path, so the
    /// queued write still belongs to its own session after a switch.
    pub fn schedule_session_save(
        &mut self,
        id: &str,
        session: &Rc<RefCell<crate::core::session::Session>>,
    ) {
        let file = match self.session_file_path(id) {
            Ok(file) => file,
            Err(message) => {
                eprintln!("[store] {message}");
                return;
            }
        };
        self.pending
            .insert(file, PendingSave::Session(Rc::downgrade(session)));
    }

    /// Whether anything is queued — the UI's debounce timer can stop when not.
    pub fn has_pending(&self) -> bool {
        !self.pending.is_empty()
    }

    /// Take the pending saves as a detached snapshot for a background write.
    /// Shared sessions are read once here, so newer edits during the write
    /// stay queued for the next flush instead of changing this snapshot.
    pub fn take_pending_batch(&mut self) -> Option<PendingBatch> {
        if self.pending.is_empty() {
            return None;
        }
        let protected = self.protected.borrow().clone();
        let mut entries = Vec::with_capacity(self.pending.len());
        for (file, pending) in std::mem::take(&mut self.pending) {
            let solves = match pending {
                PendingSave::Solves(solves) => solves,
                PendingSave::Session(session) => {
                    let Some(session) = session.upgrade() else {
                        continue;
                    };
                    session.borrow().solves().to_vec()
                }
            };
            entries.push((file, solves));
        }
        if entries.is_empty() {
            None
        } else {
            Some(PendingBatch { entries, protected })
        }
    }

    /// Put failed background writes back unless a newer save replaced them.
    pub fn restore_failed(&mut self, failed: Vec<(PathBuf, Vec<Solve>)>) {
        for (file, solves) in failed {
            self.pending
                .entry(file)
                .or_insert(PendingSave::Solves(solves));
        }
    }

    /// Write every pending change immediately. Safe when nothing is pending.
    /// A failed write keeps its entry: it is retried at the next flush rather
    /// than dropping the solve that produced it.
    pub fn flush(&mut self) -> bool {
        let writes = std::mem::take(&mut self.pending);
        let mut all_saved = true;
        for (file, pending) in writes {
            let data = match &pending {
                PendingSave::Solves(solves) => document(&SessionFile {
                    version: SESSION_FILE_VERSION,
                    solves,
                }),
                PendingSave::Session(session) => {
                    let Some(session) = session.upgrade() else {
                        continue;
                    };
                    document(&SessionFile {
                        version: SESSION_FILE_VERSION,
                        solves: session.borrow().solves(),
                    })
                }
            };
            let Some(data) = data else {
                all_saved = false;
                self.pending.insert(file, pending);
                continue;
            };
            if !self.write_atomically(&file, &data, "session data") {
                all_saved = false;
                self.pending.insert(file, pending);
            }
        }
        all_saved
    }

    /// Forget any queued write for a session — used before its file goes away.
    pub fn drop_pending(&mut self, id: &str) {
        if let Ok(file) = self.session_file_path(id) {
            self.pending.remove(&file);
        }
    }

    /// Delete a session's file. The queued write is dropped first: a save that
    /// was scheduled a moment before the delete would otherwise resurrect the
    /// file and leave an orphan the index no longer knows about.
    pub fn delete_session_file(&mut self, id: &str) {
        let Ok(file) = self.session_file_path(id) else {
            return;
        };
        self.drop_pending(id);
        match fs::remove_file(&file) {
            Ok(()) => {}
            Err(error) if error.kind() == ErrorKind::NotFound => {}
            Err(error) => eprintln!("[store] could not remove {}: {error}", file.display()),
        }
    }

    /// Rebuild the session list from the files themselves. This is both the
    /// first-run path (no index yet — including the pre-index single
    /// `default.json`) and the recovery path after an index was quarantined:
    /// solves are never lost because a list of them broke. Names fall back to a
    /// humanised id, which is the best a file name can offer.
    fn rebuild_from_files(&self) -> RebuiltFiles {
        let entries = match fs::read_dir(self.sessions_dir()) {
            Ok(entries) => entries,
            Err(error) if error.kind() == ErrorKind::NotFound => {
                return RebuiltFiles {
                    sessions: Vec::new(),
                    active_id: None,
                    complete: true,
                    problem: None,
                };
            }
            Err(error) => {
                let problem = format!("could not list {}: {error}", self.sessions_dir().display());
                eprintln!("[store] {problem}");
                return RebuiltFiles {
                    sessions: Vec::new(),
                    active_id: None,
                    complete: false,
                    problem: Some(problem),
                };
            }
        };

        let mut names = Vec::new();
        let mut problem = None;
        for entry in entries {
            match entry {
                Ok(entry) => {
                    if let Ok(name) = entry.file_name().into_string() {
                        names.push(name);
                    }
                }
                Err(error) => {
                    problem = Some(format!(
                        "could not list all of {}: {error}",
                        self.sessions_dir().display()
                    ));
                }
            }
        }

        let mut ids: Vec<&str> = names
            .iter()
            .filter_map(|name| session_id_from_file_name(name))
            .collect();
        ids.sort_unstable();
        let sessions: Vec<SessionEntry> = ids
            .into_iter()
            .map(|id| SessionEntry::new(id, human_name(id)))
            .collect();

        let active_id = if sessions.iter().any(|entry| entry.id == DEFAULT_SESSION) {
            Some(DEFAULT_SESSION.to_string())
        } else {
            sessions.first().map(|entry| entry.id.clone())
        };
        RebuiltFiles {
            sessions,
            active_id,
            complete: problem.is_none(),
            problem,
        }
    }

    /// Atomic: bytes to `<file>.tmp`, fsynced, then renamed over the target;
    /// the directory is synced too so the rename survives a power loss.
    fn write_atomically(&self, file: &Path, data: &str, what: &str) -> bool {
        write_atomically(file, data, what, &self.protected.borrow())
    }
}

fn write_atomically(file: &Path, data: &str, what: &str, protected: &HashSet<PathBuf>) -> bool {
    use std::io::Write;

    if protected.contains(file) {
        eprintln!(
            "[store] refusing to overwrite {what} at {}: it could not be read or preserved",
            file.display()
        );
        return false;
    }
    let result = (|| -> std::io::Result<()> {
        if let Some(parent) = file.parent() {
            fs::create_dir_all(parent)?;
        }
        let (temp, mut handle) = create_temp(file)?;
        let written = (|| -> std::io::Result<()> {
            handle.write_all(data.as_bytes())?;
            handle.sync_all()?;
            drop(handle);
            fs::rename(&temp, file)?;
            #[cfg(unix)]
            if let Some(parent) = file.parent() {
                fs::File::open(parent)?.sync_all()?;
            }
            Ok(())
        })();
        if written.is_err() {
            let _ = fs::remove_file(&temp);
        }
        written
    })();
    match result {
        Ok(()) => true,
        Err(error) => {
            eprintln!(
                "[store] could not write {what} to {}: {error}",
                file.display()
            );
            false
        }
    }
}

struct RebuiltFiles {
    sessions: Vec<SessionEntry>,
    active_id: Option<String>,
    complete: bool,
    problem: Option<String>,
}

static TEMP_COUNTER: AtomicU64 = AtomicU64::new(0);

/// A unique sibling temp path for `file`, built without converting a non-UTF-8
/// path to text. `create_new` means another process or stale file cannot make
/// us follow or truncate the wrong file.
fn temp_path(file: &Path) -> PathBuf {
    let mut name: OsString = file.as_os_str().to_os_string();
    name.push(format!(
        ".{}.{}.tmp",
        std::process::id(),
        TEMP_COUNTER.fetch_add(1, Ordering::Relaxed)
    ));
    PathBuf::from(name)
}

fn create_temp(file: &Path) -> std::io::Result<(PathBuf, fs::File)> {
    for _ in 0..100 {
        let temp = temp_path(file);
        match fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .open(&temp)
        {
            Ok(handle) => return Ok((temp, handle)),
            Err(error) if error.kind() == ErrorKind::AlreadyExists => continue,
            Err(error) => return Err(error),
        }
    }
    Err(std::io::Error::new(
        ErrorKind::AlreadyExists,
        "could not create a unique temporary file",
    ))
}

/// `XDG_DATA_HOME` when absolute, otherwise the platform's user-data directory.
fn data_home() -> PathBuf {
    if let Some(xdg) = std::env::var_os("XDG_DATA_HOME") {
        let path = PathBuf::from(xdg);
        if path.is_absolute() {
            return path;
        }
    }
    #[cfg(windows)]
    if let Some(local_app_data) = std::env::var_os("LOCALAPPDATA") {
        return PathBuf::from(local_app_data);
    }
    #[cfg(target_os = "macos")]
    if let Some(home) = std::env::var_os("HOME") {
        return PathBuf::from(home)
            .join("Library")
            .join("Application Support");
    }
    #[cfg(not(target_os = "macos"))]
    if let Some(home) = std::env::var_os("HOME") {
        return PathBuf::from(home).join(".local").join("share");
    }
    // With HOME unset, GLib resolves the passwd/home directory (or the
    // platform equivalent) instead of letting the app write data relative to
    // whatever working directory it was started from.
    glib::user_data_dir()
}

/// One solve as it may legally appear in a session file. Consumes the JSON
/// object so the strings parsed from it move into the solve instead of being
/// copied once more.
fn solve_from(value: Value) -> Option<Solve> {
    let Value::Object(object) = value else {
        return None;
    };
    let mut id = None;
    let mut time_ms = None;
    let mut scramble = None;
    let mut scramble_type = None;
    let mut created_at_ms = None;
    let mut penalty = None;
    let mut comment = None;
    for (key, value) in object {
        match key.as_str() {
            "id" => id = value.as_u64(),
            "timeMs" => {
                time_ms = value
                    .as_f64()
                    .filter(|time| time.is_finite() && *time >= 0.0)
            }
            "scramble" => match value {
                Value::String(text) => scramble = Some(text),
                _ => return None,
            },
            "scrambleType" => match value {
                Value::String(text) => scramble_type = Some(text),
                _ => return None,
            },
            "createdAtMs" => created_at_ms = value.as_f64().filter(|value| value.is_finite()),
            // Both fields are optional, so absent is always fine (files written
            // before they existed). A present one must be of the exact shape
            // the rest of the app assumes — an unrecognised penalty would
            // silently become "OK" in the statistics, and an unbounded comment
            // could not be shown meaningfully, so both reject the whole solve
            // and it is skipped with a notice.
            "penalty" => match value {
                Value::String(kind) if kind == "plus2" => {
                    penalty = Some(crate::core::time::Penalty::Plus2)
                }
                Value::String(kind) if kind == "dnf" => {
                    penalty = Some(crate::core::time::Penalty::Dnf)
                }
                _ => return None,
            },
            "comment" => match value {
                Value::String(text) if text.chars().count() <= MAX_COMMENT_LENGTH => {
                    comment = Some(text)
                }
                _ => return None,
            },
            _ => {}
        }
    }

    Some(Solve {
        id: id?,
        time_ms: time_ms?,
        scramble: scramble?,
        scramble_type: scramble_type?,
        created_at_ms: created_at_ms?,
        penalty,
        comment,
    })
}

/// A session entry as it may legally appear in the index, plus whether a
/// malformed optional field had to be dropped.
fn entry_from(value: &Value) -> Option<(SessionEntry, bool)> {
    let object = value.as_object()?;
    let id = object.get("id")?.as_str()?.to_string();
    if !valid_id(&id) {
        return None;
    }
    let name = object.get("name")?.as_str()?.trim().to_string();
    if name.is_empty() || name.chars().count() > MAX_NAME_LENGTH {
        return None;
    }
    // Optional, and shape-checked at load: the index is hand-editable, and an
    // unknown or non-string type must not reach the dropdowns.
    let raw_type = object.get("scrambleType");
    let valid_type = raw_type
        .and_then(Value::as_str)
        .filter(|value| is_scramble_type(value));
    let scramble_type = valid_type.map(str::to_string);
    let sanitised = raw_type.is_some() && valid_type.is_none();
    Some((
        SessionEntry {
            id,
            name,
            scramble_type,
        },
        sanitised,
    ))
}

/// 'meet-weekly' → 'Meet weekly' — what a recovered session is called.
fn human_name(id: &str) -> String {
    let words = id.replace('-', " ");
    let mut chars = words.chars();
    match chars.next() {
        Some(first) => first.to_uppercase().collect::<String>() + chars.as_str(),
        None => words,
    }
}

fn backup_path(file: &Path, tag: &str) -> PathBuf {
    let millis = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |elapsed| elapsed.as_millis());
    let mut candidate = file.as_os_str().to_os_string();
    candidate.push(format!(".{tag}-{millis}"));
    let mut candidate = PathBuf::from(candidate);
    let mut suffix = 2u64;
    while candidate.exists() {
        let mut next = file.as_os_str().to_os_string();
        next.push(format!(".{tag}-{millis}-{suffix}"));
        candidate = PathBuf::from(next);
        suffix += 1;
    }
    candidate
}

/// Move a damaged file aside; returns the notice and whether the original is
/// no longer in the way.
fn quarantine(file: &Path, why: &str) -> (String, bool) {
    let backup = backup_path(file, "corrupt");
    match fs::rename(file, &backup) {
        Ok(()) => (
            format!(
                "{} was {why}; moved to {}",
                file.display(),
                backup.display()
            ),
            true,
        ),
        Err(error) => (
            format!(
                "{} was {why} and could not be moved aside: {error}",
                file.display()
            ),
            false,
        ),
    }
}

/// Copy a damaged file to a sidecar without moving it, so the readable part
/// can keep being used while the original bytes survive the next save.
fn preserve_copy(file: &Path, why: &str) -> (String, bool) {
    let backup = backup_path(file, "corrupt");
    match fs::copy(file, &backup) {
        Ok(_) => (
            format!(
                "{} had {why}; original copied to {}",
                file.display(),
                backup.display()
            ),
            true,
        ),
        Err(error) => (
            format!(
                "{} had {why} and could not be backed up: {error}",
                file.display()
            ),
            false,
        ),
    }
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::{AtomicU32, Ordering};

    use serde_json::json;

    use super::*;
    use crate::core::preferences::{ColorScheme, MAX_HOLD_THRESHOLD_MS};
    use crate::core::time::Penalty;

    static COUNTER: AtomicU32 = AtomicU32::new(0);

    /// A throwaway data home per test, removed when the guard drops.
    struct TempHome {
        path: PathBuf,
    }

    impl TempHome {
        fn new() -> Self {
            let mut path = std::env::temp_dir();
            path.push(format!(
                "puzzle-timer-store-{}-{}",
                std::process::id(),
                COUNTER.fetch_add(1, Ordering::Relaxed)
            ));
            fs::create_dir_all(&path).expect("temp dir");
            Self { path }
        }
    }

    impl Drop for TempHome {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.path);
        }
    }

    fn store() -> (TempHome, Store) {
        let home = TempHome::new();
        let store = Store::with_data_home(&home.path);
        (home, store)
    }

    fn solve(id: u64) -> Solve {
        Solve {
            id,
            time_ms: 1000.0 * id as f64,
            scramble: "R U R' U'".into(),
            scramble_type: "333".into(),
            created_at_ms: 1_700_000_000_000.0 + id as f64,
            penalty: None,
            comment: None,
        }
    }

    fn write_session_file(store: &Store, name: &str, contents: &str) {
        fs::create_dir_all(store.sessions_dir()).expect("sessions dir");
        fs::write(store.sessions_dir().join(name), contents).expect("write");
    }

    fn files_in_sessions_dir(store: &Store) -> Vec<String> {
        fs::read_dir(store.sessions_dir())
            .map(|entries| {
                entries
                    .filter_map(Result::ok)
                    .filter_map(|entry| entry.file_name().into_string().ok())
                    .collect()
            })
            .unwrap_or_default()
    }

    #[test]
    fn adopts_an_index_less_default_json_as_the_default_session() {
        let (_home, store) = store();
        write_session_file(
            &store,
            "default.json",
            &format!(
                "{}\n",
                serde_json::to_string_pretty(&json!({
                    "version": 1,
                    "solves": [solve(1), solve(2)],
                }))
                .expect("JSON")
            ),
        );

        let index = store.load_index();

        assert_eq!(index.notice, None);
        assert_eq!(
            index.sessions,
            vec![SessionEntry::new("default", "Default")]
        );
        assert_eq!(index.active_id.as_deref(), Some("default"));

        let loaded = store.load_session("default");
        assert_eq!(loaded.notice, None);
        let ids: Vec<u64> = loaded.solves.iter().map(|solve| solve.id).collect();
        assert_eq!(ids, vec![1, 2]);
    }

    #[test]
    fn finds_every_session_file_when_the_index_is_missing() {
        let (_home, store) = store();
        write_session_file(&store, "default.json", r#"{"version": 1, "solves": []}"#);
        write_session_file(
            &store,
            "meet-weekly.json",
            &format!(
                r#"{{"version": 1, "solves": [{}]}}"#,
                serde_json::to_string(&solve(1)).expect("JSON")
            ),
        );

        let index = store.load_index();

        assert_eq!(
            index.sessions,
            vec![
                SessionEntry::new("default", "Default"),
                SessionEntry::new("meet-weekly", "Meet weekly"),
            ]
        );
        assert_eq!(index.active_id.as_deref(), Some("default"));
        // Rebuilt from the files, so the caller has to write it back once.
        assert!(index.rebuilt);
    }

    #[test]
    fn a_readable_index_is_not_rebuilt() {
        let (_home, store) = store();
        store.save_index(
            &[
                SessionEntry::new("default", "Default"),
                SessionEntry::new("meet-weekly", "Meet weekly"),
            ],
            Some("meet-weekly"),
        );

        assert!(!store.load_index().rebuilt);
    }

    #[test]
    fn starts_from_nothing_on_a_fresh_install() {
        let (_home, store) = store();
        let index = store.load_index();
        assert_eq!(index.sessions, vec![]);
        assert_eq!(index.active_id, None);
        assert_eq!(index.notice, None);
    }

    #[test]
    fn round_trips_sessions_names_and_the_active_id() {
        let (_home, store) = store();
        store.save_index(
            &[
                SessionEntry::new("default", "Default"),
                SessionEntry::new("meet-weekly", "Meet weekly"),
            ],
            Some("meet-weekly"),
        );

        let index = store.load_index();

        assert_eq!(index.notice, None);
        assert_eq!(
            index.sessions,
            vec![
                SessionEntry::new("default", "Default"),
                SessionEntry::new("meet-weekly", "Meet weekly"),
            ]
        );
        assert_eq!(index.active_id.as_deref(), Some("meet-weekly"));
    }

    #[test]
    fn falls_back_to_the_first_session_when_the_stored_active_id_is_unknown() {
        let (_home, store) = store();
        store.save_index(&[SessionEntry::new("default", "Default")], Some("gone"));
        assert_eq!(store.load_index().active_id.as_deref(), Some("default"));
    }

    #[test]
    fn writes_files_in_the_original_key_order_and_number_shape() {
        let (_home, mut store) = store();

        store.save_index(&[SessionEntry::new("default", "Default")], Some("default"));
        let index = fs::read_to_string(store.index_path()).expect("index");
        assert!(
            index
                .starts_with("{\n  \"version\": 1,\n  \"active\": \"default\",\n  \"sessions\": ["),
            "got {index}"
        );

        store.schedule_save("default", &[solve(1)]);
        store.flush();
        let session =
            fs::read_to_string(store.session_file_path("default").expect("path")).expect("session");
        assert!(
            session.starts_with(
                "{\n  \"version\": 1,\n  \"solves\": [\n    {\n      \"id\": 1,\n      \"timeMs\": 1000,"
            ),
            "got {session}"
        );
        // Whole timestamps read like JavaScript's, not `1700000000001.0`.
        assert!(!session.contains(".0"), "got {session}");

        store.save_preferences(&Preferences::default());
        let preferences = fs::read_to_string(store.preferences_path()).expect("prefs");
        assert!(
            preferences.starts_with("{\n  \"version\": 1,\n  \"holdThresholdMs\": 550,"),
            "got {preferences}"
        );
        assert!(!preferences.contains(".0"), "got {preferences}");
    }

    #[test]
    fn round_trips_each_session_scramble_type_dropping_bad_values() {
        let (_home, store) = store();
        store.save_index(
            &[
                SessionEntry::new("default", "Default"),
                SessionEntry {
                    id: "four".into(),
                    name: "4x4 practice".into(),
                    scramble_type: Some("444wca".into()),
                },
            ],
            Some("four"),
        );

        assert_eq!(
            store.load_index().sessions,
            vec![
                SessionEntry::new("default", "Default"),
                SessionEntry {
                    id: "four".into(),
                    name: "4x4 practice".into(),
                    scramble_type: Some("444wca".into()),
                },
            ]
        );

        // The index is hand-editable: a non-string or empty type must not reach
        // the dropdowns, while the entry itself stays listed.
        write_session_file(
            &store,
            "_index.json",
            &json!({
                "version": 1,
                "active": "default",
                "sessions": [
                    { "id": "default", "name": "Default" },
                    { "id": "weird", "name": "Weird", "scrambleType": 42 },
                    { "id": "blank", "name": "Blank", "scrambleType": "" },
                ],
            })
            .to_string(),
        );

        assert_eq!(
            store.load_index().sessions,
            vec![
                SessionEntry::new("default", "Default"),
                SessionEntry::new("weird", "Weird"),
                SessionEntry::new("blank", "Blank"),
            ]
        );
    }

    #[test]
    fn skips_unreadable_index_entries_and_says_so() {
        let (_home, store) = store();
        write_session_file(
            &store,
            "_index.json",
            &json!({
                "version": 1,
                "active": "../escape",
                "sessions": [
                    { "id": "default", "name": "Default" },
                    { "id": "../../etc/passwd", "name": "Nope" },
                    { "id": "empty", "name": "   " },
                    { "id": "ok", "name": "Fine" },
                ],
            })
            .to_string(),
        );

        let index = store.load_index();

        assert_eq!(
            index.sessions,
            vec![
                SessionEntry::new("default", "Default"),
                SessionEntry::new("ok", "Fine"),
            ]
        );
        assert_eq!(index.active_id.as_deref(), Some("default")); // the bad active id fell back
        assert!(
            index
                .notice
                .expect("notice")
                .contains("skipped 2 unreadable session(s)")
        );
    }

    #[test]
    fn quarantines_an_unparseable_index_and_rebuilds_from_the_files() {
        let (_home, store) = store();
        write_session_file(
            &store,
            "default.json",
            &format!(
                r#"{{"version": 1, "solves": [{}]}}"#,
                serde_json::to_string(&solve(1)).expect("JSON")
            ),
        );
        write_session_file(&store, "_index.json", "{ not json");

        let index = store.load_index();

        let notice = index.notice.expect("notice");
        assert!(notice.contains("moved to"), "{notice}");
        assert_eq!(
            index.sessions,
            vec![SessionEntry::new("default", "Default")]
        );
        assert_eq!(index.active_id.as_deref(), Some("default"));
        let files = files_in_sessions_dir(&store);
        assert!(
            files
                .iter()
                .any(|name| name.starts_with("_index.json.corrupt-"))
        );
        assert!(files.contains(&"default.json".to_string())); // solves untouched
    }

    #[test]
    fn quarantines_an_index_of_the_wrong_version_rather_than_overwriting_it() {
        let (_home, store) = store();
        write_session_file(
            &store,
            "_index.json",
            r#"{"version": 99, "active": "a", "sessions": [{"id": "a", "name": "A"}]}"#,
        );

        let index = store.load_index();

        let notice = index.notice.expect("notice");
        assert!(notice.contains("unrecognised format"), "{notice}");
        assert_eq!(index.sessions, vec![]);
        assert!(
            files_in_sessions_dir(&store)
                .iter()
                .any(|name| name.starts_with("_index.json.corrupt-"))
        );
    }

    #[test]
    fn writes_atomically_and_reads_back_what_it_wrote() {
        let (_home, mut store) = store();
        store.schedule_save("practice", &[solve(1), solve(2)]);
        store.flush();

        let ids: Vec<u64> = store
            .load_session("practice")
            .solves
            .iter()
            .map(|solve| solve.id)
            .collect();
        assert_eq!(ids, vec![1, 2]);
        let files = files_in_sessions_dir(&store);
        assert!(files.contains(&"practice.json".to_string()));
        assert!(!files.contains(&"practice.json.tmp".to_string())); // renamed
    }

    #[test]
    fn a_pending_batch_snapshots_the_session_when_taken() {
        let (_home, mut store) = store();
        let session = Rc::new(RefCell::new(crate::core::session::Session::new(vec![
            solve(1),
        ])));
        store.schedule_session_save("default", &session);
        let batch = store.take_pending_batch().expect("pending batch");
        session
            .borrow_mut()
            .add(crate::core::session::NewSolve::new(
                2_000.0,
                "R U R'",
                "333",
                1_700_000_000_000.0,
            ));

        let outcome = batch.write();
        assert!(outcome.all_saved);
        assert!(outcome.failed.is_empty());
        let loaded = store.load_session("default");
        assert_eq!(loaded.solves, vec![solve(1)]);
    }

    #[test]
    fn a_scheduled_shared_session_writes_its_latest_solves_at_flush() {
        let (_home, mut store) = store();
        let session = Rc::new(RefCell::new(crate::core::session::Session::new(vec![
            solve(1),
        ])));
        store.schedule_session_save("default", &session);
        session
            .borrow_mut()
            .add(crate::core::session::NewSolve::new(
                2_000.0,
                "R U R'",
                "333",
                1_700_000_000_000.0,
            ));

        assert!(store.flush());
        let loaded = store.load_session("default");
        assert_eq!(loaded.notice, None);
        let ids: Vec<u64> = loaded.solves.iter().map(|solve| solve.id).collect();
        assert_eq!(ids, vec![1, 2]);
        assert_eq!(loaded.solves[1].time_ms, 2_000.0);
    }

    #[test]
    fn keeps_queued_writes_apart_per_session() {
        let (_home, mut store) = store();
        store.schedule_save("alpha", &[solve(1)]);
        store.schedule_save("beta", &[solve(1), solve(2)]);
        store.flush();

        assert_eq!(store.load_session("alpha").solves.len(), 1);
        assert_eq!(store.load_session("beta").solves.len(), 2);
    }

    #[test]
    fn reports_an_unparseable_session_file_instead_of_starting_a_new_one() {
        let (_home, store) = store();
        write_session_file(&store, "broken.json", "nonsense");

        let loaded = store.load_session("broken");

        assert_eq!(loaded.solves, vec![]);
        let notice = loaded.notice.expect("notice");
        assert!(
            notice.contains("not valid JSON") && notice.contains("moved to"),
            "{notice}"
        );
        assert!(
            files_in_sessions_dir(&store)
                .iter()
                .any(|name| name.starts_with("broken.json.corrupt-"))
        );
    }

    #[test]
    fn treats_a_missing_file_as_an_empty_session_not_as_damage() {
        let (_home, store) = store();
        assert_eq!(
            store.load_session("brand-new"),
            LoadResult {
                solves: vec![],
                notice: None
            }
        );
    }

    #[test]
    fn refuses_to_build_a_path_from_a_malformed_id() {
        let (_home, store) = store();
        for id in ["../escape", "UPPER", ""] {
            let error = store.session_file_path(id).expect_err("invalid id");
            assert!(error.contains("invalid session id"), "{error}");
        }
    }

    #[test]
    fn names_a_session_file_only_after_its_id_never_its_display_name() {
        let (_home, mut store) = store();
        store.schedule_save("meet-weekly", &[solve(1)]);
        store.flush();
        let files = files_in_sessions_dir(&store);
        assert!(files.contains(&"meet-weekly.json".to_string()));
        assert!(!files.contains(&"Meet weekly.json".to_string()));
    }

    #[test]
    fn round_trips_a_solve_with_a_penalty_and_a_comment() {
        let (_home, mut store) = store();
        store.schedule_save(
            "practice",
            &[
                Solve {
                    penalty: Some(Penalty::Plus2),
                    comment: Some("lockup".into()),
                    ..solve(1)
                },
                Solve {
                    penalty: Some(Penalty::Dnf),
                    ..solve(2)
                },
                solve(3), // plain OK solve — carries neither field
            ],
        );
        store.flush();

        let loaded = store.load_session("practice");

        assert_eq!(loaded.notice, None);
        assert_eq!(
            loaded.solves,
            vec![
                Solve {
                    penalty: Some(Penalty::Plus2),
                    comment: Some("lockup".into()),
                    ..solve(1)
                },
                Solve {
                    penalty: Some(Penalty::Dnf),
                    ..solve(2)
                },
                solve(3),
            ]
        );
    }

    #[test]
    fn still_loads_a_file_written_before_penalties_existed() {
        let (_home, store) = store();
        write_session_file(
            &store,
            "default.json",
            &format!(
                r#"{{"version": 1, "solves": [{}]}}"#,
                serde_json::to_string(&solve(1)).expect("JSON")
            ),
        );
        assert_eq!(
            store.load_session("default"),
            LoadResult {
                solves: vec![solve(1)],
                notice: None
            }
        );
    }

    #[test]
    fn skips_a_solve_whose_penalty_is_not_plus2_or_dnf() {
        let (_home, store) = store();
        write_session_file(
            &store,
            "practice.json",
            &json!({
                "version": 1,
                "solves": [
                    solve(1),
                    { "id": 2, "timeMs": 2000, "scramble": "x", "scrambleType": "333", "createdAtMs": 1, "penalty": "plus5" },
                    { "id": 3, "timeMs": 3000, "scramble": "x", "scrambleType": "333", "createdAtMs": 1, "penalty": 7 },
                ],
            })
            .to_string(),
        );

        let loaded = store.load_session("practice");

        let ids: Vec<u64> = loaded.solves.iter().map(|solve| solve.id).collect();
        assert_eq!(ids, vec![1]);
        assert!(
            loaded
                .notice
                .expect("notice")
                .contains("skipped 2 unreadable solve")
        );
    }

    #[test]
    fn skips_a_solve_whose_comment_is_malformed_or_absurdly_long() {
        let (_home, store) = store();
        let long = "x".repeat(MAX_COMMENT_LENGTH + 1);
        write_session_file(
            &store,
            "practice.json",
            &json!({
                "version": 1,
                "solves": [
                    solve(1),
                    { "id": 2, "timeMs": 2000, "scramble": "x", "scrambleType": "333", "createdAtMs": 1, "comment": 42 },
                    { "id": 3, "timeMs": 3000, "scramble": "x", "scrambleType": "333", "createdAtMs": 1, "comment": long },
                ],
            })
            .to_string(),
        );

        let loaded = store.load_session("practice");

        let ids: Vec<u64> = loaded.solves.iter().map(|solve| solve.id).collect();
        assert_eq!(ids, vec![1]);
        assert!(
            loaded
                .notice
                .expect("notice")
                .contains("skipped 2 unreadable solve")
        );
    }

    #[test]
    fn accepts_a_comment_right_up_to_the_shared_limit() {
        let (_home, mut store) = store();
        store.schedule_save(
            "practice",
            &[Solve {
                comment: Some("x".repeat(MAX_COMMENT_LENGTH)),
                ..solve(1)
            }],
        );
        store.flush();
        assert_eq!(store.load_session("practice").notice, None);
    }

    #[test]
    fn deleting_a_session_removes_the_file_and_the_queued_write() {
        let (_home, mut store) = store();
        store.schedule_save("gone", &[solve(1)]);
        store.flush();
        store.schedule_save("gone", &[solve(1), solve(2)]); // queued, not written
        assert!(files_in_sessions_dir(&store).contains(&"gone.json".to_string()));

        store.delete_session_file("gone");

        assert!(!files_in_sessions_dir(&store).contains(&"gone.json".to_string()));
        store.flush(); // the queued write must not resurrect it
        assert!(!files_in_sessions_dir(&store).contains(&"gone.json".to_string()));
        assert_eq!(
            store.load_session("gone"),
            LoadResult {
                solves: vec![],
                notice: None
            }
        );
    }

    #[test]
    fn is_happy_to_delete_a_session_that_never_had_a_file() {
        let (_home, mut store) = store();
        store.delete_session_file("never-existed");
    }

    #[test]
    fn preferences_start_from_the_defaults_when_no_file_exists() {
        let (_home, store) = store();
        let loaded = store.load_preferences();
        assert_eq!(loaded.notice, None);
        assert_eq!(loaded.preferences, Preferences::default());
    }

    #[test]
    fn round_trips_every_setting_through_prefs_json() {
        let (_home, store) = store();
        let preferences = Preferences {
            hold_threshold_ms: 550.0,
            inspection: false,
            inspection_sound: false,
            scramble_image: false,
            pre_scramble: "y".into(),
            mouse_start: true,
            stackmat_input: true,
            stackmat_device: "alsa_input.test".into(),
            color_scheme: ColorScheme::Dark,
            language: crate::core::i18n::Language::ZhCn,
            timer_scale: 1.25,
            scramble_scale: 0.9,
            diagram_scale: 0.5,
        };

        store.save_preferences(&preferences);
        let loaded = store.load_preferences();

        assert_eq!(loaded.notice, None);
        assert_eq!(loaded.preferences, preferences);
        let raw = fs::read_to_string(store.preferences_path()).expect("prefs file");
        assert!(raw.contains("\"version\": 1"), "{raw}");
        // Atomic, like everything else: the temp file is renamed, not left behind.
        let leftovers = fs::read_dir(store.app_dir())
            .map(|entries| {
                entries
                    .filter_map(Result::ok)
                    .any(|entry| entry.file_name().to_string_lossy().ends_with(".tmp"))
            })
            .unwrap_or(false);
        assert!(!leftovers);
    }

    #[test]
    fn quarantines_an_unparseable_preferences_file_and_starts_from_defaults() {
        let (_home, store) = store();
        fs::create_dir_all(store.app_dir()).expect("app dir");
        fs::write(store.preferences_path(), "{ not json").expect("write");

        let loaded = store.load_preferences();

        assert_eq!(loaded.preferences, Preferences::default());
        let notice = loaded.notice.expect("notice");
        assert!(
            notice.contains("not valid JSON") && notice.contains("moved to"),
            "{notice}"
        );
        let quarantined = fs::read_dir(store.app_dir())
            .map(|entries| {
                entries.filter_map(Result::ok).any(|entry| {
                    entry
                        .file_name()
                        .to_string_lossy()
                        .starts_with("prefs.json.corrupt-")
                })
            })
            .unwrap_or(false);
        assert!(quarantined);
    }

    #[test]
    fn quarantines_a_preferences_file_of_the_wrong_version() {
        let (_home, store) = store();
        fs::create_dir_all(store.app_dir()).expect("app dir");
        fs::write(
            store.preferences_path(),
            r#"{"version": 99, "inspection": false}"#,
        )
        .expect("write");

        let loaded = store.load_preferences();

        assert_eq!(loaded.preferences, Preferences::default());
        assert!(
            loaded
                .notice
                .expect("notice")
                .contains("unrecognised format")
        );
    }

    #[test]
    fn normalises_duplicate_index_names_and_invalid_scramble_types() {
        let (_home, store) = store();
        write_session_file(
            &store,
            "_index.json",
            &json!({
                "version": 1,
                "active": "default",
                "sessions": [
                    { "id": "default", "name": "Solo" },
                    { "id": "club", "name": "solo" },
                    { "id": "weird", "name": "Weird", "scrambleType": "not-a-type" },
                ],
            })
            .to_string(),
        );

        let index = store.load_index();

        assert_eq!(
            index.sessions,
            vec![
                SessionEntry::new("default", "Solo"),
                SessionEntry::new("club", "solo (2)"),
                SessionEntry::new("weird", "Weird"),
            ]
        );
        assert!(index.rebuilt);
        assert!(
            index
                .notice
                .expect("notice")
                .contains("normalised session entries")
        );
    }

    #[test]
    fn backs_up_a_partly_unreadable_session_before_later_saves() {
        let (_home, mut store) = store();
        let original = json!({
            "version": 1,
            "solves": [
                solve(1),
                { "id": 2, "timeMs": 2000, "scramble": "x", "scrambleType": "333", "createdAtMs": 1, "penalty": "plus5" },
            ],
        })
        .to_string();
        write_session_file(&store, "practice.json", &original);

        let loaded = store.load_session("practice");
        assert_eq!(loaded.solves, vec![solve(1)]);
        let notice = loaded.notice.expect("notice");
        assert!(notice.contains("skipped 1 unreadable solve"), "{notice}");
        assert!(notice.contains("original copied to"), "{notice}");
        let backup = files_in_sessions_dir(&store)
            .into_iter()
            .find(|name| name.starts_with("practice.json.corrupt-"))
            .expect("backup file");
        assert_eq!(
            fs::read_to_string(store.sessions_dir().join(&backup)).expect("backup"),
            original
        );

        store.schedule_save("practice", &[solve(1), solve(3)]);
        store.flush();
        let ids: Vec<u64> = store
            .load_session("practice")
            .solves
            .iter()
            .map(|solve| solve.id)
            .collect();
        assert_eq!(ids, vec![1, 3]);
        assert_eq!(
            fs::read_to_string(store.sessions_dir().join(&backup)).expect("backup"),
            original
        );
    }

    #[test]
    fn refuses_to_overwrite_a_protected_file() {
        let (_home, mut store) = store();
        let file = store.session_file_path("default").expect("path");
        store.protect(&file);
        store.schedule_save("default", &[solve(1)]);
        assert!(!store.flush());

        assert!(store.has_pending());
        assert!(!file.exists());
    }

    #[test]
    fn reports_failed_index_and_preferences_writes() {
        let (_home, store) = store();
        let index = store.index_path();
        store.protect(&index);
        assert!(!store.save_index(&[SessionEntry::new("default", "Default")], Some("default")));
        assert!(!index.exists());

        let preferences = store.preferences_path();
        store.protect(&preferences);
        assert!(!store.save_preferences(&Preferences::default()));
        assert!(!preferences.exists());
    }

    #[test]
    fn does_not_rebuild_when_the_sessions_directory_cannot_be_listed() {
        let (_home, store) = store();
        fs::create_dir_all(store.app_dir()).expect("app dir");
        fs::write(store.sessions_dir(), "not a directory").expect("block");

        let index = store.load_index();

        assert!(index.sessions.is_empty());
        assert!(!index.rebuilt);
        assert!(index.notice.is_some());
        assert!(store.sessions_dir().is_file());
    }

    #[test]
    fn validates_preference_fields_individually_keeping_the_good_ones() {
        let (_home, store) = store();
        fs::create_dir_all(store.app_dir()).expect("app dir");
        fs::write(
            store.preferences_path(),
            r#"{"version": 1, "holdThresholdMs": 99999, "colorScheme": "neon", "inspection": false}"#,
        )
        .expect("write");

        let loaded = store.load_preferences();

        assert_eq!(loaded.notice, None);
        assert_eq!(loaded.preferences.hold_threshold_ms, MAX_HOLD_THRESHOLD_MS);
        assert_eq!(loaded.preferences.color_scheme, ColorScheme::System);
        assert!(!loaded.preferences.inspection);
    }
}
