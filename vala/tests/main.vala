// Test entry point: `GLib.Test` runs every registered path.
int main (string[] args) {
    GLib.Test.init (ref args);
    PuzzleTimer.Tests.add_time_tests ();
    PuzzleTimer.Tests.add_calendar_tests ();
    PuzzleTimer.Tests.add_session_tests ();
    PuzzleTimer.Tests.add_stats_tests ();
    PuzzleTimer.Tests.add_records_tests ();
    PuzzleTimer.Tests.add_charts_tests ();
    PuzzleTimer.Tests.add_activity_tests ();
    PuzzleTimer.Tests.add_scramble_types_tests ();
    PuzzleTimer.Tests.add_session_library_tests ();
    PuzzleTimer.Tests.add_cs_timer_format_tests ();
    PuzzleTimer.Tests.add_scramble_feed_tests ();
    PuzzleTimer.Tests.add_session_import_tests ();
    PuzzleTimer.Tests.add_layout_tests ();
    PuzzleTimer.Tests.add_i18n_tests ();
    PuzzleTimer.Tests.add_i18n_catalogs_tests ();
    PuzzleTimer.Tests.add_preferences_tests ();
    PuzzleTimer.Tests.add_timer_tests ();
    PuzzleTimer.Tests.add_json_document_tests ();
    PuzzleTimer.Tests.add_random_tests ();
    PuzzleTimer.Tests.add_transfer_tests ();
    PuzzleTimer.Tests.add_date_tests ();
    PuzzleTimer.Tests.add_meta_tests ();
    PuzzleTimer.Tests.add_audio_tests ();
    PuzzleTimer.Tests.add_store_tests ();
    return GLib.Test.run ();
}
