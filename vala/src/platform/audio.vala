//! The WCA inspection beeps — the Vala port of `src/platform/audio.rs`.
//!
//! The cues themselves are decided in `core/timer`; this module only turns a
//! cue into sound.
//!
//! The WAV files are generated here rather than shipped: two short pulses of a
//! C6 tone (one for the 8 s signal, two for 12 s), 16-bit mono PCM with
//! fade-in/out so the edges do not click. They are written to the temp dir on
//! first use and reused after. Playback tries the first available player
//! (PipeWire, PulseAudio, GStreamer, ALSA) and is fire-and-forget — a failed
//! beep must never take the timer down.

namespace PuzzleTimer.Platform {

    using PuzzleTimer.Core;

    private const uint SAMPLE_RATE = 44100;
    private const double TONE_HZ = 1046.5; // C6 — high enough to cut through fan noise
    private const uint PULSE_MS = 90;
    private const uint GAP_MS = 60; // silence between the two pulses of the 12 s signal
    private const uint FADE_MS = 5;

    /// One candidate player per entry: the first that starts wins.
    private const string[] PLAYERS = {
        "pw-play",
        "paplay",
        "gst-launch-1.0",
        "aplay",
    };

    /// Whether the player takes the file path directly (GStreamer is told a
    /// playbin URI instead).
    private bool player_takes_file (string player) {
        return player != "gst-launch-1.0";
    }

    private uint div_ceil (uint value, uint divisor) {
        return (value + divisor - 1) / divisor;
    }

    private uint min3 (uint a, uint b, uint c) {
        var low = a < b ? a : b;
        return low < c ? low : c;
    }

    private string beep_path (uint pulses) {
        return GLib.Path.build_filename (
            GLib.Environment.get_tmp_dir (),
            "puzzle-timer-beep-%u.wav".printf (pulses)
        );
    }

    /// The cached beep file, written on first use. Public because the cache is
    /// part of the beep's contract and the wizard checks it.
    public string wav_for (uint pulses) {
        var file = beep_path (pulses);
        if (GLib.FileUtils.test (file, GLib.FileTest.EXISTS)) {
            return file;
        }
        var bytes = wav_bytes (pulses);
        var stream = GLib.FileStream.open (file, "wb");
        if (stream != null) {
            stream.write (bytes);
            // The compact FileStream closes itself when it goes out of scope.
        }
        return file;
    }

    /// 16-bit mono PCM samples for `pulses` beeps. Public for the tests.
    public int16[] samples (uint pulses) {
        uint pulse_samples = div_ceil (SAMPLE_RATE * PULSE_MS, 1000);
        uint gap_samples = div_ceil (SAMPLE_RATE * GAP_MS, 1000);
        uint fade_samples = div_ceil (SAMPLE_RATE * FADE_MS, 1000);
        if (fade_samples < 1) {
            fade_samples = 1;
        }
        uint total = pulses * pulse_samples + (pulses - 1) * gap_samples;

        var samples = new int16[total];
        uint at = 0;
        for (uint pulse = 0; pulse < pulses; pulse++) {
            for (uint index = 0; index < pulse_samples; index++) {
                // 1.0 at the middle of the pulse, linear fade at both edges.
                uint edge = min3 (index + 1, pulse_samples - index, fade_samples);
                double envelope = Math.fmin (
                    (double) edge / (double) fade_samples, 1.0
                );
                double value = Math.sin (
                    2.0 * Math.PI * TONE_HZ * (double) index
                    / (double) SAMPLE_RATE
                ) * 0.5 * envelope * 32767.0;
                samples[at + index] = (int16) Math.round (value);
            }
            at += pulse_samples;
            if (pulse < pulses - 1) {
                at += gap_samples;
            }
        }
        return samples;
    }

    private void write_ascii (uint8[] bytes, uint at, string text) {
        for (int i = 0; i < text.length; i++) {
            bytes[at + i] = (uint8) text[i];
        }
    }

    private void write_u16 (uint8[] bytes, uint at, uint16 value) {
        bytes[at] = (uint8) (value & 0xff);
        bytes[at + 1] = (uint8) ((value >> 8) & 0xff);
    }

    private void write_u32 (uint8[] bytes, uint at, uint32 value) {
        bytes[at] = (uint8) (value & 0xff);
        bytes[at + 1] = (uint8) ((value >> 8) & 0xff);
        bytes[at + 2] = (uint8) ((value >> 16) & 0xff);
        bytes[at + 3] = (uint8) ((value >> 24) & 0xff);
    }

    /// Minimal RIFF/WAVE wrapper around 16-bit little-endian mono PCM. Public
    /// for the tests.
    public uint8[] wav_bytes (uint pulses) {
        var samples = samples (pulses);
        uint data_bytes = (uint) samples.length * 2;
        var bytes = new uint8[44 + data_bytes];

        write_ascii (bytes, 0, "RIFF");
        write_u32 (bytes, 4, 36 + data_bytes);
        write_ascii (bytes, 8, "WAVE");
        write_ascii (bytes, 12, "fmt ");
        write_u32 (bytes, 16, 16); // PCM chunk size
        write_u16 (bytes, 20, 1);  // format: PCM
        write_u16 (bytes, 22, 1);  // channels
        write_u32 (bytes, 24, SAMPLE_RATE);
        write_u32 (bytes, 28, SAMPLE_RATE * 2); // byte rate
        write_u16 (bytes, 32, 2);  // block align
        write_u16 (bytes, 34, 16); // bits per sample
        write_ascii (bytes, 36, "data");
        write_u32 (bytes, 40, data_bytes);
        for (uint i = 0; i < samples.length; i++) {
            write_u16 (bytes, 44 + i * 2, (uint16) samples[i]);
        }
        return bytes;
    }

    /// Play an inspection cue: 8 s = one beep, 12 s = two. Never throws and
    /// never blocks the caller — spawn errors just fall through to the next
    /// player.
    public void play_inspection_cue (InspectionCue cue) {
        var pulses = cue == InspectionCue.CUE8S ? 1u : 2u;
        var file = wav_for (pulses);
        foreach (var player in PLAYERS) {
            string[] argv;
            if (player_takes_file (player)) {
                argv = { player, file };
            } else {
                argv = { player, "playbin", "uri=file://" + file };
            }
            GLib.Pid pid;
            try {
                // Without DO_NOT_REAP_CHILD GLib reaps the player itself, so a
                // fired beep cannot linger as a zombie.
                GLib.Process.spawn_async (
                    null, argv, null, GLib.SpawnFlags.SEARCH_PATH, null,
                    out pid
                );
                return;
            } catch (GLib.SpawnError error) {
                continue; // ENOENT: try the next player
            }
        }
    }
}
