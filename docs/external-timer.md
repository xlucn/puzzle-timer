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

The hint under the timer should say **Start on your timer — no inspection**
once Stackmat is detected.

## Using the external timer

- Start and stop the solve on the timer. Keyboard, mouse and touch start/stop
  are ignored while external timer mode is on.
- WCA inspection is disabled.
- Reset the timer to clear the result and return the app to idle.
- If you change the input source while capturing, the app restarts capture on
  the new source.

## Troubleshooting

If the hint shows **No timer signal — check the timer is on and try another
input source**, the app has not received a valid packet for three seconds.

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
