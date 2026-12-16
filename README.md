<p align="center">
  <img src="docs/icon.png" width="128" alt="Tinywhisper icon">
</p>

<h1 align="center">Tinywhisper</h1>

<p align="center">
  Dictation for Apple Silicon Macs. Hold a key, speak, let go: the text appears wherever the cursor is.<br>
  On-device, on the CPU alone, and small enough to forget it is running.
</p>

<p align="center">
  <img src="docs/home.png" width="760" alt="Tinywhisper's main window">
</p>

<p align="center">
  <img src="docs/recorder.png" width="560" alt="The recorder growing out of the notch, with the live transcript">
</p>

## Why tiny

A dictation app runs all day, so what it costs while waiting matters more than anything else. Tinywhisper holds no
model in memory and runs no timers while idle; the speech engine is a C library inside the app rather than a
separate process, browser runtime or server.

Idle, measured on the same Mac after 30 s to settle, then over 60 s:

| | Memory | CPU time per minute | Processes |
|---|---:|---:|---:|
| **Tinywhisper 0.1.0** | **11 MB** | **0 s** | **1** |
| Superwhisper 3.1.0 | 157 MB | 1.12 s | 1 |
| Wispr Flow 1.6.1102 | 601 MB | 3.54 s | 13 |

While working, on an M4 Pro with Cohere Transcribe 2 Nano:

| | |
|---|---|
| Memory while dictating | about 55 MB |
| CPU time for a 16 s dictation | 3.6 s with live text, 2.2 s without |
| Release after a pause | the text is already done and pastes at once |
| Release right after the last word | 62–71 ms, or 133–145 ms when the mode rewrites |
| Main window open | 25 MB, 55 MB after visiting every page |
| Recording with the window open | no extra CPU: the animations run in Core Animation |

Memory is the physical footprint reported by `footprint`, summed over every process of the app; CPU time is from
`ps`. Measured on 10 December 2026 on a MacBook Pro with an M4 Pro and macOS 26.7.

## How it works

Speech recognition is [fstt](https://github.com/notborges/fstt), a speech-to-text engine for Apple Silicon in plain
C. It runs int8 models on the CPU, using the M4's SME2 matrix units where they exist and NEON everywhere else, so
there is no GPU or Neural Engine warm-up and nothing to compile on first launch. Models are used in place from a
read-only file mapping: a 444 MB model loads in milliseconds and does not count as app memory, and the handles are
released a minute after the last dictation.

Tinywhisper uses fstt's streaming interface to do the work while the user speaks rather than after:

1. Audio goes into an fstt stream as it is recorded.
2. While speaking, a preview of the text so far runs on one thread, which is what the live text shows.
3. At each pause, the text so far is transcribed on more threads, and, when the mode rewrites, S1-mini rewrites it
   right away.
4. On release, if nothing was said since that pause, both results are reused and the text is pasted at once.
   Otherwise the recording is transcribed once more, with the last preview as a draft so decoding takes fewer passes.
   Recordings past 35 s are cut into pieces that are finished during the dictation, so only the last one is redone.

Dictations up to 10 s run on four threads, where more would cost twice the CPU for a few milliseconds; longer ones
use one thread per performance core, up to eight.

## Features

- **Modes.** Each mode picks a model, a language, clean or verbatim text, live text, and optional rewriting with
  S1-mini. Turn on Format as email in a mode to separate greetings, body text and sign-offs.
  A mode can be tied to apps, so Mail and a code editor can behave differently.
- **Vocabulary.** Names and terms the model should prefer, and replacements applied to every transcript.
- **Paste Last Dictation.** If the cursor was in the wrong place, focus the right field and choose Paste Last
  Dictation from the menu bar. Assign a shortcut in Settings under Keys. File imports are skipped.
  A brief hint appears when macOS reports a missing focus or a non-text control.
- **History.** Browse 20 transcripts at a time or search across every page. Home shows the latest four entries.
  Opening the window after an upgrade or clearing the cache rebuilds counts in the background. The cache stores
  entry IDs, dates, word counts, durations and app identifiers. Text and audio stay in the original history folders.
- **Files.** Audio and video files of any length transcribe 30 s at a time, with the text showing as it goes.
- **Models.** Cohere Transcribe 2 Nano (14 languages), Parakeet TDT 0.6B v3 (25 European
  languages), Parakeet TDT 110M (English) and S1-mini. The Models page downloads a pinned revision from Hugging Face,
  verifies each file and converts the model on your Mac. You can delete a downloaded model or unlink a file you added.

<p align="center">
  <img src="docs/history.png" width="32%" alt="History">
  <img src="docs/modes.png" width="32%" alt="Modes">
  <img src="docs/settings.png" width="32%" alt="Settings">
</p>

## Build

Requires an Apple Silicon Mac with macOS 26 or later and the Xcode command line tools.

```sh
git clone https://github.com/notborges/tinywhisper.git
cd tinywhisper
make install    # fetches fstt, builds build/Tinywhisper.app and copies it to /Applications
```

Download models from the Models page. Tinywhisper stores them in
`~/Library/Application Support/Tinywhisper/Models`.

You can also run `make models` for Cohere Transcribe 2 Nano and S1-mini or choose the models explicitly with
`make models MODELS="cohere-nano parakeet-v3 parakeet-110m s1-mini"`.

On first launch Tinywhisper asks for the microphone and for Accessibility, which it needs to notice the dictation key
and to paste. Builds are signed with the first Apple Development identity in the keychain, so permissions survive
rebuilds; without one the build is signed ad hoc and macOS asks again after each rebuild.

## Tests

With Xcode selected, run `swift test -c release`. The tests use temporary history and model folders and
generated audio. They need no microphone access or model downloads.

## Use

| | |
|---|---|
| Hold **Fn** | record while held, paste on release |
| Tap **Fn** | record hands-free; tap again to finish |
| **⌥ Space** | start or stop a recording |
| **Esc** | cancel a recording |

Both keys can be changed in Settings. If Fn also opens the emoji picker, set “Press 🌐 key to” to “Do Nothing”
in System Settings › Keyboard.

## Layout

```
Sources/
  App/        launch, menus and wiring
  Core/       settings, modes, model files
  Audio/      microphone capture, level spectrum, file decoding, WAV files, sounds
  Engine/     model handles, dictation, file transcription, retranscription, replacements
  Input/      global keys, shortcuts, pasting
  History/    saved transcripts, pagination, search and cached counts
  Install/    model downloads, verification, conversion and deletion
  UI/         menu bar, floating recorder, and the main window with its design system
Tests/        audio, history and model file tests
fstt/         the engine, checked out by make at the commit pinned in the Makefile
```

The always-running parts (keys, microphone, recorder, engine) are AppKit; the main window is SwiftUI and exists
only while open.

## License

MIT. The models have their own licenses: Cohere Transcribe is Apache-2.0, NVIDIA's Parakeet models are CC-BY-4.0,
and S1-mini is Apache-2.0 with an attribution term.
