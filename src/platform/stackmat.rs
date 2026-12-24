//! Audio capture for Stackmat-compatible timers.
//!
//! The timer's 3.5 mm output carries the serial stream decoded by
//! `core::stackmat`. This module owns the OS side: list the audio capture
//! sources the desktop offers, start a recorder subprocess on the chosen
//! source, and read its 16-bit mono 48 kHz output on a worker thread. The UI
//! receives decoded packets and failures over an `async_channel`.
//!
//! PipeWire (`pw-record`) is tried first, then PulseAudio (`parec` /
//! `parecord`). No audio device is touched until a capture is started, and
//! dropping [`StackmatCapture`] stops the recorder and joins its thread.

use std::io::Read;
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use crate::core::stackmat::{SAMPLE_RATE, StackmatDecoder, StackmatPacket};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct InputSource {
    /// PulseAudio/PipeWire source name, passed to the recorder.
    pub name: String,
    /// Human-readable source description from `pactl`.
    pub description: String,
}

#[derive(Clone, Debug)]
pub enum StackmatEvent {
    /// A valid packet decoded from the audio line.
    Packet(StackmatPacket),
    /// The recorder could not start, or stopped unexpectedly. The detail is
    /// for the log; the UI shows a localized message.
    Error(String),
}

/// How long `pactl list sources` may take before we assume the audio server
/// is wedged and show no devices instead of leaving a listing thread stuck.
const PACTL_TIMEOUT: Duration = Duration::from_secs(2);

/// List the non-monitor audio capture sources, or an empty list when the
/// system has no queryable PulseAudio/PipeWire server.
pub fn input_sources() -> Vec<InputSource> {
    let Some((status, stdout)) = command_with_timeout("pactl", &["list", "sources"], PACTL_TIMEOUT)
    else {
        return Vec::new();
    };
    if !status.success() {
        return Vec::new();
    }
    parse_pactl_sources(&String::from_utf8_lossy(&stdout))
}

/// Run a short-lived query command, draining its stdout while it runs, and
/// kill it if it misses the deadline. `None` covers spawn errors, timeouts
/// and read errors alike: the caller only needs to know no answer arrived.
fn command_with_timeout(
    program: &str,
    args: &[&str],
    timeout: Duration,
) -> Option<(std::process::ExitStatus, Vec<u8>)> {
    let mut command = Command::new(program);
    command
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt as _;
        // Put the query in its own process group so a timeout also kills any
        // helper process still holding stdout open after the shell dies.
        command.process_group(0);
    }
    let mut child = command.spawn().ok()?;
    let Some(mut stdout) = child.stdout.take() else {
        kill_process_group(&mut child);
        let _ = child.wait();
        return None;
    };
    let reader = std::thread::spawn(move || {
        let mut buffer = Vec::new();
        let _ = stdout.read_to_end(&mut buffer);
        buffer
    });

    let deadline = Instant::now() + timeout;
    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let stdout = reader.join().unwrap_or_default();
                return Some((status, stdout));
            }
            Ok(None) if Instant::now() >= deadline => {
                kill_process_group(&mut child);
                let _ = child.wait();
                let _ = reader.join();
                return None;
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(10)),
            Err(_) => {
                kill_process_group(&mut child);
                let _ = child.wait();
                let _ = reader.join();
                return None;
            }
        }
    }
}

fn kill_process_group(child: &mut Child) {
    #[cfg(unix)]
    {
        let pid = child.id() as libc::pid_t;
        if pid > 0 {
            // SAFETY: the child was started in its own process group, so the
            // negative pid targets the shell and any descendants it spawned.
            unsafe {
                libc::kill(-pid, libc::SIGKILL);
            }
        }
    }
    // Also kill the direct child in case it moved out of the group or the
    // platform has no process groups.
    let _ = child.kill();
}

fn parse_pactl_sources(text: &str) -> Vec<InputSource> {
    let mut sources = Vec::new();
    let mut name: Option<String> = None;
    let mut description: Option<String> = None;
    let mut monitor = false;

    let finish = |name: &mut Option<String>,
                  description: &mut Option<String>,
                  monitor: &mut bool,
                  sources: &mut Vec<InputSource>| {
        if let Some(name) = name.take() {
            if !*monitor && !name.is_empty() {
                let description = description
                    .take()
                    .filter(|text| !text.is_empty())
                    .unwrap_or_else(|| name.clone());
                sources.push(InputSource { name, description });
            }
        }
        *description = None;
        *monitor = false;
    };

    for line in text.lines() {
        let line = line.trim();
        if line.starts_with("Source #") {
            finish(&mut name, &mut description, &mut monitor, &mut sources);
        } else if let Some(rest) = line.strip_prefix("Name:") {
            name = Some(rest.trim().to_string());
        } else if let Some(rest) = line.strip_prefix("Description:") {
            description = Some(rest.trim().to_string());
        } else if let Some(rest) = line.strip_prefix("Monitor of Sink:") {
            let sink = rest.trim();
            if !sink.is_empty() && sink != "n/a" {
                monitor = true;
            }
        }
    }
    finish(&mut name, &mut description, &mut monitor, &mut sources);
    sources
}

