//! The catalogue of scramble types csTimer offers — the Vala port of
//! `src/core/scramble_types.rs`.
//!
//! Pure data: no `cstimer_module` import, no GTK. The ids and default lengths
//! are what the scrambler needs at generation time; keeping them here means the
//! selector builds synchronously (no async startup) and the table itself can be
//! unit-tested without a worker or a display.
//!
//! Source of the data: csTimer's menu definition `scrdata` in
//! `src/lang/en-us.js` (GPL-3.0, © Shuang Chen and contributors) — the display
//! names, the menu groups and the length csTimer passes to the scrambler. Only
//! that data was taken, no code; csTimer and `cstimer_module` are credited in
//! the About dialog.
//!
//!   - `id` is what cstimer_module's getScramble(type, length) expects.
//!   - `default_length` is |len| from csTimer's menu entry. csTimer shows the
//!     absolute value in its length field and passes exactly that, so -40 for
//!     444wca becomes 40. The length matters: random-move scramblers need a
//!     positive one (getScramble("555wca", 0) returns ""), while random-state
//!     ones want 0 (getScramble("333", 25) would be the wrong generator).
//!   - `2226` is not in csTimer's menu at all: it is cstimer_module's 2x2
//!     6-gen scrambler, the counterpart of csTimer's `2223` "3-gen", so it gets
//!     the same default length.
//!
//! All 206 ids match cstimer_module v0.1.5's getScrambleTypes().

namespace PuzzleTimer.Core {

    /// One entry of the catalogue.
    public class ScrambleType : GLib.Object {
        /// Id understood by cstimer_module.
        public string id;
        /// Display name, e.g. "3x3x3". Stays English in every locale.
        public string name;
        /// csTimer menu group, e.g. "WCA" or "3x3x3 CFOP".
        public string group;
        /// Length argument for getScramble(); see the module note.
        public uint default_length;

        public ScrambleType (string id, string name, string group,
                             uint default_length) {
            this.id = id;
            this.name = name;
            this.group = group;
            this.default_length = default_length;
        }
    }

    /// Type the app opens with — also csTimer's default.
    public const string SCRAMBLE_DEFAULT_TYPE = "333";

    private ScrambleType[]? cached_types = null;

