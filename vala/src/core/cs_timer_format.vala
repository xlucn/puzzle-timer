//! The csTimer data-file codec — the Vala port of
//! `src/core/cs_timer_format.rs`.
//!
//! Pure code: reading and writing the file has no GTK and no I/O. The UI owns
//! the file chooser and the toasts; this module owns the shape, and round-trip
//! tests are its contract.
//!
//! The format, read out of csTimer's `src/js/export.js`,
//! `src/js/lib/storage.js` and `src/js/lib/tdconverter.js`:
//!
//! ```json
//! {
//!   "session1": [ [[penalty, timeMs, …phaseSplits], scramble, comment,
//!                  dateEpochSecs], … ],
//!   "properties": {
//!     "sessionN": 4,
//!     "sessionData": "{\"1\":{\"name\":\"…\",\"opt\":{\"scrType\":\"333\",
//!                      \"phases\":[]},\"rank\":1}}"
//!   }
//! }
//! ```
//!
//! Penalty is index 0 of the inner array: 0 = OK, 2000 = +2, −1 = DNF. The time
//! is raw milliseconds, so it maps straight onto `Solve.time_ms`. Phase splits
//! have no field here and are counted, not silently forgotten.
//!
//! Export carries `properties`: csTimer's `loadData()` clears its settings when
//! it sees one, and `storage.importAll()` overwrites its slots rather than
//! merging, so importing *into* csTimer is a restore. `sessionData` is the
//! load-bearing half; a real csTimer export omits the `sessionN` count and
//! derives it from the keys, so writing both is harmless.

namespace PuzzleTimer.Core {

    /// One solve as the codec reads it; the caller assigns the session type.
    public class ImportedSolve : GLib.Object {
        public double time_ms;
        public string scramble;
        public string? comment;
        public double created_at_ms;
        public Penalty? penalty;
        /// Input order, so the stable sort below keeps file order on ties.
        public uint sort_index;

        public ImportedSolve () {
            scramble = "";
        }
    }

    /// One file session, after validation and ordering.
    public class ImportedSession : GLib.Object {
        public string name;
        public string scramble_type;
        /// csTimer's display order; ties keep their file order.
        public double rank;
        public ImportedSolve[] solves;
        public uint sort_index;

        public ImportedSession () {
            name = "";
            scramble_type = SCRAMBLE_DEFAULT_TYPE;
            solves = {};
        }
    }

    public class CsTimerImport : GLib.Object {
        public ImportedSession[] sessions;
        /// Human-readable notes for stderr — never rendered as a raw key.
        public string[] warnings;

        public CsTimerImport (ImportedSession[] sessions, string[] warnings) {
            this.sessions = sessions;
            this.warnings = warnings;
        }
    }

    /// What export needs from a session; the UI supplies these from the
    /// library.
    public class ExportSession : GLib.Object {
        public string name;
        public string? scramble_type;
        public Solve[] solves;

        public ExportSession (string name, string? scramble_type, Solve[] solves) {
            this.name = name;
            this.scramble_type = scramble_type;
            this.solves = solves;
        }
    }

    /// A file-level problem: not JSON, no sessions, or not a csTimer object.
    public enum CsTimerFormatError {
        NOT_JSON,
        NOT_OBJECT,
        NO_SESSIONS,
        NO_USABLE_SESSIONS;

        public string message () {
            switch (this) {
            case NOT_JSON:
                return "The file is not valid JSON";
            case NOT_OBJECT:
                return "The file is not a csTimer data object";
            case NO_SESSIONS:
                return "The file contains no sessions";
            default:
                return "The file contains no usable sessions";
            }
        }
    }

    private const uint PHASE_SPLITS_INDEX = 2;
    private const double PENALTY_CODE_OK = 0.0;
    private const double PENALTY_CODE_PLUS2 = 2000.0;
    private const double PENALTY_CODE_DNF = -1.0;

    private class Warnings : GLib.Object {
        public string[] items = {};

        public void add (string text) {
            items += text;
        }
    }