fn recorder_commands(device: &str, flatpak: bool) -> Vec<(&'static str, Vec<String>)> {
    let mut pipewire = Vec::new();
    if !device.is_empty() {
        pipewire.push("--target".to_string());
        pipewire.push(device.to_string());
    }
    pipewire.extend(
        [
            "--format",
            "s16",
            "--rate",
            "48000",
            "--channels",
            "1",
            "--latency",
            "20ms",
            "--raw",
            "-",
        ]
        .iter()
        .map(|value| value.to_string()),
    );

    let mut pulse = Vec::new();
    if !device.is_empty() {
        pulse.push(format!("--device={device}"));
    }
    pulse.extend(
        [
            "--format=s16le",
            "--rate=48000",
            "--channels=1",
            "--latency-msec=20",
            "--raw",
        ]
        .iter()
        .map(|value| value.to_string()),
    );

    let pipewire = ("pw-record", pipewire);
    let parec = ("parec", pulse.clone());
    let parecord = ("parecord", pulse);
    // Flatpak exposes only PulseAudio's socket; pw-record is present in the
    // runtime but cannot connect to a native PipeWire socket from the sandbox.
    if flatpak {
        vec![parec, parecord, pipewire]
    } else {
        vec![pipewire, parec, parecord]
    }
}

fn spawn_recorder(device: &str) -> Result<(Child, &'static str), String> {
    let flatpak = std::env::var_os("FLATPAK_ID").is_some();
    let mut failures = Vec::new();
    for (program, args) in recorder_commands(device, flatpak) {
        let mut child = match Command::new(program)
            .args(&args)
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            Ok(child) => child,
            Err(error) => {
                failures.push(format!("{program}: {error}"));
                continue;
            }
        };
        // A recorder present in the runtime can still exit before opening the
        // stream; give it a moment so the next backend gets a turn.
        std::thread::sleep(Duration::from_millis(80));
        match child.try_wait() {
            Ok(Some(status)) => {
                failures.push(format!("{program}: exited with {status}"));
                continue;
            }
            Ok(None) => return Ok((child, program)),
            Err(error) => {
                let _ = child.kill();
                let _ = child.wait();
                failures.push(format!("{program}: {error}"));
                continue;
            }
        }
    }
    Err(format!(
        "no audio recorder is available ({})",
        failures.join("; ")
    ))
}

/// A running audio capture and the worker thread decoding it.
pub struct StackmatCapture {
    events: async_channel::Receiver<StackmatEvent>,
    stop: Arc<AtomicBool>,
    child: Arc<Mutex<Option<Child>>>,
    reader: Option<JoinHandle<()>>,
}

impl StackmatCapture {
    /// Start recording `device` (empty means the system default source) and
    /// decoding it. Errors here are start-up failures; later failures arrive
    /// as [`StackmatEvent::Error`].
    pub fn start(device: &str) -> Result<Self, String> {
        let (mut child, program) = spawn_recorder(device)?;
        let Some(stdout) = child.stdout.take() else {
            let _ = child.kill();
            let _ = child.wait();
            return Err(format!("{program} did not provide a capture pipe"));
        };

        let (sender, events) = async_channel::unbounded::<StackmatEvent>();
        let stop = Arc::new(AtomicBool::new(false));
        let thread_stop = Arc::clone(&stop);
        let reader = std::thread::Builder::new()
            .name("timer-input".into())
            .spawn(move || read_samples(stdout, sender, thread_stop))
            .map_err(|error| {
                let _ = child.kill();
                let _ = child.wait();
                format!("could not start the timer-input thread: {error}")
            })?;

        Ok(Self {
            events,
            stop,
            child: Arc::new(Mutex::new(Some(child))),
            reader: Some(reader),
        })
    }

    /// The channel of decoded packets and capture errors.
    pub fn events(&self) -> async_channel::Receiver<StackmatEvent> {
        self.events.clone()
    }
}

impl Drop for StackmatCapture {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
        if let Ok(mut guard) = self.child.lock() {
            if let Some(mut child) = guard.take() {
                let _ = child.kill();
                let _ = child.wait();
            }
        }
        if let Some(reader) = self.reader.take() {
            let _ = reader.join();
        }
    }
}

