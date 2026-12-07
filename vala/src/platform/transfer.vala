//! Reading and writing a file the user picked in a file dialog — the Vala port
//! of `src/platform/transfer.rs`.
//!
//! Import and export need one plain read and one plain write; they live here
//! rather than in the UI because only `platform/` touches the filesystem.
//! Unlike the store, these are not atomic: the user named the destination and
//! a half-written export is theirs to delete.

namespace PuzzleTimer.Platform {

    /// Read a whole text file. csTimer exports are UTF-8 JSON.
    public string? read_text (string path, out string? error) {
        error = null;
        string text;
        try {
            GLib.FileUtils.get_contents (path, out text);
        } catch (GLib.FileError read_error) {
            error = read_error.message;
            return null;
        }
        return text;
    }

    /// Write a whole text file, truncating whatever was there.
    public bool write_text (string path, string text, out string? error) {
        error = null;
        try {
            GLib.FileUtils.set_contents (path, text);
        } catch (GLib.FileError write_error) {
            error = write_error.message;
            return false;
        }
        return true;
    }
}