    /// Every type, in csTimer's menu order.
    private ScrambleType[] scramble_types () {
        if (cached_types == null) {
            cached_types = {
            new ScrambleType ("333", "3x3x3", "WCA", 0),
            new ScrambleType ("222so", "2x2x2", "WCA", 0),
            new ScrambleType ("444wca", "4x4x4", "WCA", 40),
            new ScrambleType ("555wca", "5x5x5", "WCA", 60),
            new ScrambleType ("666wca", "6x6x6", "WCA", 80),
            new ScrambleType ("777wca", "7x7x7", "WCA", 100),
            new ScrambleType ("333ni", "3x3 bld", "WCA", 0),
            new ScrambleType ("333fm", "3x3 fm", "WCA", 0),
            new ScrambleType ("333oh", "3x3 oh", "WCA", 0),
            new ScrambleType ("clkwca", "clock", "WCA", 0),
            new ScrambleType ("mgmp", "megaminx", "WCA", 70),
            new ScrambleType ("pyrso", "pyraminx", "WCA", 10),
            new ScrambleType ("skbso", "skewb", "WCA", 0),
            new ScrambleType ("ftoso", "FTO", "WCA", 0),
            new ScrambleType ("sqrs", "sq1", "WCA", 0),
            new ScrambleType ("444bld", "4x4 bld", "WCA", 40),
            new ScrambleType ("555bld", "5x5 bld", "WCA", 60),
            new ScrambleType ("r3ni", "3x3 mbld", "WCA", 5),
            new ScrambleType ("blank", "--", "WCA", 0),
            new ScrambleType ("333o", "random move", "3x3x3", 25),
            new ScrambleType ("333noob", "3x3x3 for noobs", "3x3x3", 25),
            new ScrambleType ("edges", "edges only", "3x3x3", 0),
            new ScrambleType ("corners", "corners only", "3x3x3", 0),
            new ScrambleType ("333ft", "3x3 ft", "3x3x3", 0),
            new ScrambleType ("333custom", "Custom", "3x3x3", 0),
            new ScrambleType ("pll", "PLL", "3x3x3 CFOP", 0),
            new ScrambleType ("oll", "OLL", "3x3x3 CFOP", 0),
            new ScrambleType ("lsll2", "last slot + last layer", "3x3x3 CFOP", 0),
            new ScrambleType ("ll", "last layer", "3x3x3 CFOP", 0),
            new ScrambleType ("zbll", "ZBLL", "3x3x3 CFOP", 0),
            new ScrambleType ("coll", "COLL", "3x3x3 CFOP", 0),
            new ScrambleType ("cll", "CLL", "3x3x3 CFOP", 0),
            new ScrambleType ("ell", "ELL", "3x3x3 CFOP", 0),
            new ScrambleType ("2gll", "2GLL", "3x3x3 CFOP", 0),
            new ScrambleType ("zzll", "ZZLL", "3x3x3 CFOP", 0),
            new ScrambleType ("zbls", "ZBLS", "3x3x3 CFOP", 0),
            new ScrambleType ("eols", "EOLS", "3x3x3 CFOP", 0),
            new ScrambleType ("wvls", "WVLS", "3x3x3 CFOP", 0),
            new ScrambleType ("vls", "VLS", "3x3x3 CFOP", 0),
            new ScrambleType ("f2l", "cross solved", "3x3x3 CFOP", 0),
            new ScrambleType ("eoline", "EOLine", "3x3x3 CFOP", 0),
            new ScrambleType ("eocross", "EO Cross", "3x3x3 CFOP", 0),
            new ScrambleType ("easyc", "easy cross", "3x3x3 CFOP", 3),
            new ScrambleType ("easyxc", "easy xcross", "3x3x3 CFOP", 4),
            new ScrambleType ("sbrx", "2nd Block", "3x3x3 Roux", 0),
            new ScrambleType ("cmll", "CMLL", "3x3x3 Roux", 0),
            new ScrambleType ("lse", "LSE", "3x3x3 Roux", 0),
            new ScrambleType ("lsemu", "LSE <M, U>", "3x3x3 Roux", 0),
            new ScrambleType ("mt3qb", "3QB", "3x3x3 Mehta", 0),
            new ScrambleType ("mteole", "EOLE", "3x3x3 Mehta", 0),
            new ScrambleType ("mttdr", "TDR", "3x3x3 Mehta", 0),
            new ScrambleType ("mt6cp", "6CP", "3x3x3 Mehta", 0),
            new ScrambleType ("mtcdrll", "CDRLL", "3x3x3 Mehta", 0),
            new ScrambleType ("mtl5ep", "L5EP", "3x3x3 Mehta", 0),
            new ScrambleType ("ttll", "TTLL", "3x3x3 Mehta", 0),
            new ScrambleType ("222o", "optimal", "2x2x2", 0),
            new ScrambleType ("2223", "3-gen", "2x2x2", 25),
            new ScrambleType ("2226", "6-gen", "2x2x2", 25),
            new ScrambleType ("222eg", "EG", "2x2x2", 0),
            new ScrambleType ("222eg0", "CLL", "2x2x2", 0),
            new ScrambleType ("222eg1", "EG1", "2x2x2", 0),
            new ScrambleType ("222eg2", "EG2", "2x2x2", 0),
            new ScrambleType ("222tcp", "TCLL+", "2x2x2", 0),
            new ScrambleType ("222tcn", "TCLL-", "2x2x2", 0),
            new ScrambleType ("222tc", "TCLL", "2x2x2", 0),
            new ScrambleType ("222lsall", "LS", "2x2x2", 0),
            new ScrambleType ("222nb", "No Bar", "2x2x2", 0),
            new ScrambleType ("444m", "random move", "4x4x4", 40),
            new ScrambleType ("444", "SiGN", "4x4x4", 40),
            new ScrambleType ("444yj", "YJ", "4x4x4", 40),
            new ScrambleType ("4edge", "4x4x4 edges", "4x4x4", 0),
            new ScrambleType ("RrUu", "R,r,U,u", "4x4x4", 40),
            new ScrambleType ("444ll", "Last layer", "4x4x4", 0),
            new ScrambleType ("444ell", "ELL", "4x4x4", 0),
            new ScrambleType ("444edo", "Edge only", "4x4x4", 0),
            new ScrambleType ("444cto", "Center only", "4x4x4", 0),
            new ScrambleType ("444ctud", "UD center solved", "4x4x4 Yau/Hoya", 0),
            new ScrambleType ("444ud3c", "UD+3E solved", "4x4x4 Yau/Hoya", 0),
            new ScrambleType ("444l8e", "Last 8 dedges", "4x4x4 Yau/Hoya", 0),
            new ScrambleType ("444ctrl", "RL center solved", "4x4x4 Yau/Hoya", 0),
            new ScrambleType ("444rlda", "RLDX center solved", "4x4x4 Yau/Hoya", 0),
            new ScrambleType ("444rlca", "RLDX cross solved", "4x4x4 Yau/Hoya", 0),
            new ScrambleType ("555", "SiGN", "5x5x5", 60),
            new ScrambleType ("5edge", "5x5x5 edges", "5x5x5", 8),
            new ScrambleType ("666si", "SiGN", "6x6x6", 80),
            new ScrambleType ("666p", "prefix", "6x6x6", 80),
            new ScrambleType ("666s", "suffix", "6x6x6", 80),
            new ScrambleType ("6edge", "6x6x6 edges", "6x6x6", 8),
            new ScrambleType ("777si", "SiGN", "7x7x7", 100),
            new ScrambleType ("777p", "prefix", "7x7x7", 100),
            new ScrambleType ("777s", "suffix", "7x7x7", 100),
            new ScrambleType ("7edge", "7x7x7 edges", "7x7x7", 8),
            new ScrambleType ("clkwcab", "wca (old)", "Clock", 0),
            new ScrambleType ("clknf", "WCA w/o y2", "Clock", 0),
            new ScrambleType ("clk", "jaap", "Clock", 0),
            new ScrambleType ("clko", "optimal", "Clock", 0),
            new ScrambleType ("clkc", "concise", "Clock", 0),
            new ScrambleType ("clke", "efficient pin order", "Clock", 0),
            new ScrambleType ("mgmc", "Carrot", "Megaminx", 70),
            new ScrambleType ("mgmo", "old style", "Megaminx", 70),
            new ScrambleType ("minx2g", "2-generator R,U", "Megaminx", 30),
            new ScrambleType ("mlsll", "last slot + last layer", "Megaminx", 0),
            new ScrambleType ("mgmso", "random state", "Megaminx", 0),
            new ScrambleType ("mgmpll", "PLL", "Megaminx", 0),
            new ScrambleType ("mgmll", "Last Layer", "Megaminx", 0),
            new ScrambleType ("pyro", "optimal", "Pyraminx", 0),
            new ScrambleType ("pyrm", "random move", "Pyraminx", 25),
            new ScrambleType ("pyrl4e", "L4E", "Pyraminx", 0),
            new ScrambleType ("pyr4c", "4 tips", "Pyraminx", 0),
            new ScrambleType ("pyrnb", "No bar", "Pyraminx", 0),
            new ScrambleType ("skbo", "optimal", "Skewb", 0),
            new ScrambleType ("skb", "random move", "Skewb", 25),
            new ScrambleType ("skbnb", "No bar", "Skewb", 0),
            new ScrambleType ("sqrcsp", "CSP", "Square-1", 0),
            new ScrambleType ("sq1pll", "PLL", "Square-1", 0),
            new ScrambleType ("sq1h", "face turn metric", "Square-1", 40),
            new ScrambleType ("sq1t", "twist metric", "Square-1", 20),
            new ScrambleType ("fto", "random move", "FTO (Face-Turning Octahedron)", 30),
            new ScrambleType ("ftol3t", "L3T", "FTO (Face-Turning Octahedron)", 0),
            new ScrambleType ("ftol4t", "L3T+LBT", "FTO (Face-Turning Octahedron)", 0),
            new ScrambleType ("ftotcp", "TCP", "FTO (Face-Turning Octahedron)", 0),
            new ScrambleType ("ftoedge", "edges only", "FTO (Face-Turning Octahedron)", 0),
            new ScrambleType ("ftocent", "centers only", "FTO (Face-Turning Octahedron)", 0),
            new ScrambleType ("ftocorn", "corners only", "FTO (Face-Turning Octahedron)", 0),
            new ScrambleType ("dmdso", "Diamond random state", "FTO (Face-Turning Octahedron)", 0),
            new ScrambleType ("15prp", "random state URLD", "15 puzzle", 0),
            new ScrambleType ("15prap", "random state ^<>v", "15 puzzle", 0),
            new ScrambleType ("15prmp", "random state Blank", "15 puzzle", 0),
            new ScrambleType ("15p", "random move URLD", "15 puzzle", 80),
            new ScrambleType ("15pat", "random move ^<>v", "15 puzzle", 80),
            new ScrambleType ("15pm", "random move Blank", "15 puzzle", 80),
            new ScrambleType ("8prp", "random state URLD", "8 puzzle", 0),
            new ScrambleType ("8prap", "random state ^<>v", "8 puzzle", 0),
            new ScrambleType ("8prmp", "random state Blank", "8 puzzle", 0),
            new ScrambleType ("133", "1x3x3 (Floppy Cube)", "LxMxN", 0),
            new ScrambleType ("223", "2x2x3 (Tower Cube)", "LxMxN", 0),
            new ScrambleType ("233", "2x3x3 (Domino)", "LxMxN", 25),
            new ScrambleType ("334", "3x3x4", "LxMxN", 40),
            new ScrambleType ("335", "3x3x5", "LxMxN", 25),
            new ScrambleType ("336", "3x3x6", "LxMxN", 40),
            new ScrambleType ("337", "3x3x7", "LxMxN", 40),
            new ScrambleType ("888", "8x8x8", "LxMxN", 120),
            new ScrambleType ("999", "9x9x9", "LxMxN", 120),
            new ScrambleType ("101010", "10x10x10", "LxMxN", 120),
            new ScrambleType ("111111", "11x11x11", "LxMxN", 120),
            new ScrambleType ("cubennn", "NxNxN", "LxMxN", 12),
            new ScrambleType ("mrbl", "Mirror Blocks", "LxMxN", 0),
            new ScrambleType ("gearso", "random state", "Gear Cube", 0),
            new ScrambleType ("gearo", "optimal", "Gear Cube", 0),
            new ScrambleType ("gear", "random move", "Gear Cube", 10),
            new ScrambleType ("klmso", "random state", "Kilominx", 0),
            new ScrambleType ("klmp", "Pochmann", "Kilominx", 30),
            new ScrambleType ("giga", "Pochmann", "Gigaminx", 300),
            new ScrambleType ("crz3a", "Crazy 3x3x3", "Crazy Puzzle", 30),
            new ScrambleType ("cm3", "Cmetrick", "Cmetrick", 25),
            new ScrambleType ("cm2", "Cmetrick Mini", "Cmetrick", 25),
            new ScrambleType ("heli", "Heli copter", "Helicopter Cube", 40),
            new ScrambleType ("helicv", "Curvy copter", "Helicopter Cube", 40),
            new ScrambleType ("heli2x2", "2x2 Heli random move", "Helicopter Cube", 70),
            new ScrambleType ("heli2x2g", "2x2 Heli by group", "Helicopter Cube", 5),
            new ScrambleType ("rediso", "random state", "Redi Cube", 0),
            new ScrambleType ("redim", "MoYu", "Redi Cube", 8),
            new ScrambleType ("redi", "random move", "Redi Cube", 20),
            new ScrambleType ("dinoso", "random state", "Dino Cube", 0),
            new ScrambleType ("dinoo", "optimal", "Dino Cube", 0),
            new ScrambleType ("ivyso", "random state", "Ivy cube", 0),
            new ScrambleType ("ivyo", "optimal", "Ivy cube", 0),
            new ScrambleType ("ivy", "random move", "Ivy cube", 10),
            new ScrambleType ("mpyrso", "random state", "Master Pyraminx", 0),
            new ScrambleType ("mpyr", "random move", "Master Pyraminx", 42),
            new ScrambleType ("prcp", "Pochmann", "Pyraminx Crystal", 70),
            new ScrambleType ("prco", "old style", "Pyraminx Crystal", 70),
            new ScrambleType ("sia113", "1x1x3 block", "Siamese Cube", 25),
            new ScrambleType ("sia123", "1x2x3 block", "Siamese Cube", 25),
            new ScrambleType ("sia222", "2x2x2 block", "Siamese Cube", 25),
            new ScrambleType ("sq2", "Square-2", "Square", 20),
            new ScrambleType ("ssq1t", "Super Square-1", "Square", 20),
            new ScrambleType ("sfl", "sfl", "Super Floppy", 25),
            new ScrambleType ("ufo", "Jaap style", "UFO", 25),
            new ScrambleType ("ctico", "Icosamate random move", "Icosahedron", 60),
            new ScrambleType ("2gen", "2-generator R,U", "3x3x3 subsets", 0),
            new ScrambleType ("2genl", "2-generator L,U", "3x3x3 subsets", 0),
            new ScrambleType ("roux", "Roux-generator M,U", "3x3x3 subsets", 0),
            new ScrambleType ("3gen_F", "3-generator F,R,U", "3x3x3 subsets", 0),
            new ScrambleType ("3gen_L", "3-generator R,U,L", "3x3x3 subsets", 0),
            new ScrambleType ("RrU", "3-generator R,r,U", "3x3x3 subsets", 0),
            new ScrambleType ("333drud", "Domino Subgroup", "3x3x3 subsets", 0),
            new ScrambleType ("half", "half turns only", "3x3x3 subsets", 0),
            new ScrambleType ("lsll", "last slot + last layer (old)", "3x3x3 subsets", 15),
            new ScrambleType ("bic", "Bicube", "Bandaged Cube", 30),
            new ScrambleType ("bsq", "Square-1 /,(1,0)", "Bandaged Cube", 25),
            new ScrambleType ("r3", "lots of 3x3x3s", "Relays", 5),
            new ScrambleType ("r234", "234 relay", "Relays", 0),
            new ScrambleType ("r2345", "2345 relay", "Relays", 0),
            new ScrambleType ("r23456", "23456 relay", "Relays", 0),
            new ScrambleType ("r234567", "234567 relay", "Relays", 0),
            new ScrambleType ("r234w", "234 relay (WCA)", "Relays", 0),
            new ScrambleType ("r2345w", "2345 relay (WCA)", "Relays", 0),
            new ScrambleType ("r23456w", "23456 relay (WCA)", "Relays", 0),
            new ScrambleType ("r234567w", "234567 relay (WCA)", "Relays", 0),
            new ScrambleType ("rmngf", "Mini Guildford", "Relays", 0),
            new ScrambleType ("111", "x y z", "1x1x1", 25),
            new ScrambleType ("-1", "-1", "-1x-1x-1", 25),
            new ScrambleType ("112", "112", "1x1x2", 25),
            new ScrambleType ("lol", "lol", "LOL", 25),
            new ScrambleType ("eide", "eide", "Derrick Eide", 25),
            };
        }
        return cached_types;
    }