fn read_samples(
    mut stdout: impl Read,
    sender: async_channel::Sender<StackmatEvent>,
    stop: Arc<AtomicBool>,
) {
    let mut decoder = StackmatDecoder::new(SAMPLE_RATE);
    let mut bytes = [0u8; 4096];
    let mut carry: Option<u8> = None;
    let mut samples: Vec<i16> = Vec::with_capacity(2048);

    loop {
        if stop.load(Ordering::SeqCst) {
            break;
        }
        match stdout.read(&mut bytes) {
            Ok(0) => {
                if !stop.load(Ordering::SeqCst) {
                    let _ =
                        sender.send_blocking(StackmatEvent::Error("audio capture ended".into()));
                }
                break;
            }
            Ok(read) => {
                samples.clear();
                let data = &bytes[..read];
                let mut at = 0;
                if let Some(first) = carry.take() {
                    samples.push(i16::from_le_bytes([first, data[0]]));
                    at = 1;
                }
                let mut pairs = data[at..].chunks_exact(2);
                for pair in &mut pairs {
                    samples.push(i16::from_le_bytes([pair[0], pair[1]]));
                }
                if let Some(&leftover) = pairs.remainder().first() {
                    carry = Some(leftover);
                }

                for packet in decoder.push(&samples) {
                    if stop.load(Ordering::SeqCst) {
                        return;
                    }
                    if sender.send_blocking(StackmatEvent::Packet(packet)).is_err() {
                        return; // the UI dropped its receiver
                    }
                }
            }
            Err(error) if error.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(error) => {
                if !stop.load(Ordering::SeqCst) {
                    let _ = sender.send_blocking(StackmatEvent::Error(format!(
                        "audio capture failed: {error}"
                    )));
                }
                break;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_real_sources_and_skips_monitors() {
        let text = "\
Source #6605
\tState: SUSPENDED
\tName: alsa_output.pci-0000_64_00.6.HiFi__Headphones__sink.monitor
\tDescription: Monitor of Headphones
\tMonitor of Sink: alsa_output.pci-0000_64_00.6.HiFi__Headphones__sink
Source #6606
\tState: RUNNING
\tName: alsa_input.pci-0000_64_00.6.HiFi__Mic2__source
\tDescription: Ryzen HD Audio Controller Stereo Microphone
\tMonitor of Sink: n/a
Source #6607
\tName: alsa_input.pci-0000_64_00.6.HiFi__Mic1__source
\tDescription: Ryzen HD Audio Controller Digital Microphone
\tMonitor of Sink: n/a
";
        assert_eq!(
            parse_pactl_sources(text),
            vec![
                InputSource {
                    name: "alsa_input.pci-0000_64_00.6.HiFi__Mic2__source".into(),
                    description: "Ryzen HD Audio Controller Stereo Microphone".into(),
                },
                InputSource {
                    name: "alsa_input.pci-0000_64_00.6.HiFi__Mic1__source".into(),
                    description: "Ryzen HD Audio Controller Digital Microphone".into(),
                },
            ]
        );
    }

    #[test]
    fn falls_back_to_the_source_name_for_a_missing_description() {
        let text = "Source #1\n\tName: alsa_input.foo\n\tMonitor of Sink: n/a\n";
        assert_eq!(
            parse_pactl_sources(text),
            vec![InputSource {
                name: "alsa_input.foo".into(),
                description: "alsa_input.foo".into(),
            }]
        );
    }

    #[test]
    fn recorders_use_the_requested_source_and_mono_48k() {
        let commands = recorder_commands("alsa_input.test", false);
        assert!(commands.iter().any(|(program, args)| {
            *program == "pw-record"
                && args
                    .windows(2)
                    .any(|pair| pair == ["--target", "alsa_input.test"])
                && args.iter().any(|arg| arg == "--raw")
        }));
        assert!(commands.iter().any(|(program, args)| {
            *program == "parec"
                && args.iter().any(|arg| arg == "--device=alsa_input.test")
                && args.iter().any(|arg| arg == "--channels=1")
        }));
        assert_eq!(commands[0].0, "pw-record");
    }

    #[test]
    fn flatpak_prefers_the_pulse_recorders() {
        let commands = recorder_commands("alsa_input.test", true);
        assert_eq!(commands[0].0, "parec");
        assert_eq!(commands[1].0, "parecord");
        assert_eq!(commands[2].0, "pw-record");
    }

    #[cfg(unix)]
    #[test]
    fn a_wedged_query_is_killed_at_the_deadline() {
        let started = Instant::now();
        assert!(
            command_with_timeout("sh", &["-c", "sleep 30; true"], Duration::from_millis(100))
                .is_none()
        );
        assert!(started.elapsed() < Duration::from_secs(5));
    }
}
