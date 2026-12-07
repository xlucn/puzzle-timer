namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private Solve stored (uint64 id) {
        return new Solve () {
            id = id,
            time_ms = 1000.0 * (double) id,
            scramble = "scramble %llu".printf (id),
            scramble_type = "333",
            created_at_ms = 1700000000000.0 + (double) id,
        };
    }

    private NewSolve fresh (double time_ms) {
        return NewSolve.create (time_ms, "R U R' U'", "333", 1700000000000.0);
    }

    private void assert_u64 (uint64 actual, uint64 expected) {
        GLib.assert_cmpuint ((uint) actual, GLib.CompareOperator.EQ, (uint) expected);
    }

    private uint64[] ids (Session session) {
        uint64[] result = {};
        foreach (var solve in session.solves ()) {
            result += solve.id;
        }
        return result;
    }

    private void assert_ids (Session session, uint64[] expected) {
        var actual = ids (session);
        GLib.assert_cmpuint (actual.length, GLib.CompareOperator.EQ, expected.length);
        for (uint i = 0; i < expected.length; i++) {
            assert_u64 (actual[i], expected[i]);
        }
    }

    public static void add_session_tests () {
        GLib.Test.add_func ("/session/appends", () => {
            var session = new Session ();
            GLib.assert_cmpuint (session.length, GLib.CompareOperator.EQ, 0);

            var first = session.add (fresh (12345.0));
            var second = session.add (fresh (9876.0));

            assert_u64 (first.id, 1);
            assert_u64 (second.id, 2);
            assert_ids (session, { 1, 2 });
            GLib.assert_cmpfloat (second.time_ms, GLib.CompareOperator.EQ, 9876.0);
        });

        GLib.Test.add_func ("/session/announces_additions", () => {
            var session = new Session ();
            SessionChange[] seen = {};
            session.changed.connect ((change) => { seen += change; });

            session.add (fresh (1000.0));
            session.add (fresh (2000.0));

            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_true (seen[0].kind == SessionChange.Kind.ADDED);
            GLib.assert_cmpuint (seen[0].position, GLib.CompareOperator.EQ, 0);
            GLib.assert_true (seen[1].kind == SessionChange.Kind.ADDED);
            GLib.assert_cmpuint (seen[1].position, GLib.CompareOperator.EQ, 1);
            assert_u64 (seen[1].solve.id, 2);
        });

        GLib.Test.add_func ("/session/continues_numbering", () => {
            var session = new Session ({ stored (4), stored (9) });
            assert_u64 (session.add (fresh (1000.0)).id, 10);
        });

        GLib.Test.add_func ("/session/finds_by_id", () => {
            var session = new Session ({ stored (1), stored (2) });
            var found = session.find (2);
            GLib.assert_true (found != null);
            GLib.assert_cmpfloat (found.time_ms, GLib.CompareOperator.EQ, 2000.0);
            GLib.assert_true (session.find (99) == null);
            GLib.assert_true (session.index_of (1) == 0);
            GLib.assert_true (session.index_of (99) == null);
        });

        GLib.Test.add_func ("/session/removes", () => {
            var session = new Session ({ stored (1), stored (2), stored (3) });
            SessionChange[] seen = {};
            session.changed.connect ((change) => { seen += change; });

            var removed = session.remove (2);
            GLib.assert_true (removed != null);
            assert_u64 (removed.solve.id, 2);
            GLib.assert_cmpuint (removed.position, GLib.CompareOperator.EQ, 1);
            assert_ids (session, { 1, 3 });
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == SessionChange.Kind.REMOVED);
            GLib.assert_true (seen[0].removed != null);
        });

        GLib.Test.add_func ("/session/refuses_unknown_remove", () => {
            var session = new Session ({ stored (1) });
            GLib.assert_true (session.remove (7) == null);
            assert_ids (session, { 1 });
        });

        GLib.Test.add_func ("/session/no_id_reuse", () => {
            var session = new Session ();
            var added = session.add (fresh (1000.0));
            session.remove (added.id);
            assert_u64 (session.add (fresh (2000.0)).id, 2);
        });

        GLib.Test.add_func ("/session/restores_exactly", () => {
            var session = new Session ({ stored (1), stored (2), stored (3) });
            var removed = session.remove (2);
            SessionChange[] seen = {};
            session.changed.connect ((change) => { seen += change; });

            var restored = session.restore (removed);
            GLib.assert_true (restored != null);
            assert_ids (session, { 1, 2, 3 });
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == SessionChange.Kind.RESTORED);
            GLib.assert_cmpuint (seen[0].position, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/session/restores_newest_at_end", () => {
            var session = new Session ({ stored (1), stored (2) });
            var removed = session.remove (2);
            session.restore (removed);
            assert_ids (session, { 1, 2 });
        });

        GLib.Test.add_func ("/session/restore_clamps", () => {
            var session = new Session ({ stored (1), stored (2), stored (3) });
            var last = session.remove (3);
            session.remove (1);
            session.restore (last);
            assert_ids (session, { 2, 3 });
        });

        GLib.Test.add_func ("/session/restore_idempotent", () => {
            var session = new Session ({ stored (1) });
            var removed = session.remove (1);
            GLib.assert_true (session.restore (removed) != null);
            GLib.assert_true (session.restore (removed) == null);
            assert_ids (session, { 1 });
        });

        GLib.Test.add_func ("/session/restore_foreign_id", () => {
            var session = new Session ();
            session.restore (new RemovedSolve (stored (42), 0));
            assert_ids (session, { 42 });
            assert_u64 (session.add (fresh (1000.0)).id, 43);
        });

        GLib.Test.add_func ("/session/delete_restore_cycle", () => {
            var session = new Session ({ stored (1), stored (2), stored (3) });
            var removed = session.remove (3);
            session.restore (removed);
            assert_ids (session, { 1, 2, 3 });
            assert_u64 (session.add (fresh (4000.0)).id, 4);
        });

        GLib.Test.add_func ("/session/sets_penalty", () => {
            var session = new Session ({ stored (1), stored (2) });
            SessionChange[] seen = {};
            session.changed.connect ((change) => { seen += change; });

            var solve = session.set_penalty (2, Penalty.PLUS2);
            GLib.assert_true (solve != null);
            GLib.assert_true (solve.penalty == Penalty.PLUS2);
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == SessionChange.Kind.PENALTY);
            GLib.assert_cmpuint (seen[0].position, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].solve == solve);
        });

        GLib.Test.add_func ("/session/replaces_penalty", () => {
            var session = new Session ({ stored (1) });
            session.set_penalty (1, Penalty.PLUS2);
            session.set_penalty (1, Penalty.DNF);
            var solve = session.find (1);
            GLib.assert_true (solve != null);
            GLib.assert_true (solve.penalty == Penalty.DNF);
        });

        GLib.Test.add_func ("/session/clears_penalty", () => {
            var session = new Session ({ stored (1) });
            session.set_penalty (1, Penalty.DNF);
            session.set_penalty (1, null);
            var solve = session.find (1);
            GLib.assert_true (solve != null);
            GLib.assert_true (solve.penalty == null);
        });

        GLib.Test.add_func ("/session/penalty_no_op", () => {
            var session = new Session ({ stored (1) });
            int count = 0;
            session.changed.connect ((change) => { count++; });

            session.set_penalty (1, Penalty.PLUS2);
            session.set_penalty (1, Penalty.PLUS2);

            GLib.assert_cmpint (count, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/session/penalty_unknown", () => {
            var session = new Session ({ stored (1) });
            GLib.assert_true (session.set_penalty (99, Penalty.DNF) == null);
            GLib.assert_true (session.set_penalty (99, null) == null);
        });

        GLib.Test.add_func ("/session/penalty_with_solve", () => {
            var session = new Session ({ stored (1) });
            var next = NewSolve.create (4790.0, "R U R'", "333", 1700000000000.0);
            next.penalty = Penalty.DNF;
            var solve = session.add (next);
            assert_u64 (solve.id, 2);
            GLib.assert_true (solve.penalty == Penalty.DNF);

            var clean = session.add (NewSolve.create (5010.0, "U2 F'", "333", 1700000001000.0));
            GLib.assert_true (clean.penalty == null);
        });

        GLib.Test.add_func ("/session/sets_comment", () => {
            var session = new Session ({ stored (1) });
            SessionChange[] seen = {};
            session.changed.connect ((change) => { seen += change; });

            var solve = session.set_comment (1, "lockup on the last alg");
            GLib.assert_true (solve != null);
            GLib.assert_cmpstr (solve.comment, GLib.CompareOperator.EQ,
                                "lockup on the last alg");
            GLib.assert_cmpuint (seen.length, GLib.CompareOperator.EQ, 1);
            GLib.assert_true (seen[0].kind == SessionChange.Kind.COMMENT);
            GLib.assert_cmpuint (seen[0].position, GLib.CompareOperator.EQ, 0);
        });

        GLib.Test.add_func ("/session/replaces_and_clears_comment", () => {
            var session = new Session ({ stored (1) });
            session.set_comment (1, "first note");
            session.set_comment (1, "second note");
            var solve = session.find (1);
            GLib.assert_true (solve != null);
            GLib.assert_cmpstr (solve.comment, GLib.CompareOperator.EQ, "second note");

            session.set_comment (1, null);
            GLib.assert_true (solve.comment == null);
        });

        GLib.Test.add_func ("/session/empty_comment_is_none", () => {
            var session = new Session ({ stored (1) });
            session.set_comment (1, "");
            var solve = session.find (1);
            GLib.assert_true (solve != null);
            GLib.assert_true (solve.comment == null);
        });

        GLib.Test.add_func ("/session/comment_no_op", () => {
            var session = new Session ({ stored (1) });
            int count = 0;
            session.changed.connect ((change) => { count++; });

            session.set_comment (1, "note");
            session.set_comment (1, "note");

            GLib.assert_cmpint (count, GLib.CompareOperator.EQ, 1);
        });

        GLib.Test.add_func ("/session/comment_unknown", () => {
            var session = new Session ({ stored (1) });
            GLib.assert_true (session.set_comment (99, "note") == null);
        });

        GLib.Test.add_func ("/session/listener_reads_solves", () => {
            var session = new Session ();
            uint[] lengths = {};
            session.changed.connect ((change) => {
                uint count = 0;
                foreach (var solve in session.solves ()) {
                    count++;
                }
                lengths += count;
            });

            session.add (fresh (1000.0));
            session.add (fresh (2000.0));

            GLib.assert_cmpuint (lengths.length, GLib.CompareOperator.EQ, 2);
            GLib.assert_cmpuint (lengths[0], GLib.CompareOperator.EQ, 1);
            GLib.assert_cmpuint (lengths[1], GLib.CompareOperator.EQ, 2);
        });

        GLib.Test.add_func ("/session/unsubscribes", () => {
            var session = new Session ();
            int count = 0;
            ulong id = session.changed.connect ((change) => { count++; });

            session.add (fresh (1000.0));
            GLib.assert_cmpint (count, GLib.CompareOperator.EQ, 1);

            GLib.SignalHandler.disconnect (session, id);
            session.add (fresh (2000.0));
            GLib.assert_cmpint (count, GLib.CompareOperator.EQ, 1);
        });
    }
}
