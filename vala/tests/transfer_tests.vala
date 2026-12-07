namespace PuzzleTimer.Tests {

    using PuzzleTimer.Platform;

    public static void add_transfer_tests () {
        GLib.Test.add_func ("/platform/transfer/round_trips_a_text_file", () => {
            string directory;
            try {
                directory = GLib.DirUtils.make_tmp (
                    "puzzle-timer-transfer-XXXXXX"
                );
            } catch (GLib.FileError error) {
                GLib.assert_true (false);
                return;
            }
            var path = GLib.Path.build_filename (directory, "export.json");

            string? error = null;
            GLib.assert_true (write_text (path, "{\"a\": 1}\n", out error));
            GLib.assert_true (error == null);
            GLib.assert_cmpstr (read_text (path, out error),
                                GLib.CompareOperator.EQ, "{\"a\": 1}\n");
            GLib.assert_true (error == null);

            GLib.FileUtils.remove (path);
            GLib.DirUtils.remove (directory);
        });

        GLib.Test.add_func ("/platform/transfer/reports_a_missing_file", () => {
            string? error = null;
            var text = read_text ("/nonexistent/puzzle-timer/file.json",
                                  out error);
            GLib.assert_true (text == null);
            GLib.assert_true (error != null);
        });
    }
}
