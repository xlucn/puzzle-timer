//! The WCA inspection beeps.
//!
//! The cues themselves are decided in `core::timer`; this module only turns a
//! cue into sound.
//!
//! The WAV files are generated here rather than shipped: two short pulses of a
//! C6 tone (one for the 8 s signal, two for 12 s), 16-bit mono PCM with
//! fade-in/out so the edges do not click. They are written to a private
//! per-user runtime directory on first use and reused after. Playback tries
//! the first available player (PipeWire, PulseAudio, GStreamer, ALSA) and is
//! fire-and-forget — a failed beep must never take the timer down.

use std::fs;
use std::io::{self, Write as _};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::OnceLock;

use crate::core::timer::InspectionCue;

const SAMPLE_RATE: u32 = 44_100;
const TONE_HZ: f64 = 1046.5; // C6 — high enough to cut through fan noise
const PULSE_MS: u32 = 90;
const GAP_MS: u32 = 60; // silence between the two pulses of the 12 s signal
const FADE_MS: u32 = 5;

/// One candidate player per entry: the first that starts wins.
const PLAYERS: [(&str, bool); 4] = [
    // (command, whether it takes the file argument directly)
    ("pw-play", true),
    ("paplay", true),
    ("gst-launch-1.0", false),
    ("aplay", true),
];

/// Create a directory only this user can write to, or validate one that is
/// already there. A shared temp directory must not let another user plant a
/// symlink where the beep file will be written.
fn ensure_private_dir(dir: &Path) -> io::Result<()> {
    #[cfg(unix)]
    {
        use std::os::unix::fs::{DirBuilderExt, MetadataExt};

        let create = fs::DirBuilder::new().mode(0o700).create(dir);
        match create {
            Ok(()) => Ok(()),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {
                let metadata = fs::symlink_metadata(dir)?;
                let private = metadata.file_type().is_dir()
                    && metadata.uid() == unsafe { libc::getuid() }
                    && metadata.mode() & 0o077 == 0;
                if private {
                    Ok(())
                } else {
                    Err(io::Error::new(
                        io::ErrorKind::PermissionDenied,
                        "beep directory is not private",
                    ))
                }
            }
            Err(error) => Err(error),
        }
    }
    #[cfg(not(unix))]
    {
        match fs::create_dir(dir) {
            Ok(()) => Ok(()),
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {
                let metadata = fs::symlink_metadata(dir)?;
                if metadata.file_type().is_dir() {
                    Ok(())
                } else {
                    Err(io::Error::new(
                        io::ErrorKind::PermissionDenied,
                        "beep directory is not a directory",
                    ))
                }
            }
            Err(error) => Err(error),
        }
    }
}

fn temp_beep_dir() -> PathBuf {
    #[cfg(unix)]
    {
        let uid = unsafe { libc::getuid() };
        std::env::temp_dir().join(format!("puzzle-timer-{uid}-beeps"))
    }
    #[cfg(not(unix))]
    {
        std::env::temp_dir().join("puzzle-timer-beeps")
    }
}

fn beep_dir() -> Option<&'static Path> {
    static DIR: OnceLock<Option<PathBuf>> = OnceLock::new();
    DIR.get_or_init(|| {
        #[cfg(unix)]
        if let Some(runtime) = std::env::var_os("XDG_RUNTIME_DIR") {
            let runtime = PathBuf::from(runtime);
            if runtime.is_absolute() {
                let dir = runtime.join("puzzle-timer-beeps");
                if ensure_private_dir(&dir).is_ok() {
                    return Some(dir);
                }
            }
        }
        let dir = temp_beep_dir();
        ensure_private_dir(&dir).ok().map(|()| dir)
    })
    .as_deref()
}

fn wav_len(pulses: u32) -> u64 {
    let sample_count = (pulses as usize)
        * (SAMPLE_RATE as usize * PULSE_MS as usize).div_ceil(1000)
        + (pulses as usize).saturating_sub(1)
            * (SAMPLE_RATE as usize * GAP_MS as usize).div_ceil(1000);
    44 + (sample_count * 2) as u64
}

fn wav_for(pulses: u32) -> Option<PathBuf> {
    let dir = beep_dir()?;
    let file = dir.join(format!("puzzle-timer-beep-{pulses}.wav"));
    let expected_len = wav_len(pulses);
    if let Ok(metadata) = fs::symlink_metadata(&file) {
        if metadata.file_type().is_file() && metadata.len() == expected_len {
            return Some(file);
        }
    }
    let bytes = wav_bytes(pulses);
    // Write next to the target and rename, so a crash cannot leave a partial
    // WAV that the next run would treat as cached.
    let temp = dir.join(format!(
        "puzzle-timer-beep-{pulses}.{}.tmp",
        std::process::id()
    ));
    let written = (|| -> io::Result<()> {
        let mut handle = fs::OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(true)
            .open(&temp)?;
        handle.write_all(&bytes)?;
        drop(handle);
        fs::rename(&temp, &file)
    })();
    if written.is_err() {
        let _ = fs::remove_file(&temp);
        return None;
    }
    Some(file)
}

/// `gst-launch` takes a URI, not a path: spaces, `#`, `?`, `%` and non-ASCII
/// bytes have to be percent-encoded or parts of the path are read as URI
/// syntax.
fn file_uri(path: &Path) -> String {
    let path_text = path.to_string_lossy().replace('\\', "/");
    let mut uri = String::from("file://");
    for byte in path_text.bytes() {
        if byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'.' | b'_' | b'~' | b'/' | b':') {
            uri.push(byte as char);
        } else {
            use std::fmt::Write as _;
            let _ = write!(uri, "%{byte:02X}");
        }
    }
    uri
}

