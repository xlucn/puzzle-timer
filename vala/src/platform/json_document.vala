//! The file writer: `Json.Node` in, serde_json's pretty layout out.
//!
//! The Rust tree writes every file with `serde_json::to_string_pretty`, and
//! data compatibility includes the bytes a user may diff: two-space indent,
//! `"key": value`, one array element per line, and a trailing newline. Json-GLib
//! can parse and build the same tree, but its generator prints `"key" : value`
//! and 17 significant digits, so it cannot be used for the final text.
//!
//! This is deliberately small: it is a formatter, not a parser, and the only
//! caller is the store. Numbers are written the way `serde_json` writes them —
//! whole values as integers (the caller decides that), the rest with the
//! shortest decimal that parses back to the same `double`.

namespace PuzzleTimer.Platform {

    /// One JSON document, pretty-printed and newline-terminated.
    public string pretty_document (Json.Node root) {
        var text = new GLib.StringBuilder ();
        write_value (text, root, 0);
        text.append_c ('\n');
        return text.str;
    }

    /// One JSON string literal, exactly as `serde_json` writes it. The
    /// scramble sweep's parity dump is the caller: the reference hash is an
    /// md5 of `id<TAB>json-string` lines, so the quoting has to agree byte for
    /// byte, not merely parse back to the same text.
    public string json_quote (string text) {
        var buffer = new GLib.StringBuilder ();
        write_string (buffer, text);
        return buffer.str;
    }

    private void write_indent (GLib.StringBuilder buffer, uint depth) {
        for (uint i = 0; i < depth; i++) {
            buffer.append ("  ");
        }
    }

    private void write_string (GLib.StringBuilder buffer, string text) {
        buffer.append_c ('"');
        var offset = 0;
        unichar ch;
        while (text.get_next_char (ref offset, out ch)) {
            switch (ch) {
            case '"':
                buffer.append ("\\\"");
                break;
            case '\\':
                buffer.append ("\\\\");
                break;
            case '\b':
                buffer.append ("\\b");
                break;
            case '\f':
                buffer.append ("\\f");
                break;
            case '\n':
                buffer.append ("\\n");
                break;
            case '\r':
                buffer.append ("\\r");
                break;
            case '\t':
                buffer.append ("\\t");
                break;
            default:
                if (ch < 0x20) {
                    buffer.append_printf ("\\u%04x", ch);
                } else {
                    buffer.append_unichar (ch);
                }
                break;
            }
        }
        buffer.append_c ('"');
    }

    /// Strip the exponent's zero padding: `%g` prints `1e-07`, serde_json
    /// prints `1e-7`.
    private string trim_exponent (string text) {
        var at = text.index_of ("e");
        if (at < 0) {
            return text;
        }
        var head = text.substring (0, at + 1);
        var rest = text.substring (at + 1);
        var sign = "";
        if (rest.has_prefix ("+") || rest.has_prefix ("-")) {
            sign = rest.substring (0, 1);
            rest = rest.substring (1);
        }
        while (rest.length > 1 && rest.has_prefix ("0")) {
            rest = rest.substring (1);
        }
        return head + sign + rest;
    }

    /// The shortest decimal that parses back to `value`, matching Rust's ryu
    /// output for the values the store writes (times, sizes).
    public string format_double (double value) {
        if (!value.is_finite ()) {
            return "null";
        }
        var buffer = new char[double.DTOSTR_BUF_SIZE];
        for (int precision = 1; precision <= 17; precision++) {
            var text = value.format (
                buffer, "%." + precision.to_string () + "g"
            );
            if (double.parse (text) == value) {
                return trim_exponent (text);
            }
        }
        return trim_exponent (value.format (buffer, "%.17g"));
    }

    private void write_value (GLib.StringBuilder text, Json.Node node,
                              uint depth) {
        switch (node.get_node_type ()) {
        case Json.NodeType.OBJECT:
            var object = node.get_object ();
            var members = object.get_members ();
            if (members == null) {
                text.append ("{}");
                return;
            }
            text.append ("{\n");
            var first = true;
            foreach (var name in members) {
                if (!first) {
                    text.append (",\n");
                }
                first = false;
                write_indent (text, depth + 1);
                write_string (text, name);
                text.append (": ");
                write_value (text, object.get_member (name), depth + 1);
            }
            text.append_c ('\n');
            write_indent (text, depth);
            text.append_c ('}');
            return;
        case Json.NodeType.ARRAY:
            var array = node.get_array ();
            var length = array.get_length ();
            if (length == 0) {
                text.append ("[]");
                return;
            }
            text.append ("[\n");
            for (uint i = 0; i < length; i++) {
                if (i > 0) {
                    text.append (",\n");
                }
                write_indent (text, depth + 1);
                write_value (text, array.get_element (i), depth + 1);
            }
            text.append_c ('\n');
            write_indent (text, depth);
            text.append_c (']');
            return;
        case Json.NodeType.NULL:
            text.append ("null");
            return;
        default:
            break;
        }

        var value_type = node.get_value_type ();
        if (value_type == typeof (int64)) {
            text.append (node.get_int ().to_string ());
        } else if (value_type == typeof (double)) {
            text.append (format_double (node.get_double ()));
        } else if (value_type == typeof (bool)) {
            text.append (node.get_value ().get_boolean () ? "true" : "false");
        } else if (value_type == typeof (string)) {
            write_string (text, node.get_string () ?? "");
        } else {
            text.append ("null");
        }
    }
}
