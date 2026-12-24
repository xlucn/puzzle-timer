# External timers

Puzzle Timer supports a Stackmat-compatible timer, such as a QiYi timer, through
the audio input.

This feature is available in the Linux builds.

## What you need

- A Stackmat-compatible timer.
- A 3.5 mm cable. If your computer has one combo jack, you need a splitter that
  connects the timer to the microphone port.
- PipeWire or PulseAudio on the desktop.

Do not use a USB audio adapter. These adapters tend to filter and ring the
timer's 1200-baud signal, and the decoder expects a clean line-level signal at
the computer's 3.5 mm input.

## Set up

1. Connect the timer to the microphone port on your computer.
2. Turn on the timer.
3. Open **Preferences → Timer → External timer**.
4. Turn on **Stackmat timer**.
5. Open **Input source** and choose the input the timer is connected to.

Until Stackmat is detected, keyboard, mouse and touch controls work as usual.
The hint under the timer shows **Start on your timer — no inspection** once a
timer is detected.

## Using the external timer

- Start and stop the solve on the timer. Keyboard, mouse and touch start/stop
  are ignored while external timer mode is active.
- If no valid timer is detected for three seconds, the app falls back to keyboard,
  mouse and touch controls and shows **No timer signal — check the timer is on
  and try another input source**. When a timer is connected and the local timer is
  idle or stopped, external timer mode resumes.
- WCA inspection is disabled while external timer mode is active.
- Reset the timer to clear the result and return the app to idle.
- If you change the input source while capturing, the app restarts capture on
  the new source and stays on local controls until the new source sends a
  packet.

## Troubleshooting

If the app shows the **No timer signal** message or returns to keyboard
controls, it has not received a valid packet for three seconds.

- Check that the timer is on and awake. It powers off after ten minutes
  without use.
- Check that the cable and splitter reach the microphone side of the jack.
- Choose another **Input source** in Preferences. On a combo-jack laptop this
  is usually **Stereo Microphone**, not **Digital Microphone**.
- Make sure the selected input is not muted, and that its capture volume is
  not at zero.
- Remove any USB audio adapter between the timer and the computer.

To list the capture sources your desktop offers, run:

```sh
pactl list short sources
```

Use `pactl list sources` to see each source's full description.
