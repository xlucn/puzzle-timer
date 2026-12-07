namespace PuzzleTimer.Tests {

    using PuzzleTimer.Core;

    private const uint CSTIMER_MODULE_TYPE_COUNT = 206;

    private void assert_scramble_length (string id, uint expected) {
        GLib.assert_cmpuint (scramble_length (id), GLib.CompareOperator.EQ, expected);
    }

    private string title_reassembled (string id) {
        string category;
        string name;
        scramble_type_title (id, out category, out name);
        return name == "" ? category : "%s - %s".printf (category, name);
    }

    public static void add_scramble_types_tests () {
        GLib.Test.add_func ("/scramble_types/offers_every_type", () => {
            // The table is private; the public surface must still know them all.
            var groups = scramble_groups ();
            uint flat = 0;
            foreach (var group in groups) {
                flat += group.choices.length;
            }
            GLib.assert_cmpuint (flat, GLib.CompareOperator.EQ,
                                 CSTIMER_MODULE_TYPE_COUNT);
            var unique = new GLib.HashTable<string, bool> (GLib.str_hash,
                                                           GLib.str_equal);
            foreach (var group in groups) {
                foreach (var choice in group.choices) {
                    GLib.assert_true (!unique.contains (choice.id));
                    unique.insert (choice.id, true);
                }
            }
            GLib.assert_cmpuint (unique.size (), GLib.CompareOperator.EQ,
                                 CSTIMER_MODULE_TYPE_COUNT);
        });

        GLib.Test.add_func ("/scramble_types/starts_on_333", () => {
            GLib.assert_cmpstr (SCRAMBLE_DEFAULT_TYPE, GLib.CompareOperator.EQ, "333");
            GLib.assert_true (is_scramble_type (SCRAMBLE_DEFAULT_TYPE));
        });

        GLib.Test.add_func ("/scramble_types/the_flat_catalogue_is_the_sweep_order", () => {
            var types = all_scramble_types ();
            GLib.assert_cmpuint (types.length, GLib.CompareOperator.EQ,
                                 CSTIMER_MODULE_TYPE_COUNT);
            GLib.assert_cmpstr (types[0].id, GLib.CompareOperator.EQ, "333");
            GLib.assert_cmpstr (types[types.length - 1].id,
                                GLib.CompareOperator.EQ, "eide");
        });

        GLib.Test.add_func ("/scramble_types/every_type_has_name_group_length", () => {
            foreach (var group in scramble_groups ()) {
                foreach (var choice in group.choices) {
                    GLib.assert_true (choice.id != "");
                    GLib.assert_true (choice.label.strip () != "");
                    GLib.assert_true (group.name.strip () != "");
                }
            }
        });

        GLib.Test.add_func ("/scramble_types/uses_cstimer_lengths", () => {
            assert_scramble_length ("333", 0);
            assert_scramble_length ("222so", 0);
            assert_scramble_length ("444wca", 40); // csTimer's menu stores -40
            assert_scramble_length ("555wca", 60);
            assert_scramble_length ("777wca", 100);
            assert_scramble_length ("333o", 25);
            assert_scramble_length ("r3ni", 5); // five cubes for multi-blind
            assert_scramble_length ("no-such-type", 0);
        });

        GLib.Test.add_func ("/scramble_types/fast_stand_in", () => {
            var fast = fast_scramble_type ("444wca");
            GLib.assert_true (fast != null);
            GLib.assert_cmpstr (fast, GLib.CompareOperator.EQ, "444m");
            assert_scramble_length (fast, scramble_length ("444wca"));
            GLib.assert_true (fast_scramble_type ("555wca") == null);
            GLib.assert_true (fast_scramble_type ("333") == null);
            GLib.assert_true (fast_scramble_type ("no-such-type") == null);
        });

        GLib.Test.add_func ("/scramble_types/length_kind", () => {
            GLib.assert_true (scramble_length_kind ("333o")
                              == ScrambleLengthKind.MOVES);
            GLib.assert_true (scramble_length_kind ("444wca")
                              == ScrambleLengthKind.MOVES);
            GLib.assert_true (scramble_length_kind ("easyc")
                              == ScrambleLengthKind.MOVES);
            GLib.assert_true (scramble_length_kind ("r3ni")
                              == ScrambleLengthKind.SCRAMBLES);
            GLib.assert_true (scramble_length_kind ("r3")
                              == ScrambleLengthKind.CUBES);
            GLib.assert_true (scramble_length_kind ("no-such-type")
                              == ScrambleLengthKind.MOVES);
        });

        GLib.Test.add_func ("/scramble_types/builds_the_two_selector_levels", () => {
            var groups = scramble_groups ();
            GLib.assert_cmpstr (groups[0].name, GLib.CompareOperator.EQ, "WCA");

            // Group order is first appearance; flattening restores the table.
            var seen = new GLib.HashTable<string, bool> (GLib.str_hash,
                                                         GLib.str_equal);
            string[] expected_groups = {};
            foreach (var group in groups) {
                if (!seen.contains (group.name)) {
                    seen.insert (group.name, true);
                    expected_groups += group.name;
                }
            }
            GLib.assert_cmpuint (expected_groups.length, GLib.CompareOperator.EQ,
                                 groups.length);
            for (uint i = 0; i < groups.length; i++) {
                GLib.assert_cmpstr (groups[i].name, GLib.CompareOperator.EQ,
                                    expected_groups[i]);
            }

            var ids = new GLib.HashTable<string, bool> (GLib.str_hash,
                                                        GLib.str_equal);
            uint flat = 0;
            foreach (var group in groups) {
                foreach (var choice in group.choices) {
                    GLib.assert_true (!ids.contains (choice.id));
                    ids.insert (choice.id, true);
                    flat++;
                }
            }
            GLib.assert_cmpuint (flat, GLib.CompareOperator.EQ,
                                 CSTIMER_MODULE_TYPE_COUNT);
        });

        GLib.Test.add_func ("/scramble_types/partitions_into_four_classes", () => {
            var sections = scramble_sections ();
            GLib.assert_cmpuint (sections.length, GLib.CompareOperator.EQ, 4);
            string[] names = { "WCA", "Other", "Special", "Jokes" };
            for (uint i = 0; i < 4; i++) {
                GLib.assert_cmpstr (sections[i].name, GLib.CompareOperator.EQ,
                                    names[i]);
            }

            // Flattening the sections restores the groups.
            var groups = scramble_groups ();
            uint flat = 0;
            foreach (var section in sections) {
                foreach (var group in section.groups) {
                    GLib.assert_cmpstr (group.name, GLib.CompareOperator.EQ,
                                        groups[flat].name);
                    flat++;
                }
            }
            GLib.assert_cmpuint (flat, GLib.CompareOperator.EQ, groups.length);

            GLib.assert_cmpstr (
                sections[0].groups[sections[0].groups.length - 1].name,
                GLib.CompareOperator.EQ, "FTO (Face-Turning Octahedron)"
            );
            GLib.assert_cmpstr (sections[1].groups[0].name,
                                GLib.CompareOperator.EQ, "15 puzzle");
            GLib.assert_cmpuint (sections[2].groups.length,
                                 GLib.CompareOperator.EQ, 3);
            string[] special = { "3x3x3 subsets", "Bandaged Cube", "Relays" };
            for (uint i = 0; i < 3; i++) {
                GLib.assert_cmpstr (sections[2].groups[i].name,
                                    GLib.CompareOperator.EQ, special[i]);
            }
            GLib.assert_cmpstr (sections[3].groups[0].name,
                                GLib.CompareOperator.EQ, "1x1x1");
        });

        GLib.Test.add_func ("/scramble_types/names_unique_inside_group", () => {
            foreach (var group in scramble_groups ()) {
                var labels = new GLib.HashTable<string, bool> (GLib.str_hash,
                                                               GLib.str_equal);
                foreach (var choice in group.choices) {
                    GLib.assert_true (!labels.contains (choice.label));
                    labels.insert (choice.label, true);
                    GLib.assert_true (choice.label.strip () != "");
                    GLib.assert_cmpuint (choice.default_length,
                                         GLib.CompareOperator.EQ,
                                         scramble_length (choice.id));
                }
            }

            ScrambleChoice? pll = null;
            foreach (var group in scramble_groups ()) {
                if (group.name != "3x3x3 CFOP") {
                    continue;
                }
                foreach (var choice in group.choices) {
                    if (choice.id == "pll") {
                        pll = choice;
                    }
                }
            }
            GLib.assert_true (pll != null);
            GLib.assert_cmpstr (pll.label, GLib.CompareOperator.EQ, "PLL");
            var pll_group = group_of_scramble_type ("pll");
            GLib.assert_true (pll_group != null);
            GLib.assert_cmpstr (pll_group, GLib.CompareOperator.EQ, "3x3x3 CFOP");
            var sq1_group = group_of_scramble_type ("sq1pll");
            GLib.assert_true (sq1_group != null);
            GLib.assert_cmpstr (sq1_group, GLib.CompareOperator.EQ, "Square-1");
            var wca_group = group_of_scramble_type ("333");
            GLib.assert_true (wca_group != null);
            GLib.assert_cmpstr (wca_group, GLib.CompareOperator.EQ, "WCA");
            GLib.assert_true (group_of_scramble_type ("no-such-type") == null);
        });

        GLib.Test.add_func ("/scramble_types/labels_prefix_the_group", () => {
            GLib.assert_cmpstr (scramble_type_label ("333"), GLib.CompareOperator.EQ,
                                "WCA - 3x3x3");
            GLib.assert_cmpstr (scramble_type_label ("pll"), GLib.CompareOperator.EQ,
                                "3x3x3 CFOP - PLL");
            GLib.assert_cmpstr (scramble_type_label ("sq1pll"),
                                GLib.CompareOperator.EQ, "Square-1 - PLL");
            foreach (var group in scramble_groups ()) {
                foreach (var choice in group.choices) {
                    GLib.assert_cmpstr (
                        scramble_type_label (choice.id), GLib.CompareOperator.EQ,
                        "%s - %s".printf (group.name, choice.label)
                    );
                }
            }
            GLib.assert_cmpstr (scramble_type_label ("no-such-type"),
                                GLib.CompareOperator.EQ, "no-such-type");
        });

        GLib.Test.add_func ("/scramble_types/titles_split_the_label", () => {
            string category;
            string name;
            scramble_type_title ("333", out category, out name);
            GLib.assert_cmpstr (category, GLib.CompareOperator.EQ, "WCA");
            GLib.assert_cmpstr (name, GLib.CompareOperator.EQ, "3x3x3");

            scramble_type_title ("pll", out category, out name);
            GLib.assert_cmpstr (category, GLib.CompareOperator.EQ, "3x3x3 CFOP");
            GLib.assert_cmpstr (name, GLib.CompareOperator.EQ, "PLL");

            foreach (var group in scramble_groups ()) {
                foreach (var choice in group.choices) {
                    GLib.assert_cmpstr (
                        title_reassembled (choice.id), GLib.CompareOperator.EQ,
                        scramble_type_label (choice.id)
                    );
                }
            }

            scramble_type_title ("no-such-type", out category, out name);
            GLib.assert_cmpstr (category, GLib.CompareOperator.EQ, "no-such-type");
            GLib.assert_cmpstr (name, GLib.CompareOperator.EQ, "");
        });
    }
}
