# Recorder

| Recording | Timed Notes |
| --- | --- |
| ![A new recording at 0:07 with its waveform](../../pictures/recorder.png) | ![The packing list with Bring the spare battery selected at 0:03](../../pictures/timed-notes.png) |

Records from the microphone, for up to 30 minutes at a time. R or Space starts, and again saves.
B lists the newest 200 recordings, and Enter opens one. There Enter plays, and Z and C jump 5 seconds. Esc while
recording asks before it discards the take.

- **Files:** WAV files in `~/recordings`.
- **Timed Notes** turns speech into text on the device, if you install `whisper-cli` and put the
  model `ggml-base.en.bin`, or the smaller `ggml-tiny.en.bin`, in `~/.local/share/whisper`. It starts after you
  record, and **T** starts it for an older recording. F and X choose a line, to play from there. Neither
  program nor model comes with Qubix, and no real speech has been tried yet.
