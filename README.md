# Vox

A native macOS app for transcribing Hebrew audio locally, with the ivrit-ai
whisper-large-v3 model. Everything runs on-device — no audio leaves the Mac.

Vox takes an audio or video file and produces a self-contained HTML page: the
full transcript, synced to a built-in audio player. Click any line to jump to
that moment in the recording. Optionally, a local LLM splits the transcript
into categorized chapters ("points of interest").

## What it does

- **Transcribe** — drag in an audio/video file (mp3, m4a, wav, mp4, mov, …).
  Vox converts it to 16 kHz WAV with `ffmpeg` and runs `whisper-cli`
  (whisper.cpp) with the Hebrew-tuned ivrit model.
- **Categorize (optional)** — sends the transcript to `qwen2.5:14b` running in
  Ollama, which divides it into chapters with Hebrew titles and categories.
- **Output** — writes an HTML file you can open and read anywhere. It has a
  sticky audio player, click-to-seek transcript lines, follow-along
  highlighting, and — when categorized — a sidebar with chapter navigation and
  category filters.

## Requirements

- macOS 14 or later (Apple Silicon)
- [Homebrew](https://brew.sh)
- `whisper-cpp` and `ffmpeg`: `brew install whisper-cpp ffmpeg`
- The ivrit whisper model — Vox can download it for you (Models panel), or:
  put `ggml-model.bin` from
  [ivrit-ai/whisper-large-v3-ggml](https://huggingface.co/ivrit-ai/whisper-large-v3-ggml)
  at `~/whisper-models/ggml-ivrit-large-v3.bin`
- For categorization only: [Ollama](https://ollama.com) + `qwen2.5:14b`
  (Vox can install and pull these from the Models panel)

## Build

The Xcode project is generated from `project.yml` with
[XcodeGen](https://github.com/yonyz/XcodeGen):

```sh
brew install xcodegen
./build.sh          # generates the project, builds Release, installs to ~/Applications
```

Or open it in Xcode to develop:

```sh
xcodegen generate
open Vox.xcodeproj
```

## Usage

1. Open Vox. If the whisper model is missing, open **Models** and download it.
2. Drop an audio file onto the drop zone (or click to browse).
3. Pick a **Save to** folder — Vox remembers it.
4. Optionally tick **Categorize into points of interest**.
5. Hit **Transcribe**. When it finishes, **Open** the HTML.

The audio file is copied next to the HTML so playback works if you move or
share the folder.

## How it works

```
audio file
   │  ffmpeg → 16 kHz mono WAV
   ▼
whisper-cli + ggml-ivrit-large-v3   →  timestamped Hebrew segments (JSON)
   │
   ├─ (optional) Ollama / qwen2.5:14b  →  chapters: {start, title, category}
   ▼
HTMLGenerator   →  synced transcript page
```

Everything is local. The categorization step talks to Ollama on
`localhost:11434`.

## Project layout

| Path | Purpose |
|------|---------|
| `Vox/VoxApp.swift` | App entry point |
| `Vox/ContentView.swift` | Main UI |
| `Vox/TranscriptionEngine.swift` | ffmpeg + whisper-cli pipeline |
| `Vox/CategorizationEngine.swift` | Ollama / qwen2.5 chapter detection |
| `Vox/HTMLGenerator.swift` | Builds the output HTML (flat + categorized) |
| `Vox/ModelManager.swift` | Downloads the whisper model, manages Ollama/Qwen |
| `Vox/Animations.swift` | Custom views and animations |
| `Vox/Theme.swift` | Colors and fonts |
| `Tools/make_icon.swift` | Renders the app icon |
| `project.yml` | XcodeGen project spec |

## Credits

- [ivrit-ai](https://huggingface.co/ivrit-ai) — Hebrew-tuned Whisper model
- [whisper.cpp](https://github.com/ggml-org/whisper.cpp) — inference engine
- [Ollama](https://ollama.com) and [Qwen2.5](https://qwenlm.github.io) — categorization
- Fonts: Anton, Heebo, Instrument Serif (SIL Open Font License)