    /// Every entry, in csTimer's menu order — the order the scramble sweep
    /// and the parity hash depend on.
    public ScrambleType[] all_scramble_types () {
        return scramble_types ();
    }

    /// The catalogue entry for `id`, if it is one of ours.
    public ScrambleType? scramble_type (string id) {
        foreach (var entry in scramble_types ()) {
            if (entry.id == id) {
                return entry;
            }
        }
        return null;
    }

    /// Whether `id` names a type in this catalogue (a hand-edited file's guard).
    public bool is_scramble_type (string id) {
        return scramble_type (id) != null;
    }

    /// Length to pass to getScramble() for `id`; 0 for an id we don't know.
    public uint scramble_length (string id) {
        var entry = scramble_type (id);
        return entry == null ? 0 : entry.default_length;
    }

    /// Category a type belongs to, or null for an unknown id.
    public string? group_of_scramble_type (string id) {
        var entry = scramble_type (id);
        return entry == null ? null : entry.group;
    }

    /// Both levels of the menu on one line: `Category - type`.
    ///
    /// The canonical single-line rendering of a type's name: the header's split
    /// form (`scramble_type_title`, the two lines of an `Adw.WindowTitle`) is
    /// unit-tested to reassemble into exactly this, and the picker's rows show
    /// bare names. A name is only unique inside its group, so the group is not
    /// decoration.
    ///
    /// An unknown id (a hand-edited session index) comes back verbatim.
    public string scramble_type_label (string id) {
        var entry = scramble_type (id);
        return entry == null ? id : "%s - %s".printf (entry.group, entry.name);
    }