    /// A JSON number as a double, whichever numeric type the parser chose.
    private double? node_as_f64 (Json.Node? node) {
        if (node == null) {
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

    private bool node_is_string (Json.Node? node) {
        return node != null && node.get_node_type () == Json.NodeType.VALUE
            && node.get_string () != null;
    }

    /// `String(number)` for the finite values a name can hold.
    private string format_js_number (double value) {
        if (value == Math.floor (value)
            && Math.fabs (value) < 9007199254740992.0) {
            return "%.0f".printf (value);
        }
        return "%g".printf (value);
    }

    /// The first `max` characters (not bytes) of `text`.
    private string take_chars (string text, uint max) {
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

    private string describe_node (Json.Node node) {
        var number = node_as_f64 (node);
        if (number != null) {
            return format_js_number (number);
        }
        var text = node_is_string (node) ? node.get_string () : null;
        if (text != null) {
            return "\"%s\"".printf (text);
        }
        switch (node.get_node_type ()) {
        case Json.NodeType.OBJECT:
            return "an object";
        case Json.NodeType.ARRAY:
            return "an array";
        case Json.NodeType.NULL:
            return "null";
        default:
            return "a value";
        }
    }

    /// `0` / `2000` / `−1`, or null for an unknown marker (and a warning).
    private Penalty? read_penalty (Json.Node? node, Warnings warnings,
                                   uint64 index) {
        if (node == null) {
            return null;
        }
        var value = node_as_f64 (node);
        if (value != null) {
            if (value == PENALTY_CODE_PLUS2) {
                return Penalty.PLUS2;
            }
            if (value == PENALTY_CODE_DNF) {
                return Penalty.DNF;
            }
            if (value == PENALTY_CODE_OK) {
                return null;
            }
        }
        warnings.add ("session%s: unknown penalty %s treated as OK".printf (
            index.to_string (), describe_node (node)
        ));
        return null;
    }

    private double write_penalty (Penalty? penalty) {
        if (penalty == null) {
            return PENALTY_CODE_OK;
        }
        return penalty == Penalty.PLUS2 ? PENALTY_CODE_PLUS2 : PENALTY_CODE_DNF;
    }

    private string? read_comment (Json.Node? node) {
        if (!node_is_string (node)) {
            return null;
        }
        var text = take_chars (node.get_string ().strip (), MAX_COMMENT_LENGTH);
        return text == "" ? null : text;
    }

    private Json.Object? read_session_data (Json.Object? properties,
                                            Warnings warnings) {
        var raw = properties == null ? null : properties.get_member ("sessionData");
        if (raw == null) {
            return null;
        }
        if (raw.get_node_type () == Json.NodeType.OBJECT) {
            return raw.get_object ();
        }
        if (!node_is_string (raw)) {
            warnings.add ("properties.sessionData is not a JSON string");
            return null;
        }
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (raw.get_string ());
        } catch (GLib.Error error) {
            warnings.add ("properties.sessionData is not valid JSON");
            return null;
        }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
            warnings.add ("properties.sessionData is not an object");
            return null;
        }
        return root.get_object ();
    }

    /// A name that is usable in this app, or a neutral fallback.
    private string read_name (Json.Object? meta, uint64 index) {
        var raw = meta == null ? null : meta.get_member ("name");
        string? text = null;
        if (raw != null) {
            if (node_is_string (raw)) {
                // csTimer stores whatever the user typed, including a bare
                // number (the 2017 sessions in a real export are named 9 and
                // 12).
                text = raw.get_string ();
            } else {
                var number = node_as_f64 (raw);
                if (number != null) {
                    text = format_js_number (number);
                }
            }
        }
        if (text == null) {
            return "Session %s".printf (index.to_string ());
        }
        var name = take_chars (text.strip (), MAX_NAME_LENGTH);
        return name == "" ? "Session %s".printf (index.to_string ()) : name;
    }

    private string read_scramble_type (Json.Object? meta, Warnings warnings,
                                       uint64 index) {
        var opt = meta == null ? null : meta.get_member ("opt");
        var raw = (opt != null && opt.get_node_type () == Json.NodeType.OBJECT)
            ? opt.get_object ().get_member ("scrType")
            : null;
        if (raw == null) {
            return SCRAMBLE_DEFAULT_TYPE;
        }
        if (node_is_string (raw) && is_scramble_type (raw.get_string ())) {
            return raw.get_string ();
        }
        warnings.add (
            "session%s: unknown scramble type %s; using the default".printf (
                index.to_string (), describe_node (raw)
            )
        );
        return SCRAMBLE_DEFAULT_TYPE;
    }

    private class ReadSolves : GLib.Object {
        public ImportedSolve[] solves = {};
        /// Kept for parity with the v0.3.0 return shape; the warning already
        /// reports the count.
        public uint phase_splits = 0;
    }

    private ReadSolves read_solves (Json.Node? rows_node, uint64 index,
                                    Warnings warnings) {
        var result = new ReadSolves ();
        if (rows_node == null || rows_node.get_node_type () != Json.NodeType.ARRAY) {
            warnings.add ("session%s is not an array".printf (index.to_string ()));
            return result;
        }
        var rows = rows_node.get_array ();
        var solves = new GLib.GenericArray<ImportedSolve> ();
        uint skipped = 0;
        uint phase_splits = 0;

        for (uint row_index = 0; row_index < rows.get_length (); row_index++) {
            var row_node = rows.get_element (row_index);
            if (row_node.get_node_type () != Json.NodeType.ARRAY) {
                skipped++;
                continue;
            }
            var row = row_node.get_array ();
            if (row.get_length () < 3) {
                skipped++;
                continue;
            }
            var values_node = row.get_element (0);
            if (values_node.get_node_type () != Json.NodeType.ARRAY) {
                skipped++;
                continue;
            }
            var values = values_node.get_array ();
            if (values.get_length () < 2) {
                skipped++;
                continue;
            }
            var time_ms = node_as_f64 (values.get_element (1));
            if (time_ms == null || !time_ms.is_finite () || time_ms < 0.0) {
                skipped++;
                continue;
            }
            // Older csTimer exports omit the date element entirely; a present
            // but non-numeric one is still a malformed row. Missing means
            // "unknown" and maps to the epoch, which the UI renders as a blank
            // timestamp.
            double date = 0.0;
            if (row.get_length () > 3) {
                var date_node = row.get_element (3);
                if (date_node.get_node_type () != Json.NodeType.NULL) {
                    var parsed = node_as_f64 (date_node);
                    if (parsed == null || !parsed.is_finite ()) {
                        skipped++;
                        continue;
                    }
                    date = parsed;
                }
            }
            if (values.get_length () > PHASE_SPLITS_INDEX) {
                phase_splits += values.get_length () - PHASE_SPLITS_INDEX;
            }

            var solve = new ImportedSolve ();
            solve.time_ms = time_ms;
            var scramble_node = row.get_element (1);
            solve.scramble = node_is_string (scramble_node)
                ? scramble_node.get_string ()
                : "";
            solve.comment = read_comment (row.get_element (2));
            solve.created_at_ms = Math.round (date * 1000.0);
            solve.penalty = read_penalty (values.get_element (0), warnings, index);
            solve.sort_index = row_index;
            solves.add (solve);
        }

        if (skipped > 0) {
            warnings.add ("session%s: skipped %u malformed solve(s)".printf (
                index.to_string (), skipped
            ));
        }
        if (phase_splits > 0) {
            warnings.add ("session%s: dropped %u phase split(s)".printf (
                index.to_string (), phase_splits
            ));
        }

        // The solve list is oldest → newest by contract; `sort_index` keeps the
        // file order on equal dates.
        solves.sort ((a, b) => {
            if (a.created_at_ms < b.created_at_ms) {
                return -1;
            }
            if (a.created_at_ms > b.created_at_ms) {
                return 1;
            }
            if (a.sort_index < b.sort_index) {
                return -1;
            }
            return a.sort_index > b.sort_index ? 1 : 0;
        });
        ImportedSolve[] ordered = {};
        for (uint i = 0; i < solves.length; i++) {
            ordered += solves[i];
        }
        result.solves = ordered;
        result.phase_splits = phase_splits;
        return result;
    }

    /// Parse a csTimer data file. Per-session problems become warnings and the
    /// rest of the file still imports; only "this is not a csTimer object" is
    /// an error.
    public CsTimerImport? parse_cs_timer_data (string text,
                                               out CsTimerFormatError? error) {
        error = null;
        var body = text;
        // A file saved by a Windows editor can carry a UTF-8 BOM, which JSON
        // parsers reject as an unexpected first character.
        if (body.has_prefix ("\uFEFF")) {
            // The BOM is three UTF-8 bytes; substring() counts bytes.
            body = body.substring (3);
        }
        var parser = new Json.Parser ();
        try {
            parser.load_from_data (body);
        } catch (GLib.Error parse_error) {
            error = CsTimerFormatError.NOT_JSON;
            return null;
        }
        var root = parser.get_root ();
        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
            error = CsTimerFormatError.NOT_OBJECT;
            return null;
        }
        var data = root.get_object ();

        var warnings = new Warnings ();
        Json.Object? properties = null;
        var properties_node = data.get_member ("properties");
        if (properties_node != null
            && properties_node.get_node_type () == Json.NodeType.OBJECT) {
            properties = properties_node.get_object ();
        } else {
            warnings.add ("properties is missing; reading the session keys only");
        }

        double? declared_count = null;
        var declared = properties == null ? null : properties.get_member ("sessionN");
        if (declared != null) {
            var count = node_as_f64 (declared);
            if (count != null && count.is_finite () && count > 0.0
                && count == Math.floor (count)) {
                declared_count = count;
            }
        }

        // Only the keys that are actually present matter — a missing one would
        // be csTimer's "empty session". Iterating 1…sessionN instead would hang
        // on a hand-edited `sessionN` of a billion.
        int64[] indices = {};
        var members = data.get_members ();
        if (members != null) {
            foreach (unowned string key in members) {
                if (!key.has_prefix ("session")) {
                    continue;
                }
                var rest = key.substring (7);
                if (rest == "") {
                    continue;
                }
                bool digits = true;
                for (int i = 0; i < rest.length; i++) {
                    var byte = rest[i];
                    if (byte < '0' || byte > '9') {
                        digits = false;
                        break;
                    }
                }
                if (!digits) {
                    continue;
                }
                int64 value;
                if (int64.try_parse (rest, out value)) {
                    indices += value;
                }
            }
        }
        // Insertion sort + dedup: the list is short and hand-editable files can
        // repeat nothing, but parity with the Rust guard is cheap.
        for (uint i = 1; i < indices.length; i++) {
            var value = indices[i];
            int j = (int) i - 1;
            while (j >= 0 && indices[j] > value) {
                indices[j + 1] = indices[j];
                j--;
            }
            indices[j + 1] = value;
        }
        int64[] unique = {};
        foreach (var value in indices) {
            if (unique.length == 0 || unique[unique.length - 1] != value) {
                unique += value;
            }
        }
        indices = unique;

        if (indices.length == 0) {
            error = CsTimerFormatError.NO_SESSIONS;
            return null;
        }
        // csTimer's own exports carry no sessionN (its properties hold the two
        // legacy name/type strings and the sessionData JSON), so its absence is
        // normal and only a declared count above the present keys is
        // suspicious.
        if (declared_count != null && declared_count > (double) indices.length) {
            warnings.add (
                "properties.sessionN is %s but only %u session list(s) are present".printf (
                    format_js_number (declared_count), indices.length
                )
            );
        }

        var session_data = read_session_data (properties, warnings);
        var imported = new GLib.GenericArray<ImportedSession> ();
        uint offset = 0;

        foreach (var index in indices) {
            var rows = data.get_member ("session%s".printf (index.to_string ()));
            Json.Object? meta = null;
            if (session_data != null) {
                var meta_node = session_data.get_member (index.to_string ());
                if (meta_node != null
                    && meta_node.get_node_type () == Json.NodeType.OBJECT) {
                    meta = meta_node.get_object ();
                }
            }
            var rank = (double) index;
            if (meta != null) {
                var raw_rank = node_as_f64 (meta.get_member ("rank"));
                if (raw_rank != null && raw_rank.is_finite ()) {
                    rank = raw_rank;
                }
            }
            var read = read_solves (rows, (uint64) index, warnings);
            var session = new ImportedSession ();
            session.name = read_name (meta, (uint64) index);
            session.scramble_type = read_scramble_type (meta, warnings,
                                                        (uint64) index);
            session.rank = rank;
            session.solves = read.solves;
            session.sort_index = offset;
            imported.add (session);
            offset++;
        }

        if (imported.length == 0) {
            error = CsTimerFormatError.NO_USABLE_SESSIONS;
            return null;
        }
        imported.sort ((a, b) => {
            if (a.rank < b.rank) {
                return -1;
            }
            if (a.rank > b.rank) {
                return 1;
            }
            return a.sort_index < b.sort_index ? -1 : 1;
        });
        ImportedSession[] sessions = {};
        for (uint i = 0; i < imported.length; i++) {
            sessions += imported[i];
        }
        return new CsTimerImport (sessions, warnings.items);
    }

