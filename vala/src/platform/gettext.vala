//! gettext: the catalog directory, the language, and the lookup — the Vala
//! port of `src/platform/i18n.rs`.
//!
//! The msgids are the English text in `src/locales/en.vala`, so nothing is
//! extracted from the source tree: `po/*.po` translate those strings, `msgfmt`
//! compiles them, and this module hands `core/i18n` the lookup that falls back
//! to the msgid when a catalog does not carry it.
//!
//! `LANGUAGE` is GNU gettext's own override and outranks `LC_MESSAGES` for
//! messages only, which is what makes the in-app preference possible without
//! editing the user's environment. `system` leaves it alone and the session
//! decides; an explicit choice pins one of the catalogs we ship.
//!
//! `GLib.Intl` wraps the same libc/libintl calls the Rust tree makes through
//! FFI, so this module needs no `CCode` binding of its own.

namespace PuzzleTimer.Platform {

    using PuzzleTimer.Core;

    /// The text domain: the name of the `.mo` file.
    private const string DOMAIN = "puzzle-timer";

    /// Where the compiled catalogs are.
    ///
    /// A build-tree run finds them in `vala/builddir/po`; an installed binary
    /// finds `$prefix/share/puzzle-timer/locale`. `PUZZLE_TIMER_LOCALEDIR`
    /// overrides both, which is what `meson test` and a packaging probe use.
    private string locale_dir () {
        var from_env = GLib.Environment.get_variable ("PUZZLE_TIMER_LOCALEDIR");
        if (from_env != null && from_env != "") {
            return from_env;
        }
        if (GLib.FileUtils.test (BUILD_LOCALE_DIR, GLib.FileTest.IS_DIR)) {
            return BUILD_LOCALE_DIR;
        }
        return INSTALL_LOCALE_DIR;
    }

    /// Whether `LC_MESSAGES` is a C locale, which is the one case where gettext
    /// refuses `LANGUAGE`. Windows has no `LC_MESSAGES`, and libintl there
    /// honours `LANGUAGE` unconditionally.
    private bool is_c_locale () {
        var name = GLib.Intl.setlocale (GLib.LocaleCategory.MESSAGES, null);
        if (name == null) {
            return true;
        }
        return name == "C" || name == "POSIX" || name.has_prefix ("C.");
    }

    private string translate (string msgid) {
        return GLib.dgettext (DOMAIN, msgid);
    }

    private string translate_plural (string one, string other, uint64 count) {
        return GLib.dngettext (DOMAIN, one, other, (ulong) count);
    }

    /// Pick the language and install the catalog lookup.
    public void init_i18n (Language language) {
        // Adopt the environment's locale: it is what GLib's date formatter
        // reads, and it is what gettext consults around `LANGUAGE`.
        GLib.Intl.setlocale (GLib.LocaleCategory.ALL, "");
        GLib.Intl.bindtextdomain (DOMAIN, locale_dir ());
        // The catalogs are UTF-8. Without pinning the output codeset, gettext
        // would convert to the user's charset, which a Vala `string` cannot
        // hold.
        GLib.Intl.bind_textdomain_codeset (DOMAIN, "UTF-8");

        var locale = language_gettext_locale (language);
        if (locale != null) {
            GLib.Environment.set_variable ("LANGUAGE", locale, true);

            // glibc ignores LANGUAGE while LC_MESSAGES is the C locale, which
            // is what a session with LANG=C hands us. The preference is an
            // explicit instruction, so ask for the locale itself; when the
            // system has not generated it, the untranslated msgids are the
            // honest answer.
            if (locale != "en" && is_c_locale ()) {
                foreach (var name in new string[] { locale + ".UTF-8", locale }) {
                    if (GLib.Intl.setlocale (GLib.LocaleCategory.MESSAGES,
                                             name) != null) {
                        break;
                    }
                }
            }
        }

        install_translator (new Translator (translate, translate_plural));
    }
}