    /// The same two levels as separate lines for `Adw.WindowTitle`: category
    /// over type name. Reassembling with `" - "` reproduces
    /// `scramble_type_label` for every id. An unknown id comes back as the
    /// category with an empty name; `Adw.WindowTitle` hides an empty subtitle
    /// natively, so the verbatim id still shows, alone on one line.
    public void scramble_type_title (string id, out string category,
                                     out string name) {
        var entry = scramble_type (id);
        if (entry == null) {
            category = id;
            name = "";
        } else {
            category = entry.group;
            name = entry.name;
        }
    }

    /// The random-move stand-in for a type whose own scramble runs a solver, or
    /// null when it has none. csTimer's "fast" option swaps it in: 4x4x4
    /// random-state takes about a second, the random-move list is instant, and
    /// both are 40 moves. The chosen type stays what the session and the header
    /// show — only the generator changes.
    public string? fast_scramble_type (string id) {
        return id == "444wca" ? "444m" : null;
    }

    /// What the length argument counts for `id`.
    public enum ScrambleLengthKind {
        /// Random moves — the common reading.
        MOVES,
        /// Multi-blind: the number of scrambles.
        SCRAMBLES,
        /// "Lots of 3x3x3s": the number of cubes.
        CUBES,
    }

    /// The label the UI puts on the length spinner for `id`.
    public ScrambleLengthKind scramble_length_kind (string id) {
        switch (id) {
        case "r3ni":
            return ScrambleLengthKind.SCRAMBLES;
        case "r3":
            return ScrambleLengthKind.CUBES;
        default:
            return ScrambleLengthKind.MOVES;
        }
    }

