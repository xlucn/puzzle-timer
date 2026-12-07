namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private class FeedCalls : GLib.Object {
        public GLib.GenericArray<ScrambleRequest> items =
            new GLib.GenericArray<ScrambleRequest> ();

        public uint length {
            get { return items.length; }
        }

        public ScrambleRequest get (uint index) {
            return items[index];
        }

        public void add (ScrambleRequest? request) {
            if (request != null) {
                items.add (request);
            }
        }

        public string[] types () {
            string[] result = {};
            for (uint i = 0; i < items.length; i++) {
                result += items[i].type_id;
            }
            return result;
        }
    }

    private ScrambleFeed make_feed (out FeedCalls calls, string type_id = "333",
                                    uint length = 0) {
        calls = new FeedCalls ();
        return new ScrambleFeed (type_id, length);
    }

    private void feed_start (ScrambleFeed feed, FeedCalls calls) {
        calls.add (feed.start ());
    }

    private void feed_advance (ScrambleFeed feed, FeedCalls calls) {
        calls.add (feed.advance ());
    }

    private void feed_set_type (ScrambleFeed feed, FeedCalls calls,
                                string type_id, uint length) {
        calls.add (feed.set_type (type_id, length));
    }

    private void feed_set_length (ScrambleFeed feed, FeedCalls calls, uint length) {
        calls.add (feed.set_length (length));
    }

    private void feed_refresh (ScrambleFeed feed, FeedCalls calls) {
        calls.add (feed.refresh ());
    }

    private void feed_settle (ScrambleFeed feed, FeedCalls calls, uint call,
                              string text) {
        var request = calls.get (call);
        calls.add (feed.settle (request.seq, request.type_id, text, null));
    }

    private void feed_fail (ScrambleFeed feed, FeedCalls calls, uint call,
                            string message) {
        var request = calls.get (call);
        feed.settle (request.seq, request.type_id, null, message);
    }

    private void assert_feed_types (FeedCalls calls, string[] expected) {
        var actual = calls.types ();
        GLib.assert_cmpuint (actual.length, GLib.CompareOperator.EQ,
                             expected.length);
        for (uint i = 0; i < expected.length; i++) {
            GLib.assert_cmpstr (actual[i], GLib.CompareOperator.EQ, expected[i]);
        }
    }

    private string seen_text (string? text) {
        return text ?? "";
    }

    public static void add_scramble_feed_tests () {
        GLib.Test.add_func ("/scramble_feed/generates_the_first_then_keeps_one_warm", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            var state = feed.state ();
            GLib.assert_cmpstr (state.type_id, GLib.CompareOperator.EQ, "333");
            GLib.assert_true (state.scramble == null);
            GLib.assert_true (state.error == null);

            feed_start (feed, calls);
            GLib.assert_true (feed.state ().scramble == null);
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 1);

            feed_settle (feed, calls, 0, "scramble A");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble A");
            GLib.assert_true (feed.state ().error == null);
            assert_feed_types (calls, { "333", "333" }); // current + warm

            feed_settle (feed, calls, 1, "scramble B");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble A"); // warm stays out of sight
        });

        GLib.Test.add_func ("/scramble_feed/start_is_a_no_op_once_under_way", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_start (feed, calls);
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 1);

            feed_settle (feed, calls, 0, "scramble A");
            feed_start (feed, calls);
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 2);
        });

        GLib.Test.add_func ("/scramble_feed/advance_swaps_in_the_warm_one", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_settle (feed, calls, 0, "scramble A");
            feed_settle (feed, calls, 1, "scramble B");

            feed_advance (feed, calls);
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble B");
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 3);

            feed_settle (feed, calls, 2, "scramble C");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble B");
        });

        GLib.Test.add_func ("/scramble_feed/advance_keeps_warm_generation", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_settle (feed, calls, 0, "scramble A");
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 2);

            feed_advance (feed, calls);
            GLib.assert_true (feed.state ().scramble == null);
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 2);

            feed_settle (feed, calls, 1, "scramble B");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble B");
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 3);

            feed_settle (feed, calls, 1, "scramble B"); // settling twice is harmless
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble B");
        });

        GLib.Test.add_func ("/scramble_feed/set_type_drops_stale_result", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_set_type (feed, calls, "444wca", 40);
            GLib.assert_cmpstr (feed.state ().type_id, GLib.CompareOperator.EQ,
                                "444wca");
            GLib.assert_true (feed.state ().scramble == null);

            feed_settle (feed, calls, 0, "stale 3x3 scramble");
            GLib.assert_true (feed.state ().scramble == null);

            feed_settle (feed, calls, 1, "4x4 scramble");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "4x4 scramble");
            assert_feed_types (calls, { "333", "444wca", "444wca" });
        });

        GLib.Test.add_func ("/scramble_feed/set_type_to_same_type_does_nothing", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_set_type (feed, calls, "333", 0);
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/scramble_feed/set_length_drops_both", () => {
            FeedCalls calls;
            var feed = make_feed (out calls, "333o", 25);
            feed_start (feed, calls);
            feed_settle (feed, calls, 0, "25-move scramble");
            feed_settle (feed, calls, 1, "25-move warm");

            feed_set_length (feed, calls, 10);
            GLib.assert_true (feed.state ().scramble == null);
            GLib.assert_cmpuint (calls.get (2).length, GLib.CompareOperator.EQ, 10);
            feed_settle (feed, calls, 2, "10-move scramble");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "10-move scramble");
            GLib.assert_cmpuint (calls.get (3).length, GLib.CompareOperator.EQ, 10);
            assert_feed_types (calls, { "333o", "333o", "333o", "333o" });
        });

        GLib.Test.add_func ("/scramble_feed/set_length_drops_stale_result", () => {
            FeedCalls calls;
            var feed = make_feed (out calls, "333o", 25);
            feed_start (feed, calls);
            feed_set_length (feed, calls, 10);
            feed_settle (feed, calls, 0, "stale 25-move scramble");
            GLib.assert_true (feed.state ().scramble == null);
            feed_settle (feed, calls, 1, "10-move scramble");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "10-move scramble");
        });

        GLib.Test.add_func ("/scramble_feed/set_length_to_same_length_does_nothing", () => {
            FeedCalls calls;
            var feed = make_feed (out calls, "333o", 25);
            feed_start (feed, calls);
            feed_set_length (feed, calls, 25);
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/scramble_feed/same_type_new_length_regenerates", () => {
            FeedCalls calls;
            var feed = make_feed (out calls, "333o", 25);
            feed_start (feed, calls);
            feed_set_type (feed, calls, "333o", 10);
            GLib.assert_cmpstr (feed.state ().type_id, GLib.CompareOperator.EQ,
                                "333o");
            GLib.assert_true (feed.state ().scramble == null);
            GLib.assert_cmpuint (calls.get (1).length, GLib.CompareOperator.EQ, 10);
        });

        GLib.Test.add_func ("/scramble_feed/refresh_replaces_both", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_settle (feed, calls, 0, "scramble A");
            feed_settle (feed, calls, 1, "scramble B");

            feed_refresh (feed, calls);
            GLib.assert_true (feed.state ().scramble == null);

            feed_settle (feed, calls, 2, "scramble C");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble C");
            GLib.assert_cmpuint (calls.length, GLib.CompareOperator.EQ, 4);
        });

        GLib.Test.add_func ("/scramble_feed/reports_failure_and_retries_on_refresh", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_fail (feed, calls, 0, "subscript out of range");

            GLib.assert_true (feed.state ().scramble == null);
            GLib.assert_cmpstr (feed.state ().error, GLib.CompareOperator.EQ,
                                "subscript out of range");

            feed_refresh (feed, calls);
            GLib.assert_true (feed.state ().error == null);
            feed_settle (feed, calls, 1, "scramble A");
            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble A");
            GLib.assert_true (feed.state ().error == null);
        });

        GLib.Test.add_func ("/scramble_feed/warm_failure_keeps_the_current", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_settle (feed, calls, 0, "scramble A");
            feed_fail (feed, calls, 1, "boom");

            GLib.assert_cmpstr (feed.state ().scramble, GLib.CompareOperator.EQ,
                                "scramble A");
            GLib.assert_cmpstr (feed.state ().error, GLib.CompareOperator.EQ,
                                "boom");

            feed_advance (feed, calls);
            GLib.assert_true (feed.state ().scramble == null);
            GLib.assert_true (feed.state ().error == null);

            feed_fail (feed, calls, 2, "boom again");
            GLib.assert_cmpstr (feed.state ().error, GLib.CompareOperator.EQ,
                                "boom again");
        });

        GLib.Test.add_func ("/scramble_feed/treats_empty_as_failure", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            feed_start (feed, calls);
            feed_settle (feed, calls, 0, "");
            GLib.assert_true (feed.state ().scramble == null);
            GLib.assert_cmpstr (feed.state ().error, GLib.CompareOperator.EQ,
                                EMPTY_SCRAMBLE);
        });

        GLib.Test.add_func ("/scramble_feed/announces_visible_changes_only", () => {
            FeedCalls calls;
            var feed = make_feed (out calls);
            var seen = new GLib.GenericArray<string> ();
            var id = feed.subscribe ((state) => {
                seen.add (seen_text (state.scramble));
            });

            feed_start (feed, calls);
            feed_settle (feed, calls, 0, "scramble A");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpstr (seen[0], GLib.CompareOperator.EQ, "");
            GLib.assert_cmpstr (seen[1], GLib.CompareOperator.EQ, "scramble A");

            feed_advance (feed, calls);
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 3);
            GLib.assert_cmpstr (seen[2], GLib.CompareOperator.EQ, "");

            feed.unsubscribe (id);
            feed_settle (feed, calls, 1, "scramble B");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 3);
        });
    }
}
