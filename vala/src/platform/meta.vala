//! App metadata — the Vala port of `src/platform/meta.rs`.
//!
//! The released version has one home: `vala/meson.build`, generated into
//! `version.vala`. Nightly stamping stays Rust-side (invariant 8); a build of
//! the comparison tree reports the Meson version. The changelog is embedded at
//! configure time, because the About dialog parses its release notes from it
//! and a packaged binary should not depend on a data file for that.

namespace PuzzleTimer.Platform {

    /// The application id; the desktop file and the launcher icon name derive
    /// from it. The `.Vala` suffix keeps the comparison build from colliding
    /// with the Rust app, so both can run at once.
    public const string APP_ID = "io.github.xlucn.PuzzleTimer.Vala";

    /// The shared app icon, installed by the main package under the base id.
    /// This package's own icon carries `APP_ID` and comes with its launcher
    /// entry; the About dialog prefers that name when the theme resolves it
    /// and falls back to this one for a build-tree run, where neither package
    /// is installed. Both ship the same artwork.
    public const string APP_ICON = "io.github.xlucn.PuzzleTimer";

    /// The released version from `vala/meson.build`, never a literal.
    public const string RELEASE_VERSION = VERSION;

    /// The version this build calls itself; the comparison tree has no nightly
    /// label, so the About dialog shows the Meson version.
    public const string APP_VERSION = RELEASE_VERSION;

    /// The project page, from `Cargo.toml` in the Rust tree.
    public const string APP_REPOSITORY = "https://github.com/xlucn/puzzle-timer";

    /// Where bugs are filed.
    public const string APP_ISSUES =
        "https://github.com/xlucn/puzzle-timer/issues";

    /// Escape the three characters AppStream's GMarkup parser would choke on.
    private string escape_html (string text) {
        return text.replace ("&", "&amp;")
                   .replace ("<", "&lt;")
                   .replace (">", "&gt;");
    }

    /// Replace `delimiter`-wrapped spans with `open` … `close`, leaving an
    /// unmatched delimiter verbatim.
    private string replace_pairs (string text, string delimiter, string open,
                                  string close) {
        var result = new GLib.StringBuilder ();
        var rest = text;
        while (true) {
            var start = rest.index_of (delimiter);
            if (start < 0) {
                break;
            }
            var after = rest.substring (start + delimiter.length);
            var end = after.index_of (delimiter);
            if (end < 0) {
                break;
            }
            result.append (rest.substring (0, start));
            result.append (open);
            result.append (after.substring (0, end));
            result.append (close);
            rest = after.substring (end + delimiter.length);
        }
        result.append (rest);
        return result.str;
    }

    /// Resolve the inline markdown the changelog uses into AppStream markup.
    ///
    /// `Adw.AboutDialog` parses release notes as an AppStream description, not
    /// HTML: only `<p>`, `<ul>`/`<ol>` with `<li>`, `<em>` and `<code>` are
    /// accepted, and an unknown element aborts the whole dialog with a GMarkup
    /// error. So emphasis degrades to `<em>` (there is no bold) and headings
    /// become paragraphs.
    private string inline_markup (string text) {
        var escaped = escape_html (text);
        var emphasised = replace_pairs (escaped, "**", "<em>", "</em>");
        return replace_pairs (emphasised, "`", "<code>", "</code>");
    }

    /// The changelog section for the released version, as the `releaseNotes`
    /// markup expects. Null when the file is absent or silent about this
    /// version — a build that ships without a changelog is legitimate, not an
    /// error.
    public string? release_notes_html () {
        var marker = "## [%s]".printf (RELEASE_VERSION);
        var start = CHANGELOG.index_of (marker);
        if (start < 0) {
            return null;
        }
        var newline = CHANGELOG.index_of ("\n", start);
        if (newline < 0) {
            return null;
        }
        var body_start = newline + 1;
        var next = CHANGELOG.index_of ("\n## ", body_start);
        var body_end = next < 0 ? CHANGELOG.length : next;
        return render_section (
            CHANGELOG.substring (body_start, body_end - body_start)
        );
    }

    private void flush_items (GLib.GenericArray<string> items,
                              GLib.GenericArray<string> parts) {
        if (items.length == 0) {
            return;
        }
        var html = new GLib.StringBuilder ("<ul>");
        foreach (var item in items) {
            html.append ("<li>");
            html.append (inline_markup (item));
            html.append ("</li>");
        }
        html.append ("</ul>");
        parts.add (html.str);
        items.remove_range (0, items.length);
    }

    private void flush_paragraph (ref string? paragraph,
                                  GLib.GenericArray<string> parts) {
        var text = paragraph;
        if (text == null) {
            return;
        }
        parts.add ("<p>%s</p>".printf (inline_markup (text)));
        paragraph = null;
    }

    private void flush (GLib.GenericArray<string> items, ref string? paragraph,
                        GLib.GenericArray<string> parts) {
        flush_items (items, parts);
        flush_paragraph (ref paragraph, parts);
    }

    /// Render one section body — the text between a version heading and the
    /// next one — as AppStream markup. Split out so the renderer can be tested
    /// on a fixture: a release whose notes are prose only must still work.
    public string? render_section (string section) {
        var parts = new GLib.GenericArray<string> ();
        var items = new GLib.GenericArray<string> ();
        string? paragraph = null;

        // The changelog is hard-wrapped, so a line that follows a non-blank one
        // continues it rather than starting a new paragraph.
        foreach (var raw_line in section.split ("\n")) {
            var text = raw_line.strip ();
            if (text.has_prefix ("### ")) {
                // Keep a Changelog's categories (Added / Changed / …) are
                // document scaffolding: the bullets carry the meaning, and Adw
                // has no headings.
                flush (items, ref paragraph, parts);
            } else if (text.has_prefix ("- ")) {
                flush_paragraph (ref paragraph, parts);
                items.add (text.substring (2));
            } else if (text == "" || text.has_prefix ("[")) {
                flush (items, ref paragraph, parts);
            } else if (items.length > 0) {
                items[items.length - 1] =
                    items[items.length - 1] + " " + text;
            } else {
                var existing = paragraph;
                if (existing == null) {
                    paragraph = text;
                } else {
                    paragraph = existing + " " + text;
                }
            }
        }
        flush (items, ref paragraph, parts);
        if (parts.length == 0) {
            return null;
        }
        string[] rendered = new string[0];
        foreach (var part in parts) {
            rendered += part;
        }
        return string.joinv ("\n", rendered);
    }
}