    /// One type as the selector shows it beneath its category.
    public class ScrambleChoice : GLib.Object {
        public string id;
        public string label;
        public uint default_length;

        public ScrambleChoice (string id, string label, uint default_length) {
            this.id = id;
            this.label = label;
            this.default_length = default_length;
        }
    }

    /// Every category, in csTimer's menu order, with its types beneath it.
    ///
    /// Groups are taken in order of first appearance, which is csTimer's order,
    /// so the first selector reads WCA, 3x3x3, 3x3x3 CFOP, …
    public class ScrambleGroup : GLib.Object {
        public string name;
        public ScrambleChoice[] choices;

        public ScrambleGroup (string name, ScrambleChoice[] choices) {
            this.name = name;
            this.choices = choices;
        }
    }

    public ScrambleGroup[] scramble_groups () {
        ScrambleGroup[] groups = {};
        foreach (var entry in scramble_types ()) {
            ScrambleGroup? group = null;
            foreach (var candidate in groups) {
                if (candidate.name == entry.group) {
                    group = candidate;
                    break;
                }
            }
            var choice = new ScrambleChoice (entry.id, entry.name,
                                             entry.default_length);
            if (group == null) {
                groups += new ScrambleGroup (entry.group, { choice });
            } else {
                var choices = group.choices;
                choices += choice;
                group.choices = choices;
            }
        }
        return groups;
    }

