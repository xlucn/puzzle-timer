//! Application bootstrap: build the `Adw.Application`, load the stylesheet,
//! and let `ui` own the window. Nothing here builds widgets.

use libadwaita as adw;
use libadwaita::prelude::*;

use puzzle_timer::{platform, ui};

fn main() -> glib::ExitCode {
    #[cfg(target_os = "macos")]
    platform::macos::configure_bundle();

    // GLib's date formatter and gettext consult the process locale, so adopt
    // the environment's before GTK initialises or any thread starts.
    platform::i18n::adopt_environment_locale();

    let app = adw::Application::builder()
        .application_id(platform::meta::APP_ID)
        .build();

    app.connect_startup(|_| ui::load_css());
    app.connect_activate(ui::build_window);
    app.run()
}
