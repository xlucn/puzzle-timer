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
        var dialog = new Adw.AboutDialog () {
            application_name = t0 (MessageKey.AppName),
            application_icon = APP_ICON,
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
