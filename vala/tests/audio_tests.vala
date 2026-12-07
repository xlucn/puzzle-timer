namespace PuzzleTimer.Tests {

    using PuzzleTimer.Platform;

    public static void add_audio_tests () {
        GLib.Test.add_func ("/platform/audio/writes_a_riff_wave_with_the_requested_pulse_count", () => {
            var one = wav_bytes (1);
            var two = wav_bytes (2);
            GLib.assert_true ((char) one[0] == 'R');
            GLib.assert_true ((char) one[1] == 'I');
            GLib.assert_true ((char) one[2] == 'F');
            GLib.assert_true ((char) one[3] == 'F');
            GLib.assert_true ((char) one[8] == 'W');
            GLib.assert_true ((char) one[9] == 'A');
            GLib.assert_true ((char) one[10] == 'V');
            GLib.assert_true ((char) one[11] == 'E');
            GLib.assert_true (two.length > one.length);
            GLib.assert_cmpuint ((one.length - 44) % 2,
                                 GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/platform/audio/the_pulses_are_audible_and_faded", () => {
            var data = samples (1);
            var non_zero = false;
            var peak = 0;
            foreach (var sample in data) {
                var value = (sample < 0 ? -(int) sample : (int) sample);
                if (value != 0) {
                    non_zero = true;
                }
                if (value > peak) {
                    peak = value;
                }
            }
            GLib.assert_true (non_zero);
            GLib.assert_true ((data[0] < 0 ? -(int) data[0] : (int) data[0]) < 2000);
            GLib.assert_true (peak > 8000);
        });

        GLib.Test.add_func ("/platform/audio/reuses_the_cached_file", () => {
            var file = wav_for (1);
            GLib.assert_true (GLib.FileUtils.test (file, GLib.FileTest.EXISTS));
            int64 size = 0;
            string contents;
            try {
                GLib.FileUtils.get_contents (file, out contents, out size);
            } catch (GLib.FileError error) {
                GLib.assert_true (false);
            }
            var again = wav_for (1);
            GLib.assert_cmpstr (again, GLib.CompareOperator.EQ, file);
            int64 again_size = 0;
            try {
                GLib.FileUtils.get_contents (again, out contents, out again_size);
            } catch (GLib.FileError error) {
                GLib.assert_true (false);
            }
            GLib.assert_true (size == again_size);
        });
    }
}
