// The About dialog.
//
// Every fact here comes from one place: the version from `vala/meson.build`,
// the repository and issue URLs from `platform::meta`, and the release notes
// rendered from the embedded changelog. The licence is stated in four places
// (`LICENSE`, the package metadata, the README and this dialog); the enum is
// GPL-3.0-or-later, which is what `Gtk.License.GPL_3_0` means.

using PuzzleTimer.Platform;
using PuzzleTimer.Core;

namespace PuzzleTimer {

    public void open_about (Gtk.Widget parent) {
        // This package's launcher entry and icon carry the `.Vala` id; the
        // shared icon belongs to the main package. A build-tree run has
        // neither installed, so prefer the package's own name when the theme
        // resolves it and fall back to the shared one (same artwork).
        var icon = APP_ICON;
        var display = Gdk.Display.get_default ();
        if (display != null
                && Gtk.IconTheme.get_for_display (display).has_icon (APP_ID)) {
            icon = APP_ID;
        }
        var dialog = new Adw.AboutDialog () {
            application_name = t0 (MessageKey.AppName),
            application_icon = icon,
            developer_name = "Lu Xu",
            version = APP_VERSION,
            website = APP_REPOSITORY,
            issue_url = APP_ISSUES,
            comments = t0 (MessageKey.AppAboutComments),
            copyright = "© 2026 Lu Xu",
            license_type = Gtk.License.GPL_3_0,
        };
        var notes = release_notes_html ();
        if (notes != null) {
            dialog.release_notes = notes;
            // The notes describe the released version, not the nightly label a
            // development build carries.
            dialog.release_notes_version = RELEASE_VERSION;
        }
        dialog.add_acknowledgement_section (
            t0 (MessageKey.AppAboutBuiltWith),
            { "csTimer and cstimer_module by Shuang Chen",
              "GTK and libadwaita",
              "JavaScriptCore" }
        );
        dialog.present (parent);
    }
}