/// 16-bit mono PCM samples for `pulses` beeps.
fn samples(pulses: u32) -> Vec<i16> {
    let pulse_samples = (SAMPLE_RATE * PULSE_MS).div_ceil(1000) as usize;
    let gap_samples = (SAMPLE_RATE * GAP_MS).div_ceil(1000) as usize;
    let fade_samples = (SAMPLE_RATE * FADE_MS).div_ceil(1000).max(1) as usize;
    let total = (pulses as usize) * pulse_samples + (pulses as usize - 1) * gap_samples;

    let mut samples = vec![0i16; total];
    let mut at = 0;
    for pulse in 0..pulses as usize {
        for index in 0..pulse_samples {
            // 1.0 at the middle of the pulse, linear fade at both edges.
            let edge = (index + 1).min(pulse_samples - index).min(fade_samples);
            let envelope = (edge as f64 / fade_samples as f64).min(1.0);
            let value = (std::f64::consts::TAU * TONE_HZ * index as f64 / SAMPLE_RATE as f64).sin()
                * 0.5
                * envelope
                * 32_767.0;
            samples[at + index] = value.round() as i16;
        }
        at += pulse_samples;
        if pulse < pulses as usize - 1 {
            at += gap_samples;
        }
    }
    samples
}

/// Minimal RIFF/WAVE wrapper around 16-bit little-endian mono PCM.
fn wav_bytes(pulses: u32) -> Vec<u8> {
    let samples = samples(pulses);
    let data_bytes = (samples.len() * 2) as u32;
    let mut bytes = Vec::with_capacity(44 + samples.len() * 2);

    bytes.extend_from_slice(b"RIFF");
    bytes.extend_from_slice(&(36 + data_bytes).to_le_bytes());
    bytes.extend_from_slice(b"WAVE");
    bytes.extend_from_slice(b"fmt ");
    bytes.extend_from_slice(&16u32.to_le_bytes()); // PCM chunk size
    bytes.extend_from_slice(&1u16.to_le_bytes()); // format: PCM
    bytes.extend_from_slice(&1u16.to_le_bytes()); // channels
    bytes.extend_from_slice(&SAMPLE_RATE.to_le_bytes());
    bytes.extend_from_slice(&(SAMPLE_RATE * 2).to_le_bytes()); // byte rate
    bytes.extend_from_slice(&2u16.to_le_bytes()); // block align
    bytes.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    bytes.extend_from_slice(b"data");
    bytes.extend_from_slice(&data_bytes.to_le_bytes());
    for sample in samples {
        bytes.extend_from_slice(&sample.to_le_bytes());
    }
    bytes
}

/// Play an inspection cue: 8 s = one beep, 12 s = two. Never throws and never
/// blocks the caller — spawn errors just fall through to the next player.
pub fn play_inspection_cue(cue: InspectionCue) {
    let pulses = match cue {
        InspectionCue::Cue8s => 1,
        InspectionCue::Cue12s => 2,
    };
    let Some(file) = wav_for(pulses) else {
        return;
    };
    let path = file.to_string_lossy().to_string();
    let uri = file_uri(&file);
    for (player, takes_file) in PLAYERS {
        let mut command = Command::new(player);
        if takes_file {
            command.arg(&path);
        } else {
            command.args(["playbin", &format!("uri={uri}")]);
        }
        command
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null());
        match command.spawn() {
            // The beep is fire-and-forget; reap it off the main thread so it
            // cannot linger as a zombie.
            Ok(mut child) => {
                std::thread::spawn(move || {
                    let _ = child.wait();
                });
                return;
            }
            Err(_) => continue, // ENOENT: try the next player
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn writes_a_riff_wave_with_the_requested_pulse_count() {
        let one = wav_bytes(1);
        let two = wav_bytes(2);
        assert_eq!(&one[..4], b"RIFF");
        assert_eq!(&one[8..12], b"WAVE");
        assert!(two.len() > one.len());
        // 44-byte header plus 16-bit samples.
        assert_eq!((one.len() - 44) % 2, 0);
        assert_eq!(one.len() as u64, wav_len(1));
        assert_eq!(two.len() as u64, wav_len(2));
    }

    #[test]
    fn the_pulses_are_audible_and_the_edges_are_faded() {
        let samples = samples(1);
        assert!(samples.iter().any(|sample| *sample != 0));
        assert!(samples[0].abs() < 2_000, "the first sample is faded in");
        let peak = samples.iter().map(|sample| sample.abs()).max().unwrap_or(0);
        assert!(peak > 8_000, "the middle of the pulse is loud: {peak}");
    }

    #[test]
    fn reuses_the_cached_file() {
        let file = wav_for(1).expect("beep file");
        assert!(file.exists());
        let first = fs::metadata(&file).expect("beep file").len();
        let again = wav_for(1).expect("beep file");
        assert_eq!(again, file);
        assert_eq!(fs::metadata(again).expect("beep file").len(), first);
    }

    #[test]
    fn escapes_uri_metacharacters_in_the_gstreamer_uri() {
        assert_eq!(
            file_uri(Path::new("/tmp/a b#c?d%e.wav")),
            "file:///tmp/a%20b%23c%3Fd%25e.wav"
        );
        assert_eq!(
            file_uri(Path::new("/tmp/café.wav")),
            "file:///tmp/caf%C3%A9.wav"
        );
    }
}
