//! Stackmat timer protocol and audio-line decoder.
//!
//! Pure Rust: no audio device, files, threads or clock. A Stackmat-compatible
//! timer (for example a QiYi timer in its Stackmat output mode) sends 1200
//! baud, 8N1 serial over its 3.5 mm output. The physical line idles low and a
//! logical `1` is low, so each byte starts with a physical high start bit,
//! carries eight data bits LSB-first, and ends with a physical low stop bit.
//!
//! A packet is ten ASCII bytes at roughly 104.8 ms intervals:
//!
//! ```text
//! [status][M][S][S][C][C][C][checksum]\n\r
//! ```
//!
//! `status` is `' '` while the timer is running and `'I'` while it is stopped
//! or idle. The six digits give minutes, seconds and milliseconds; the
//! checksum is `(sum of the six digit bytes + 32) & 0x7f`.
//!
//! [`StackmatDecoder`] takes mono 16-bit PCM samples at a known sample rate
//! (48 kHz for the app's capture) and finds the packets. It tracks the
//! raised/lowered rails over a short window, applies a hysteresis threshold,
//! then samples each UART bit at its centre. Silence and noise are ignored.

use std::collections::VecDeque;

/// Capture rate used by the platform audio backend.
pub const SAMPLE_RATE: u32 = 48_000;
/// The serial rate the timers transmit at.
pub const BIT_RATE: u32 = 1_200;
/// Ten bytes per packet: status, six time digits, checksum, LF, CR.
pub const PACKET_LEN: usize = 10;