    private string export_scramble_type (ExportSession session) {
        if (session.scramble_type != null
            && is_scramble_type (session.scramble_type)) {
            return session.scramble_type;
        }
        // A pre-type session index can have solves whose own type is known; the
        // newest one is the best answer csTimer's single per-session type
        // allows.
        for (int i = (int) session.solves.length - 1; i >= 0; i--) {
            if (is_scramble_type (session.solves[i].scramble_type)) {
                return session.solves[i].scramble_type;
            }
        }
        return SCRAMBLE_DEFAULT_TYPE;
    }

    private string export_name (ExportSession session, uint index) {
        var name = take_chars (session.name.strip (), MAX_NAME_LENGTH);
        return name == "" ? "Session %u".printf (index) : name;
    }

    /// A JSON number the way JavaScript's `JSON.stringify` writes it: whole
    /// numbers as integers (so dates and milliseconds keep their shape), the
    /// rest as doubles.
    private void add_number (Json.Builder builder, double value) {
        if (value.is_finite () && value == Math.floor (value)
            && Math.fabs (value) < 9007199254740992.0) {
            builder.add_int_value ((int64) value);
        } else {
            builder.add_double_value (value);
        }
    }

    private void add_solve (Json.Builder builder, Solve solve) {
        builder.begin_array ();
        builder.begin_array ();
        add_number (builder, write_penalty (solve.penalty));
        add_number (builder, solve.time_ms);
        builder.end_array ();
        builder.add_string_value (solve.scramble);
        builder.add_string_value (solve.comment ?? "");
        add_number (builder, Math.floor (solve.created_at_ms / 1000.0));
        builder.end_array ();
    }

