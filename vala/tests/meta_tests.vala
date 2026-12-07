namespace PuzzleTimer.Tests {

    using PuzzleTimer.Platform;

    private string plain_markup (string text) {
        var stripped = new GLib.StringBuilder ();
        var in_tag = false;
        for (int i = 0; i < text.length; i++) {
            var ch = text[i];
            if (ch == '<') {
                in_tag = true;
            } else if (ch == '>') {
                in_tag = false;
            } else if (!in_tag) {
                stripped.append_c (ch);
            }
        }
        return stripped.str.replace ("**", "").replace ("`", "")
            .strip ();
    }

    private const string HARD_WRAPPED =
        "A paragraph that introduces the release.\n" +
        "\n" +
        "### Added\n" +
        "\n" +
        "- A first bullet that is\n" +
        "  wrapped onto a second line.\n" +
        "- A second bullet.\n";

    public static void add_meta_tests () {
        GLib.Test.add_func ("/platform/meta/version_is_semver", () => {
            var parts = RELEASE_VERSION.split (".");
            GLib.assert_cmpuint (parts.length, GLib.CompareOperator.EQ, 3);
            foreach (var part in parts) {
                GLib.assert_true (part.length > 0);
                for (int i = 0; i < part.length; i++) {
                    GLib.assert_true (part[i] >= '0' && part[i] <= '9');
                }
            }
        });

        GLib.Test.add_func ("/platform/meta/changelog_is_embedded", () => {
            GLib.assert_true (CHANGELOG.contains ("# Changelog"));
        });

        GLib.Test.add_func ("/platform/meta/repository_is_a_browsable_https_url", () => {
            GLib.assert_true (APP_REPOSITORY.has_prefix ("https://"));
            GLib.assert_true (!APP_REPOSITORY.has_suffix (".git"));
            GLib.assert_cmpstr (APP_ISSUES, GLib.CompareOperator.EQ,
                                APP_REPOSITORY + "/issues");
        });

        GLib.Test.add_func ("/platform/meta/keeps_hard_wrapped_lines_inside_their_bullet", () => {
            var html = render_section (HARD_WRAPPED);
            GLib.assert_true (html != null);
            var text = plain_markup ((!) html);
            GLib.assert_true (text.contains (
                "A first bullet that is wrapped onto a second line."
            ));
            GLib.assert_cmpuint (markup_tag_count ((!) html, "<li>"),
                                 GLib.CompareOperator.EQ, 2);
        });

        GLib.Test.add_func ("/platform/meta/renders_markup_not_raw_markdown", () => {
            var html = render_section (HARD_WRAPPED);
            GLib.assert_true (html != null);
            GLib.assert_true (((!) html).contains ("<ul>"));
            GLib.assert_true (((!) html).contains ("<p>"));
            GLib.assert_true (!((!) html).contains ("###"));
            GLib.assert_true (!((!) html).contains ("**"));
        });

        GLib.Test.add_func ("/platform/meta/emits_only_markup_about_dialog_accepts", () => {
            var html = release_notes_html ();
            GLib.assert_true (html != null);
            var allowed = new string[] { "p", "ul", "ol", "li", "em", "code" };
            var tags = new GLib.GenericArray<string> ();
            var tag = new GLib.StringBuilder ();
            var in_tag = false;
            var html_text = (!) html;
            for (int i = 0; i < html_text.length; i++) {
                var ch = html_text[i];
                if (ch == '<') {
                    in_tag = true;
                    tag = new GLib.StringBuilder ();
                } else if (ch == '>' && in_tag) {
                    in_tag = false;
                    var name = tag.str.replace ("/", "").strip ();
                    var seen = false;
                    foreach (var known in tags) {
                        if (known == name) {
                            seen = true;
                        }
                    }
                    if (name != "" && !seen) {
                        tags.add (name);
                    }
                } else if (in_tag) {
                    tag.append_c (ch);
                }
            }
            GLib.assert_true (tags.length > 0);
            foreach (var name in tags) {
                var known = false;
                foreach (var candidate in allowed) {
                    if (candidate == name) {
                        known = true;
                    }
                }
                GLib.assert_true (known);
            }
        });

        GLib.Test.add_func ("/platform/meta/escapes_markup_characters", () => {
            var html = render_section ("a < b & c");
            GLib.assert_true (html != null);
            GLib.assert_true (((!) html).contains ("a &lt; b &amp; c"));
            var inline = render_section ("**bold** and `code`");
            GLib.assert_true (inline != null);
            GLib.assert_true (((!) inline).contains ("<em>bold</em>"));
            GLib.assert_true (((!) inline).contains ("<code>code</code>"));
            var unmatched = render_section ("unmatched ** stays");
            GLib.assert_true (unmatched != null);
            GLib.assert_true (((!) unmatched).contains ("unmatched ** stays"));
        });
    }

    private uint markup_tag_count (string text, string tag) {
        var count = 0;
        var rest = text;
        while (true) {
            var at = rest.index_of (tag);
            if (at < 0) {
                break;
            }
            count++;
            rest = rest.substring (at + tag.length);
        }
        return count;
    }
}
