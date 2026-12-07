namespace PuzzleTimer.Tests {

    using PuzzleTimer.Platform;

    public static void add_random_tests () {
        GLib.Test.add_func ("/platform/random/is_sixty_four_hex_characters", () => {
            var seed = random_seed ();
            GLib.assert_cmpuint (seed.length, GLib.CompareOperator.EQ, 64);
            for (int i = 0; i < seed.length; i++) {
                var ch = seed[i];
                var hex = (ch >= '0' && ch <= '9')
                    || (ch >= 'a' && ch <= 'f')
                    || (ch >= 'A' && ch <= 'F');
                GLib.assert_true (hex);
            }
        });

        GLib.Test.add_func ("/platform/random/differs_between_calls", () => {
            GLib.assert_true (random_seed () != random_seed ());
        });
    }
}