/// At least this many counts between the two signal rails for a block to be
/// treated as a timer signal rather than silence or microphone noise.
const MIN_SWING: f32 = 1_500.0;
/// The threshold sits this far from the midpoint, on either side, so small
/// noise around the midpoint does not produce edges.
const HYSTERESIS: f32 = 0.35;
/// The rail window used to estimate the current signal level (250 ms).
const WINDOW_SECONDS: f64 = 0.25;
/// Samples are classified in short blocks (10 ms).
const BLOCK_SECONDS: f64 = 0.01;
/// A run of physical low at least this many bit times before a rising edge
/// marks a new packet. Inside a packet a stop bit gives only one bit time of
/// low; between packets the timer idles low for about 25 bit times. Clearing
/// the byte queue at that boundary keeps a noise spike in the gap from
/// shifting the next packet out of alignment.
const PACKET_GAP_BITS: f64 = 8.0;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StackmatStatus {
    /// `'I'`: stopped or idle; `time_ms` is the held final time, or zero after
    /// a reset.
    Idle,
    /// `' '`: the timer is running and `time_ms` is its displayed elapsed time.
    Running,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct StackmatPacket {
    pub status: StackmatStatus,
    pub time_ms: f64,
}

impl StackmatPacket {
    /// Validate one complete ten-byte packet.
    pub fn parse(bytes: &[u8; PACKET_LEN]) -> Option<Self> {
        if bytes[8] != b'\n' || bytes[9] != b'\r' {
            return None;
        }
        let status = match bytes[0] {
            b' ' => StackmatStatus::Running,
            b'I' => StackmatStatus::Idle,
            _ => return None,
        };
        let digits = &bytes[1..7];
        if !digits.iter().all(u8::is_ascii_digit) {
            return None;
        }
        let checksum = (digits.iter().map(|&byte| u32::from(byte)).sum::<u32>() + 32) & 0x7f;
        if u32::from(bytes[7]) != checksum {
            return None;
        }

        let digits = |index: usize| f64::from(digits[index] - b'0');
        let minutes = digits(0);
        let seconds = digits(1) * 10.0 + digits(2);
        let millis = digits(3) * 100.0 + digits(4) * 10.0 + digits(5);
        if seconds >= 60.0 || millis >= 1_000.0 {
            return None;
        }
        Some(Self {
            status,
            time_ms: minutes * 60_000.0 + seconds * 1_000.0 + millis,
        })
    }
}

struct Receive {
    /// Centre of the next bit to sample, in global sample units.
    next_center: f64,
    /// 0 = start, 1..=8 = data bits, 9 = stop.
    bit: u8,
    value: u8,
}

/// Streaming decoder from mono 16-bit PCM samples to Stackmat packets.
pub struct StackmatDecoder {
    samples_per_bit: f64,
    block: usize,
    window: usize,
    pending: Vec<i16>,
    /// Monotonic queues over the current `window`, kept as (sample index,
    /// value), so the rail estimate updates in O(1) amortised per sample
    /// instead of rescanning the whole 250 ms window every block.
    min_queue: VecDeque<(u64, i16)>,
    max_queue: VecDeque<(u64, i16)>,
    processed: u64,
    level: bool,
    low_run: u64,
    packet_gap: u64,
    receive: Option<Receive>,
    bytes: VecDeque<u8>,
}

impl StackmatDecoder {
    /// Build a decoder for `sample_rate`; [`SAMPLE_RATE`] is what the app uses.
    pub fn new(sample_rate: u32) -> Self {
        let rate = sample_rate.max(1);
        Self {
            samples_per_bit: f64::from(rate) / f64::from(BIT_RATE),
            block: ((f64::from(rate) * BLOCK_SECONDS) as usize).max(1),
            window: ((f64::from(rate) * WINDOW_SECONDS) as usize).max(1),
            pending: Vec::new(),
            min_queue: VecDeque::new(),
            max_queue: VecDeque::new(),
            processed: 0,
            level: false,
            low_run: 0,
            packet_gap: (((f64::from(rate) / f64::from(BIT_RATE)) * PACKET_GAP_BITS) as u64).max(1),
            receive: None,
            bytes: VecDeque::new(),
        }
    }

    /// Feed samples; complete blocks are decoded and every packet found is
    /// returned in order. A short remainder stays buffered for the next call.
    pub fn push(&mut self, samples: &[i16]) -> Vec<StackmatPacket> {
        let mut packets = Vec::new();
        let mut pending = std::mem::take(&mut self.pending);
        pending.extend_from_slice(samples);
        let mut consumed = 0;
        while pending.len() - consumed >= self.block {
            let end = consumed + self.block;
            self.process_block(&pending[consumed..end], &mut packets);
            consumed = end;
        }
        if consumed > 0 {
            pending.drain(..consumed);
        }
        self.pending = pending;
        packets
    }

    /// Process the buffered remainder. Used at end of input/tests; the live
    /// stream does not need it because the next read supplies more samples.
    pub fn flush(&mut self) -> Vec<StackmatPacket> {
        let mut packets = Vec::new();
        if self.pending.is_empty() {
            return packets;
        }
        let block = std::mem::take(&mut self.pending);
        self.process_block(&block, &mut packets);
        packets
    }

    fn process_block(&mut self, block: &[i16], packets: &mut Vec<StackmatPacket>) {
        let start = self.processed;
        let end = start + block.len() as u64;
        for (offset, &sample) in block.iter().enumerate() {
            let index = start + offset as u64;
            while self
                .min_queue
                .back()
                .is_some_and(|&(_, value)| value >= sample)
            {
                self.min_queue.pop_back();
            }
            self.min_queue.push_back((index, sample));
            while self
                .max_queue
                .back()
                .is_some_and(|&(_, value)| value <= sample)
            {
                self.max_queue.pop_back();
            }
            self.max_queue.push_back((index, sample));
        }
        let cutoff = end.saturating_sub(self.window as u64);
        while self
            .min_queue
            .front()
            .is_some_and(|&(index, _)| index < cutoff)
        {
            self.min_queue.pop_front();
        }
        while self
            .max_queue
            .front()
            .is_some_and(|&(index, _)| index < cutoff)
        {
            self.max_queue.pop_front();
        }
        let min = self.min_queue.front().map_or(i16::MAX, |&(_, value)| value);
        let max = self.max_queue.front().map_or(i16::MIN, |&(_, value)| value);
        let swing = f32::from(max) - f32::from(min);
        if swing < MIN_SWING {
            // No usable signal: the line is treated as physically low. A
            // partial byte cannot survive the gap.
            self.level = false;
            self.low_run += block.len() as u64;
            self.receive = None;
            self.processed += block.len() as u64;
            return;
        }

        let mid = (f32::from(min) + f32::from(max)) / 2.0;
        let margin = (swing / 2.0 * HYSTERESIS).max(1.0);
        let high = mid + margin;
        let low = mid - margin;

        for &sample in block {
            let now = f32::from(sample);
            let was = self.level;
            if self.level {
                if now < low {
                    self.level = false;
                }
            } else if now > high {
                self.level = true;
            }

            let gap = if !was && self.level { self.low_run } else { 0 };
            if self.level {
                self.low_run = 0;
            } else {
                self.low_run += 1;
            }

            let position = self.processed;
            if !was && self.level && gap >= self.packet_gap {
                // The idle low between packets is the one place old noise
                // bytes cannot be part of the packet that starts now.
                self.bytes.clear();
                self.receive = None;
            }
            if !was && self.level && self.receive.is_none() {
                // Physical low -> high is the start bit.
                self.receive = Some(Receive {
                    next_center: position as f64 + self.samples_per_bit * 0.5,
                    bit: 0,
                    value: 0,
                });
            }

            if let Some(mut receive) = self.receive.take() {
                if position as f64 >= receive.next_center {
                    match receive.bit {
                        0 => {
                            // Start bit must still be physically high.
                            if self.level {
                                receive.bit = 1;
                                receive.next_center += self.samples_per_bit;
                                self.receive = Some(receive);
                            }
                        }
                        1..=8 => {
                            // Physical low is a logical 1; high is a logical 0.
                            if !self.level {
                                receive.value |= 1 << (receive.bit - 1);
                            }
                            receive.bit += 1;
                            receive.next_center += self.samples_per_bit;
                            self.receive = Some(receive);
                        }
                        9 => {
                            // Stop bit must be physically low.
                            if !self.level {
                                self.push_byte(receive.value, packets);
                            }
                        }
                        _ => {}
                    }
                } else {
                    self.receive = Some(receive);
                }
            }
            self.processed += 1;
        }
    }

    fn push_byte(&mut self, byte: u8, packets: &mut Vec<StackmatPacket>) {
        self.bytes.push_back(byte);
        if self.bytes.len() < PACKET_LEN {
            return;
        }
        let mut window = [0u8; PACKET_LEN];
        for (slot, value) in window.iter_mut().zip(self.bytes.iter()) {
            *slot = *value;
        }
        if let Some(packet) = StackmatPacket::parse(&window) {
            packets.push(packet);
            self.bytes.clear();
        } else {
            self.bytes.pop_front();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn encode_packet(bytes: &[u8; PACKET_LEN], sample_rate: u32) -> Vec<i16> {
        let bit = sample_rate / BIT_RATE; // exact for 4.8k, 12k, 48k
        let amplitude = 12_000i16;
        let mut samples = Vec::new();
        let push = |high: bool, samples: &mut Vec<i16>| {
            let value = if high { amplitude } else { -amplitude };
            samples.extend(std::iter::repeat_n(value, bit as usize));
        };

        // A generous idle-low gap before the packet.
        samples.extend(std::iter::repeat_n(-amplitude, (bit * 20) as usize));
        for &byte in bytes {
            push(true, &mut samples); // start bit = physical high
            for data in 0..8 {
                let one = (byte >> data) & 1 == 1;
                push(!one, &mut samples); // logical 1 = physical low
            }
            push(false, &mut samples); // stop bit = physical low
        }
        samples.extend(std::iter::repeat_n(-amplitude, (bit * 20) as usize));
        samples
    }

    #[test]
    fn parses_a_valid_idle_and_running_packet() {
        assert_eq!(
            StackmatPacket::parse(b"I000000@\n\r"),
            Some(StackmatPacket {
                status: StackmatStatus::Idle,
                time_ms: 0.0,
            })
        );
        assert_eq!(
            StackmatPacket::parse(b"I142858\\\n\r"),
            Some(StackmatPacket {
                status: StackmatStatus::Idle,
                time_ms: 102_858.0,
            })
        );
        assert_eq!(
            StackmatPacket::parse(b" 052745W\n\r"),
            Some(StackmatPacket {
                status: StackmatStatus::Running,
                time_ms: 52_745.0,
            })
        );
    }

    #[test]
    fn rejects_bad_checksums_frame_bytes_and_ranges() {
        assert_eq!(StackmatPacket::parse(b"I000000A\n\r"), None);
        assert_eq!(StackmatPacket::parse(b"I0000X0@\n\r"), None);
        assert_eq!(StackmatPacket::parse(b"X000000@\n\r"), None);
        assert_eq!(StackmatPacket::parse(b"I000000@\n\n"), None);
        // 61 seconds is not a time the timer displays.
        let digits = b"061000";
        let checksum = (digits.iter().map(|&b| u32::from(b)).sum::<u32>() + 32) & 0x7f;
        let mut bad = [b'I', 0, 0, 0, 0, 0, 0, 0, b'\n', b'\r'];
        bad[1..7].copy_from_slice(digits);
        bad[7] = checksum as u8;
        assert_eq!(StackmatPacket::parse(&bad), None);
    }

    #[test]
    fn decodes_packets_from_pcm_with_the_observed_wire_polarity() {
        let rate = 4_800;
        let mut decoder = StackmatDecoder::new(rate);
        let mut samples = encode_packet(b"I000000@\n\r", rate);
        samples.extend(encode_packet(b" 002931O\n\r", rate));
        samples.extend(encode_packet(b" 000198R\n\r", rate));
        let mut packets = decoder.push(&samples);
        packets.extend(decoder.flush());
        assert_eq!(
            packets,
            vec![
                StackmatPacket {
                    status: StackmatStatus::Idle,
                    time_ms: 0.0,
                },
                StackmatPacket {
                    status: StackmatStatus::Running,
                    time_ms: 2_931.0,
                },
                StackmatPacket {
                    status: StackmatStatus::Running,
                    time_ms: 198.0,
                },
            ]
        );
    }

    #[test]
    fn decodes_across_arbitrary_sample_chunk_boundaries() {
        let rate = 4_800;
        let mut decoder = StackmatDecoder::new(rate);
        let mut samples = encode_packet(b"I004319Q\n\r", rate);
        samples.extend(encode_packet(b"I000000@\n\r", rate));
        let mut packets = Vec::new();
        for chunk in samples.chunks(37) {
            packets.extend(decoder.push(chunk));
        }
        packets.extend(decoder.flush());
        assert_eq!(packets.len(), 2);
        assert_eq!(packets[0].time_ms, 4_319.0);
        assert_eq!(packets[1].time_ms, 0.0);
    }

    #[test]
    fn tolerates_dc_offset_clipping_and_noise() {
        let rate = 4_800;
        let mut decoder = StackmatDecoder::new(rate);
        let mut samples = encode_packet(b" 010204G\n\r", rate);
        for (index, sample) in samples.iter_mut().enumerate() {
            let clipped = (*sample as f32 * 2.5 + 2_500.0).clamp(-6_000.0, 6_000.0);
            // Deterministic small noise, well inside the hysteresis band.
            let noise = ((index * 37) % 11) as f32 * 100.0 - 500.0;
            *sample = (clipped + noise) as i16;
        }
        let mut packets = decoder.push(&samples);
        packets.extend(decoder.flush());
        assert_eq!(
            packets,
            vec![StackmatPacket {
                status: StackmatStatus::Running,
                time_ms: 10_204.0,
            }]
        );
    }

    #[test]
    fn silence_and_noise_do_not_produce_packets() {
        let rate = 4_800;
        let mut decoder = StackmatDecoder::new(rate);
        let silence = vec![0i16; rate as usize * 2];
        assert!(decoder.push(&silence).is_empty());
        let noise: Vec<i16> = (0..rate as usize * 2)
            .map(|index| (((index * 73) % 401) as i16 - 200) * 3)
            .collect();
        assert!(decoder.push(&noise).is_empty());
        assert!(decoder.flush().is_empty());
    }
}