    /// One higher class of categories — csTimer's disabled `===X===` header
    /// rows in `scrdata`, rendered as an `Adw.SidebarSection` with a separator.
    public class ScrambleSection : GLib.Object {
        /// Class title, e.g. "WCA" or "Jokes".
        public string name;
        /// Its groups, in menu order.
        public ScrambleGroup[] groups;

        public ScrambleSection (string name, ScrambleGroup[] groups) {
            this.name = name;
            this.groups = groups;
        }
    }

    /// `[class title, first group of the class]` — boundaries at the headers.
    private const string[] SECTION_NAMES = { "WCA", "Other", "Special", "Jokes" };
    private const string[] SECTION_FIRST_GROUPS = {
        "WCA", "15 puzzle", "3x3x3 subsets", "1x1x1",
    };

    /// The higher classes, in menu order; partitions `scramble_groups`.
    public ScrambleSection[] scramble_sections () {
        var all = scramble_groups ();
        int[] starts = {};
        foreach (var first in SECTION_FIRST_GROUPS) {
            for (uint i = 0; i < all.length; i++) {
                if (all[i].name == first) {
                    starts += (int) i;
                    break;
                }
            }
        }
        ScrambleSection[] sections = {};
        for (uint index = 0; index < starts.length; index++) {
            var at = starts[index];
            var end = index + 1 < starts.length ? starts[index + 1]
                                               : (int) all.length;
            ScrambleGroup[] groups = {};
            for (int i = at; i < end; i++) {
                groups += all[i];
            }
            sections += new ScrambleSection (SECTION_NAMES[index], groups);
        }
        return sections;
    }
}
