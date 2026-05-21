<div align="center">

# Vox

**Transcribe Hebrew audio locally on your Mac.**

[![Download Vox for macOS](https://img.shields.io/badge/⬇%20Download%20Vox%20for%20macOS-F4B82A?style=for-the-badge&logo=apple&logoColor=0A0A0A&labelColor=0A0A0A)](https://github.com/MotionPeak/vox/releases/latest/download/Vox.dmg)

<sub>macOS 14+ · Apple Silicon · runs entirely on-device</sub>

<img src="docs/screenshot.png" alt="Vox" width="680">

</div>

---

Vox transcribes audio with the **ivrit-ai whisper-large-v3** model, entirely
on-device — no audio is uploaded, no account, no API key. It produces a
self-contained HTML page: the full transcript synced to a built-in audio
player, where clicking any line jumps to that moment in the recording.
Optionally, a local LLM (Gemma 3) splits the transcript into categorized
chapters — "points of interest".

## Download

### [⬇ Download Vox 1.0](https://github.com/MotionPeak/vox/releases/latest/download/Vox.dmg) &nbsp;·&nbsp; `.dmg`, ~2 MB

1. Open the DMG and drag **Vox** into your Applications folder.
2. Install the tools Vox drives: `brew install whisper-cpp ffmpeg`
3. First launch: right-click Vox → **Open** (the app isn't code-signed).
4. Open the **Models** panel inside Vox and download the transcription
   model (~3 GB). One-time setup.

That's it — drop in an audio file and transcribe.

## What it does

- **Transcribe** — drag in an audio or video file (mp3, m4a, wav, mp4,
  mov, …). Vox converts it with `ffmpeg` and runs `whisper-cli` (whisper.cpp)
  with the Hebrew-tuned ivrit model.
- **Categorize** *(optional)* — sends the transcript to `gemma3:12b` running
  in Ollama, which divides it into chapters with Hebrew titles and categories.
- **Output** — a self-contained HTML page with a sticky audio player,
  click-to-seek transcript lines, follow-along highlighting, and — when
  categorized — a sidebar with chapter navigation and category filters.

Everything runs locally. Nothing leaves your Mac.

## Requirements

- macOS 14 or later, Apple Silicon
- [Homebrew](https://brew.sh)
- `whisper-cpp` and `ffmpeg` — `brew install whisper-cpp ffmpeg`
- Models download from inside the app (the **Models** panel). For the
  optional categorization, that panel also installs [Ollama](https://ollama.com)
  and pulls Gemma 3.

## How it works

```
audio file
   │  ffmpeg → 16 kHz mono WAV
   ▼
whisper-cli + ggml-ivrit-large-v3   →  timestamped Hebrew segments
   │
   ├─ (optional) Ollama / gemma3:12b  →  chapters: {start, title, category}
   ▼
HTMLGenerator   →  synced transcript page
```

The categorization step talks to Ollama on `localhost:11434`. The transcribed
audio is copied next to the HTML so playback still works if you move or share
the folder.

## Build from source

The Xcode project is generated from `project.yml` with
[XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
brew install xcodegen
./build.sh          # generate project, build Release, install to ~/Applications
```

Or develop in Xcode:

```sh
xcodegen generate && open Vox.xcodeproj
```

## Project layout

| Path | Purpose |
|------|---------|
| `Vox/VoxApp.swift` | App entry point |
| `Vox/ContentView.swift` | Main UI |
| `Vox/TranscriptionEngine.swift` | ffmpeg + whisper-cli pipeline |
| `Vox/CategorizationEngine.swift` | Ollama / Gemma 3 chapter detection |
| `Vox/HTMLGenerator.swift` | Builds the output HTML (flat + categorized) |
| `Vox/ModelManager.swift` | Model downloads, Ollama management |
| `Vox/Animations.swift` | Custom views and animations |
| `Vox/Theme.swift` | Colors and fonts |
| `Tools/make_icon.swift` | Renders the app icon |
| `project.yml` | XcodeGen project spec |

## Credits

- [ivrit-ai](https://huggingface.co/ivrit-ai) — Hebrew-tuned Whisper model
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) — inference engine
- [Ollama](https://ollama.com) and [Gemma 3](https://ai.google.dev/gemma) — categorization
- Fonts: Anton, Heebo, Instrument Serif (SIL Open Font License)