    /// Serialise sessions for csTimer. `properties.sessionN` and `sessionData`
    /// are always present, in that order's JSON shape, because csTimer needs
    /// both to restore the full list.
    public string format_cs_timer_data (ExportSession[] sessions) {
        var builder = new Json.Builder ();
        builder.begin_object ();
        for (uint offset = 0; offset < sessions.length; offset++) {
            var index = offset + 1;
            builder.set_member_name ("session%u".printf (index));
            builder.begin_array ();
            foreach (var solve in sessions[offset].solves) {
                add_solve (builder, solve);
            }
            builder.end_array ();
        }

        var meta = new Json.Builder ();
        meta.begin_object ();
        for (uint offset = 0; offset < sessions.length; offset++) {
            var index = offset + 1;
            meta.set_member_name ("%u".printf (index));
            meta.begin_object ();
            meta.set_member_name ("name");
            meta.add_string_value (export_name (sessions[offset], index));
            meta.set_member_name ("opt");
            meta.begin_object ();
            meta.set_member_name ("scrType");
            meta.add_string_value (export_scramble_type (sessions[offset]));
            meta.set_member_name ("phases");
            meta.begin_array ();
            meta.end_array ();
            meta.end_object ();
            meta.set_member_name ("rank");
            meta.add_int_value ((int64) index);
            meta.end_object ();
        }
        meta.end_object ();
        var meta_generator = new Json.Generator ();
        meta_generator.set_root (meta.get_root ());
        var meta_text = meta_generator.to_data (null);

        builder.set_member_name ("properties");
        builder.begin_object ();
        builder.set_member_name ("sessionN");
        builder.add_int_value ((int64) sessions.length);
        builder.set_member_name ("sessionData");
        builder.add_string_value (meta_text);
        builder.end_object ();
        builder.end_object ();

        var generator = new Json.Generator ();
        generator.set_root (builder.get_root ());
        return generator.to_data (null);
    }
}
