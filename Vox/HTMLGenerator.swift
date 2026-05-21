import Foundation

enum HTMLGenerator {

    /// Colors assigned, in order, to the categories the LLM produces.
    static let palette = ["#3b82f6", "#f59e0b", "#ef4444", "#10b981",
                          "#8b5cf6", "#6b7280", "#ec4899", "#14b8a6"]

    /// Builds the output HTML. If `chapters` is empty, produces the flat layout;
    /// otherwise the full shimua-style categorized layout with a sidebar.
    static func build(segments: [WhisperSegment],
                      chapters: [Chapter],
                      title: String,
                      audioRelativePath: String) -> String {
        let body = chapters.isEmpty
            ? flatBody(segments: segments)
            : categorizedBody(segments: segments, chapters: chapters)
        return shell
            .replacingOccurrences(of: "{{TITLE}}", with: escape(title))
            .replacingOccurrences(of: "{{AUDIO_SRC}}", with: escape(audioRelativePath))
            .replacingOccurrences(of: "{{BODY}}", with: body)
    }

    // MARK: - Flat body

    private static func flatBody(segments: [WhisperSegment]) -> String {
        var segs = ""
        for (i, seg) in segments.enumerated() {
            guard let line = segmentHTML(seg, key: i == 0) else { continue }
            segs += line
        }
        return """
        <main class="transcript-col transcript-col--flat">
          <div class="transcript-intro">
            <strong>על התמלול.</strong> תמלול אוטומטי שנוצר באמצעות Vox \
        (ivrit-ai whisper-large-v3, מקומי על המק).
            <br><br>
            <strong>איך להשתמש.</strong> לחץ על כל קטע טקסט כדי לקפוץ לאותה נקודה בהקלטה. \
        הקטע המתנגן כרגע מודגש בצהוב.
          </div>

        \(segs)
        </main>
        """
    }

    // MARK: - Categorized body

    private static func categorizedBody(segments: [WhisperSegment], chapters: [Chapter]) -> String {
        // Assign a color + id to each distinct category, in first-seen order.
        var catColor: [String: String] = [:]
        var catID: [String: String] = [:]
        var orderedCats: [String] = []
        for ch in chapters where catColor[ch.category] == nil {
            let idx = orderedCats.count
            catColor[ch.category] = palette[idx % palette.count]
            catID[ch.category] = "cat\(idx)"
            orderedCats.append(ch.category)
        }

        // Bucket segments into chapters by start time.
        var buckets: [[WhisperSegment]] = Array(repeating: [], count: chapters.count)
        for seg in segments {
            let s = Double(seg.offsets.from) / 1000.0
            var ci = 0
            for (i, ch) in chapters.enumerated() {
                if s >= ch.start - 0.05 { ci = i } else { break }
            }
            buckets[ci].append(seg)
        }

        // Sidebar: filter buttons.
        var filters = #"<button class="filter-btn active" data-cat="all">הכל</button>"#
        for cat in orderedCats {
            let color = catColor[cat] ?? "#6b7280"
            filters += "\n      <button class=\"filter-btn\" data-cat=\"\(catID[cat] ?? "")\" "
            filters += "style=\"--cat:\(color)\">\(escape(cat))</button>"
        }

        // Sidebar: chapter list.
        var nav = ""
        for (i, ch) in chapters.enumerated() {
            let color = catColor[ch.category] ?? "#6b7280"
            nav += """
              <button class="chapter" data-t="\(Int(ch.start))" data-cat="\(catID[ch.category] ?? "")" style="--cat:\(color)">
                <span class="ch-time">\(formatTimestamp(ch.start))</span>
                <span class="ch-label" style="background:\(color)">\(escape(ch.category))</span>
                <span class="ch-title">\(escape(ch.title))</span>
              </button>

            """
        }

        // Legend.
        var legend = ""
        for cat in orderedCats {
            let color = catColor[cat] ?? "#6b7280"
            legend += "<span class=\"legend-item\"><span class=\"legend-dot\" "
            legend += "style=\"background:\(color)\"></span>\(escape(cat))</span>\n        "
        }

        // Transcript: chapter blocks.
        var blocks = ""
        for (i, ch) in chapters.enumerated() {
            let color = catColor[ch.category] ?? "#6b7280"
            var segs = ""
            for (j, seg) in buckets[i].enumerated() {
                if let line = segmentHTML(seg, key: j == 0) { segs += line }
            }
            blocks += """
            <div class="chapter-block" id="ch-\(i)" data-cat="\(catID[ch.category] ?? "")" style="--cat:\(color)">
              <h2 class="chapter-header">
                <span class="ch-num">\(String(format: "%02d", i + 1))</span>
                <span class="ch-time-h" data-t="\(Int(ch.start))">\(formatTimestamp(ch.start))</span>
                <span class="ch-cat-h" style="background:\(color)">\(escape(ch.category))</span>
                <span class="ch-title-h">\(escape(ch.title))</span>
              </h2>
            \(segs)</div>

            """
        }

        return """
        <div class="layout">
          <aside class="nav-col">
            <h3>נקודות עניין</h3>
            <div class="filter-bar" id="filters">
              \(filters)
            </div>
        \(nav)  </aside>

          <main class="transcript-col">
            <div class="transcript-intro">
              <strong>על התמלול.</strong> תמלול אוטומטי (ivrit-ai whisper-large-v3) \
        שחולק לנקודות עניין באמצעות מודל qwen2.5 — הכל מקומי על המק.
              <br><br>
              <strong>איך להשתמש.</strong> לחץ על קטע טקסט כדי לקפוץ אליו בהקלטה. \
        בעמודת הניווט אפשר לסנן לפי קטגוריה ולקפוץ ישירות לפרק.
              <div class="legend">
                \(legend)
              </div>
            </div>

        \(blocks)  </main>
        </div>
        """
    }

    // MARK: - Shared helpers

    private static func segmentHTML(_ seg: WhisperSegment, key: Bool) -> String? {
        let start = Double(seg.offsets.from) / 1000.0
        let end   = Double(seg.offsets.to) / 1000.0
        let text  = seg.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        let cls = key ? "segment key-segment" : "segment"
        return "  <p class=\"\(cls)\" data-start=\"\(formatNumber(start))\" data-end=\"\(formatNumber(end))\">"
            + "<span class=\"ts\">\(formatTimestamp(start))</span> \(escape(text))</p>\n"
    }

    private static func formatTimestamp(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        let m = (s % 3600) / 60
        let h = s / 3600
        let ss = s % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, ss) }
        return String(format: "%02d:%02d", m, ss)
    }

    private static func formatNumber(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
         .replacingOccurrences(of: "'", with: "&#x27;")
    }

    // MARK: - HTML shell

    private static let shell: String = """
<!DOCTYPE html>
<html lang="he" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex,nofollow,noarchive,nosnippet">
<title>{{TITLE}} · Vox</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=Anton&family=Instrument+Serif:ital@0;1&family=Space+Grotesk:wght@400;500;600;700&family=Heebo:wght@400;500;600;700;800&display=swap" rel="stylesheet">
<style>
  :root {
    --peak-yellow: #F4B82A; --peak-yellow-warm: #F2A516; --peak-yellow-soft: #FFF1C2;
    --peak-black: #0A0A0A; --peak-ink: #161616;
    --peak-grey: #6b6a64; --peak-grey-soft: #a8a59c;
    --peak-line: #e2decf; --peak-cream: #F4EFE2; --peak-cream-dark: #ECE5D2; --peak-white: #ffffff;
    --ease: cubic-bezier(0.2, 0.8, 0.2, 1);
    --ease-out-expo: cubic-bezier(0.16, 1, 0.3, 1);
    --chrome-h: 58px; --player-h: 108px;
  }
  * { box-sizing: border-box; }
  html, body { margin: 0; padding: 0; }
  body {
    background: var(--peak-cream); color: var(--peak-ink);
    font-family: 'Heebo', 'Space Grotesk', -apple-system, BlinkMacSystemFont, 'SF Pro Hebrew', 'Arial Hebrew', sans-serif;
    font-size: 16px; line-height: 1.65; padding-bottom: 120px;
    -webkit-font-smoothing: antialiased; -moz-osx-font-smoothing: grayscale;
  }
  a { color: inherit; text-decoration: none; }

  .mp-chrome {
    position: sticky; top: 0; z-index: 101; height: var(--chrome-h);
    background: rgba(244, 239, 226, 0.92);
    backdrop-filter: saturate(160%) blur(12px); -webkit-backdrop-filter: saturate(160%) blur(12px);
    border-bottom: 1px solid var(--peak-line);
    display: flex; align-items: center; justify-content: space-between; padding: 0 28px;
  }
  .mp-chrome__brand {
    display: inline-flex; align-items: center; gap: 10px;
    font-family: 'Anton', sans-serif; text-transform: uppercase; letter-spacing: 0.12em;
    font-size: 1.15rem; color: var(--peak-black);
  }
  .mp-chrome__brand .vox-icon {
    display: block; width: 28px; height: 28px;
    border-radius: 6px;
    box-shadow: 0 1px 3px rgba(10,10,10,0.08);
    flex-shrink: 0;
  }
  .mp-chrome__brand .vox-dot {
    color: var(--peak-yellow); margin-inline-start: -4px;
  }
  .mp-chrome__back {
    font-family: 'Anton', sans-serif; text-transform: uppercase; letter-spacing: 0.18em;
    font-size: 0.74rem; color: var(--peak-grey);
  }

  .player-bar {
    position: sticky; top: var(--chrome-h); z-index: 100;
    background: rgba(236, 229, 210, 0.92);
    backdrop-filter: saturate(160%) blur(12px); -webkit-backdrop-filter: saturate(160%) blur(12px);
    border-bottom: 1px solid var(--peak-line); padding: 18px 28px 20px;
  }
  .player-bar h1 {
    margin: 0 0 10px 0; font-size: 13px; font-weight: 500;
    color: var(--peak-grey); letter-spacing: 0.02em;
  }
  .player-bar .title-main {
    color: var(--peak-black); font-family: 'Anton', sans-serif;
    text-transform: uppercase; letter-spacing: 0.06em;
    font-size: 1rem; font-weight: 400;
  }
  audio { display: none; }

  .mp-audio {
    display: flex; align-items: center; gap: 10px; margin-top: 10px; padding: 10px 14px;
    background: var(--peak-white); border: 1px solid var(--peak-line);
    border-radius: 999px; box-shadow: 0 2px 12px rgba(10,10,10,0.04);
  }
  .mp-audio__btn {
    display: inline-flex; align-items: center; justify-content: center;
    background: transparent; border: 0; cursor: pointer; color: var(--peak-ink);
    flex-shrink: 0; position: relative; font-family: 'Anton', sans-serif;
    transition: color 180ms var(--ease), background 200ms var(--ease), transform 220ms var(--ease-out-expo);
  }
  .mp-audio__btn:hover { color: var(--peak-black); }
  .mp-audio__skip { width: 42px; height: 42px; border-radius: 50%; color: var(--peak-ink); }
  .mp-audio__skip:hover { background: var(--peak-yellow-soft); }
  .mp-audio__skip:active { transform: scale(0.94); }
  .mp-audio__skip svg {
    position: absolute; inset: 0; margin: auto;
    width: 100%; height: 100%; padding: 9px; pointer-events: none;
  }
  .mp-audio__skip .num {
    position: absolute; inset: 0; display: flex; align-items: center; justify-content: center;
    font-family: 'Anton', sans-serif; font-size: 0.66rem;
    pointer-events: none; padding-top: 3px;
  }
  .mp-audio__play {
    width: 48px; height: 48px; background: var(--peak-yellow);
    border-radius: 50%; margin: 0 2px; color: var(--peak-black);
    box-shadow: 0 6px 18px rgba(244,184,42,0.4);
  }
  .mp-audio__play:hover { background: var(--peak-yellow-warm); transform: scale(1.05); }
  .mp-audio__play:active { transform: scale(0.96); }
  .mp-audio__play svg { width: 18px; height: 18px; fill: var(--peak-black); }
  .mp-audio__play .icon-pause { display: none; }
  .mp-audio__play[data-state="playing"] .icon-play { display: none; }
  .mp-audio__play[data-state="playing"] .icon-pause { display: block; }

  .mp-audio__bar-wrap { flex: 1; display: flex; align-items: center; min-width: 120px; padding: 0 10px; }
  .mp-audio__bar {
    -webkit-appearance: none; appearance: none; width: 100%; height: 5px;
    background: linear-gradient(to right,
      var(--peak-yellow) 0%, var(--peak-yellow) var(--progress, 0%),
      var(--peak-line) var(--progress, 0%), var(--peak-line) 100%);
    border-radius: 999px; cursor: pointer; outline: none; margin: 0;
  }
  .mp-audio__bar::-webkit-slider-thumb {
    -webkit-appearance: none; width: 14px; height: 14px; border-radius: 50%;
    background: var(--peak-yellow); border: 2px solid var(--peak-white); cursor: pointer;
    box-shadow: 0 2px 8px rgba(244,184,42,0.6);
  }

  .mp-audio__time {
    display: inline-flex; align-items: center; gap: 6px;
    font-family: 'Anton', sans-serif; font-size: 0.82rem; letter-spacing: 0.10em;
    color: var(--peak-grey); flex-shrink: 0; font-variant-numeric: tabular-nums;
  }
  .mp-audio__time .now { color: var(--peak-black); }
  .mp-audio__time .sep { opacity: 0.5; }

  .mp-audio__speed {
    padding: 8px 12px; border-radius: 999px; font-family: 'Anton', sans-serif;
    font-size: 0.78rem; letter-spacing: 0.08em; color: var(--peak-ink);
    background: transparent; flex-shrink: 0; min-width: 52px; cursor: pointer;
  }
  .mp-audio__speed:hover { background: var(--peak-yellow-soft); }

  .file-picker {
    display: flex; gap: 10px; align-items: center;
    background: var(--peak-white); border: 1px solid var(--peak-line);
    padding: 10px 14px; border-radius: 8px; margin-top: 10px;
    font-size: 13px; color: var(--peak-grey);
  }
  .file-picker input[type=file] { color: var(--peak-ink); font-size: 13px; }
  .file-picker.hidden { display: none; }

  /* Layout */
  .layout { display: grid; grid-template-columns: 340px 1fr; gap: 0; min-height: calc(100vh - 200px); }
  @media (max-width: 900px) { .layout { grid-template-columns: 1fr; } }

  .nav-col {
    border-inline-start: 1px solid var(--peak-line);
    background: rgba(236, 229, 210, 0.35);
    padding: 26px 18px;
    position: sticky;
    top: calc(var(--chrome-h) + var(--player-h));
    align-self: start;
    max-height: calc(100vh - var(--chrome-h) - var(--player-h));
    overflow-y: auto;
  }
  @media (max-width: 900px) {
    .nav-col { position: relative; top: 0; max-height: none; border: none; background: transparent; }
  }
  .nav-col h3 {
    margin: 0 0 18px 0; font-family: 'Anton', sans-serif; font-size: 13px;
    text-transform: uppercase; letter-spacing: 0.20em; color: var(--peak-grey); font-weight: 400;
  }
  .filter-bar { display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 18px; }
  .filter-btn {
    background: transparent; color: var(--peak-grey);
    border: 1px solid var(--peak-line); padding: 6px 12px; border-radius: 999px;
    font-family: inherit; font-size: 12px; cursor: pointer; transition: all 200ms var(--ease);
  }
  .filter-btn:hover { border-color: var(--peak-black); color: var(--peak-black); }
  .filter-btn.active { background: var(--peak-black); color: var(--peak-yellow); border-color: var(--peak-black); }

  .chapter {
    display: block; width: 100%; text-align: start; background: transparent;
    border: 0; padding: 10px 12px; cursor: pointer; color: var(--peak-ink);
    border-inline-start: 3px solid transparent; border-radius: 4px; margin-bottom: 2px;
    transition: all 200ms var(--ease); font-family: inherit;
  }
  .chapter:hover { background: rgba(255,255,255,0.6); border-inline-start-color: var(--cat); }
  .chapter.active { background: var(--peak-yellow-soft); border-inline-start-color: var(--peak-yellow); }
  .chapter .ch-time {
    display: inline-block; font-family: 'Anton', monospace; font-size: 11px;
    letter-spacing: 0.08em; color: var(--peak-grey); margin-inline-end: 8px;
  }
  .chapter .ch-label {
    display: inline-block; font-size: 10px; padding: 2px 7px; border-radius: 3px;
    color: white; font-weight: 600; margin-inline-end: 6px; vertical-align: middle; letter-spacing: 0.04em;
  }
  .chapter .ch-title { font-size: 13px; }

  .transcript-col { padding: 38px 38px 90px; }
  .transcript-intro {
    background: rgba(255,255,255,0.65); border: 1px solid var(--peak-line);
    border-radius: 10px; padding: 22px 26px; margin-bottom: 32px;
    font-size: 14px; color: var(--peak-grey); line-height: 1.75;
  }
  .transcript-intro strong { color: var(--peak-black); font-weight: 700; }
  .legend { display: flex; flex-wrap: wrap; gap: 14px; margin-top: 14px; font-size: 12px; }
  .legend-item { display: inline-flex; align-items: center; gap: 6px; }
  .legend-dot { width: 10px; height: 10px; border-radius: 2px; }

  .chapter-block {
    margin-bottom: 42px;
    scroll-margin-top: calc(var(--chrome-h) + var(--player-h) + 20px);
  }
  .chapter-header {
    display: flex; align-items: center; gap: 12px; flex-wrap: wrap;
    margin: 0 0 16px 0; padding: 14px 18px; background: var(--peak-white);
    border-radius: 8px; border-inline-start: 4px solid var(--cat);
    box-shadow: 0 2px 10px rgba(10,10,10,0.04);
    font-size: 16px; font-weight: 600; color: var(--peak-black);
  }
  .ch-num { font-family: 'Anton', sans-serif; color: var(--peak-grey); font-size: 13px; letter-spacing: 0.18em; }
  .ch-time-h {
    font-family: 'Anton', monospace; font-size: 12px; letter-spacing: 0.08em;
    color: var(--peak-yellow-warm); cursor: pointer; padding: 4px 10px;
    background: var(--peak-yellow-soft); border-radius: 4px; font-weight: 600;
    transition: background 200ms var(--ease);
  }
  .ch-time-h:hover { background: var(--peak-yellow); color: var(--peak-black); }
  .ch-cat-h { font-size: 11px; padding: 3px 9px; border-radius: 4px; color: white; letter-spacing: 0.05em; font-weight: 600; }
  .ch-title-h { flex: 1; font-weight: 600; color: var(--peak-black); }
  .chapter-block.hidden, .chapter.hidden { display: none; }

  .transcript-col--flat { max-width: 980px; margin: 0 auto; }

  .segment {
    margin: 3px 0; padding: 8px 14px; border-radius: 4px;
    cursor: pointer; transition: background 220ms var(--ease), border-color 220ms var(--ease);
    font-size: 15.5px; line-height: 1.8;
    border-inline-start: 3px solid transparent; color: var(--peak-ink);
  }
  .segment:hover { background: rgba(255,255,255,0.7); }
  .segment.playing {
    background: var(--peak-yellow-soft); border-inline-start-color: var(--peak-yellow);
    color: var(--peak-black);
  }
  .segment.key-segment {
    background: rgba(255,255,255,0.7);
    border-inline-start-color: var(--peak-yellow-warm); font-weight: 500;
  }
  .segment.key-segment.playing {
    background: var(--peak-yellow-soft); border-inline-start-color: var(--peak-yellow);
  }
  .segment .ts {
    display: inline-block; min-width: 50px;
    font-family: 'Anton', monospace; font-size: 11px; letter-spacing: 0.06em;
    color: var(--peak-grey); margin-inline-end: 8px; vertical-align: middle;
  }
  .segment.key-segment .ts { color: var(--peak-yellow-warm); font-weight: 700; }

  .jump-current, .follow-toggle {
    position: fixed; inset-inline-end: 24px;
    background: var(--peak-black); color: var(--peak-yellow);
    border: 0; padding: 11px 20px; border-radius: 999px;
    font-family: 'Anton', sans-serif; font-size: 11px;
    letter-spacing: 0.20em; text-transform: uppercase; cursor: pointer;
    box-shadow: 0 8px 24px rgba(10,10,10,0.18); z-index: 50;
  }
  .jump-current { bottom: 24px; }
  .follow-toggle {
    bottom: 72px; background: var(--peak-white); color: var(--peak-black);
    border: 1px solid var(--peak-line);
  }
  .follow-toggle.is-on { background: var(--peak-yellow); color: var(--peak-black); border-color: var(--peak-yellow); }
  .follow-toggle .dot {
    display: inline-block; width: 7px; height: 7px;
    border-radius: 50%; background: var(--peak-grey-soft);
    margin-inline-end: 8px; vertical-align: 1px;
  }
  .follow-toggle.is-on .dot { background: var(--peak-black); }

  ::-webkit-scrollbar { width: 10px; }
  ::-webkit-scrollbar-track { background: var(--peak-cream); }
  ::-webkit-scrollbar-thumb { background: var(--peak-line); border-radius: 5px; }
  ::-webkit-scrollbar-thumb:hover { background: var(--peak-grey-soft); }
</style>
</head>
<body>

<header class="mp-chrome">
  <span class="mp-chrome__brand">
    <svg class="vox-icon" viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
      <rect width="100" height="100" rx="22.5" ry="22.5" fill="#F4EFE2"/>
      <rect x="21"    y="37" width="7" height="26" rx="2.94" fill="#0A0A0A"/>
      <rect x="33.75" y="28" width="7" height="44" rx="2.94" fill="#0A0A0A"/>
      <rect x="46.5"  y="19" width="7" height="62" rx="2.94" fill="#F4B82A"/>
      <rect x="59.25" y="28" width="7" height="44" rx="2.94" fill="#0A0A0A"/>
      <rect x="72"    y="37" width="7" height="26" rx="2.94" fill="#0A0A0A"/>
    </svg>
    <span>Vox<span class="vox-dot">.</span></span>
  </span>
  <span class="mp-chrome__back">תמלול אוטומטי · ivrit-ai whisper-large-v3</span>
</header>

<div class="player-bar">
  <h1><span class="title-main">{{TITLE}}</span> &mdash; תמלול מסונכרן (ivrit-ai · whisper-large-v3)</h1>

  <div class="mp-audio" dir="ltr">
    <audio id="audio" preload="metadata"></audio>

    <button class="mp-audio__btn mp-audio__skip" data-skip="-15" aria-label="חזרה 15 שניות">
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">
        <path d="M3 12a9 9 0 1 0 9-9"/><path d="M3 3v6h6"/>
      </svg>
      <span class="num">15</span>
    </button>

    <button class="mp-audio__btn mp-audio__play" id="play-btn" aria-label="הפעל" data-state="paused">
      <svg class="icon-play" viewBox="0 0 24 24"><path d="M8 5v14l11-7z"/></svg>
      <svg class="icon-pause" viewBox="0 0 24 24"><path d="M6 5h4v14H6zM14 5h4v14h-4z"/></svg>
    </button>

    <button class="mp-audio__btn mp-audio__skip" data-skip="15" aria-label="קפיצה 15 שניות קדימה">
      <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">
        <path d="M21 12a9 9 0 1 1-9-9"/><path d="M21 3v6h-6"/>
      </svg>
      <span class="num">15</span>
    </button>

    <div class="mp-audio__bar-wrap">
      <input type="range" class="mp-audio__bar" id="seek-bar" min="0" max="1000" step="1" value="0" aria-label="מיקום בהקלטה">
    </div>

    <span class="mp-audio__time">
      <span class="now" id="time-now">00:00</span>
      <span class="sep">/</span>
      <span class="total" id="time-total">--:--</span>
    </span>

    <button class="mp-audio__btn mp-audio__speed" id="speed-btn" aria-label="מהירות השמעה">1×</button>
  </div>

  <div class="file-picker hidden" id="picker">
    <span>לא נמצא קובץ אודיו במיקום ברירת המחדל. בחר את ההקלטה:</span>
    <input type="file" id="audio-file" accept="audio/*,video/mp4">
  </div>
</div>

{{BODY}}

<button class="follow-toggle is-on" id="follow-toggle" title="עקוב אחרי ההשמעה">
  <span class="dot"></span><span class="label">עקיבה אוטומטית</span>
</button>
<button class="jump-current" id="jump-current" title="קפוץ לקטע המתנגן">⬇ למתנגן כעת</button>

<script>
(function(){
  var audio = document.getElementById('audio');
  var picker = document.getElementById('picker');
  var fileInput = document.getElementById('audio-file');
  var playBtn  = document.getElementById('play-btn');
  var seekBar  = document.getElementById('seek-bar');
  var timeNow  = document.getElementById('time-now');
  var timeTotal = document.getElementById('time-total');
  var speedBtn = document.getElementById('speed-btn');

  function fmtTime(s) {
    if (!isFinite(s) || s < 0) return '--:--';
    s = Math.floor(s);
    var h = Math.floor(s / 3600);
    var m = Math.floor((s % 3600) / 60);
    var ss = s % 60;
    var mm = (m < 10 && h > 0 ? '0' : '') + m;
    var sss = (ss < 10 ? '0' : '') + ss;
    return h > 0 ? h + ':' + mm + ':' + sss : mm + ':' + sss;
  }

  var defaultSrc = '{{AUDIO_SRC}}';
  if (defaultSrc) {
    audio.src = defaultSrc;
    audio.addEventListener('error', function() { picker.classList.remove('hidden'); });
  } else {
    picker.classList.remove('hidden');
  }
  audio.addEventListener('loadedmetadata', function() {
    picker.classList.add('hidden');
    timeTotal.textContent = fmtTime(audio.duration);
  });

  fileInput.addEventListener('change', function(e) {
    if (e.target.files[0]) {
      audio.src = URL.createObjectURL(e.target.files[0]);
      picker.classList.add('hidden');
    }
  });

  playBtn.addEventListener('click', function() {
    if (audio.paused) audio.play(); else audio.pause();
  });
  audio.addEventListener('play',  function() { playBtn.dataset.state = 'playing'; });
  audio.addEventListener('pause', function() { playBtn.dataset.state = 'paused'; });
  audio.addEventListener('ended', function() { playBtn.dataset.state = 'paused'; });

  document.querySelectorAll('.mp-audio__skip').forEach(function(btn) {
    btn.addEventListener('click', function() {
      var skip = parseFloat(btn.dataset.skip);
      var d = audio.duration || 0;
      audio.currentTime = Math.max(0, Math.min(d, audio.currentTime + skip));
    });
  });

  var isSeeking = false;
  seekBar.addEventListener('input', function() {
    isSeeking = true;
    if (audio.duration) {
      var pct = parseFloat(seekBar.value);
      audio.currentTime = (pct / 1000) * audio.duration;
      seekBar.style.setProperty('--progress', (pct / 10) + '%');
      timeNow.textContent = fmtTime(audio.currentTime);
    }
  });
  seekBar.addEventListener('change', function() { isSeeking = false; });

  audio.addEventListener('timeupdate', function() {
    if (audio.duration && !isSeeking) {
      var pct = (audio.currentTime / audio.duration) * 1000;
      seekBar.value = pct;
      seekBar.style.setProperty('--progress', (pct / 10) + '%');
    }
    timeNow.textContent = fmtTime(audio.currentTime);
  });

  var speeds = [1, 1.25, 1.5, 1.75, 2, 0.75];
  var speedIdx = 0;
  function speedLabel(v) { return (Number.isInteger(v) ? v.toFixed(0) : v.toFixed(2).replace(/0+$/, '').replace(/\\.$/, '')) + '×'; }
  speedBtn.addEventListener('click', function() {
    speedIdx = (speedIdx + 1) % speeds.length;
    audio.playbackRate = speeds[speedIdx];
    speedBtn.textContent = speedLabel(speeds[speedIdx]);
  });

  var followToggle = document.getElementById('follow-toggle');
  var followEnabled = true;
  followToggle.addEventListener('click', function() {
    followEnabled = !followEnabled;
    followToggle.classList.toggle('is-on', followEnabled);
    if (followEnabled && lastPlaying && !audio.paused) {
      lastPlaying.scrollIntoView({behavior:'smooth', block:'center'});
      userInterruptedAt = 0;
    }
  });

  var userInterruptedAt = 0;
  function noteUserInterrupt() { userInterruptedAt = Date.now(); }
  ['wheel', 'touchstart', 'mousedown'].forEach(function(evt) {
    window.addEventListener(evt, noteUserInterrupt, { passive: true });
  });
  window.addEventListener('keydown', function(e) {
    if (['ArrowUp','ArrowDown','PageUp','PageDown','Home','End',' '].indexOf(e.key) !== -1) noteUserInterrupt();
  });
  function userIsActivelyScrolling() { return (Date.now() - userInterruptedAt) < 3500; }

  document.querySelectorAll('.segment').forEach(function(el) {
    el.addEventListener('click', function() {
      var t = parseFloat(el.dataset.start || 0);
      audio.currentTime = t;
      audio.play();
      userInterruptedAt = 0;
    });
  });

  // Chapter nav + chapter-header time jumps
  document.querySelectorAll('.chapter, .ch-time-h').forEach(function(el) {
    el.addEventListener('click', function() {
      var t = parseFloat(el.dataset.t || 0);
      audio.currentTime = t;
      audio.play();
      userInterruptedAt = 0;
    });
  });

  // Category filters
  document.querySelectorAll('.filter-btn').forEach(function(btn) {
    btn.addEventListener('click', function() {
      var cat = btn.dataset.cat;
      document.querySelectorAll('.filter-btn').forEach(function(b){ b.classList.toggle('active', b === btn); });
      document.querySelectorAll('.chapter-block').forEach(function(cb){
        cb.classList.toggle('hidden', cat !== 'all' && cb.dataset.cat !== cat);
      });
      document.querySelectorAll('.chapter').forEach(function(ch){
        ch.classList.toggle('hidden', cat !== 'all' && ch.dataset.cat !== cat);
      });
    });
  });

  var segments = Array.from(document.querySelectorAll('.segment'));
  var navChapters = Array.from(document.querySelectorAll('.chapter'));
  var chapterStarts = navChapters.map(function(c){ return parseFloat(c.dataset.t); });
  var lastPlaying = null;
  var lastChapter = -1;

  function updatePlaying() {
    var t = audio.currentTime;
    var current = null;
    for (var i = 0; i < segments.length; i++) {
      var s = segments[i];
      var st = parseFloat(s.dataset.start);
      var en = parseFloat(s.dataset.end);
      if (t >= st && t <= en) { current = s; break; }
    }
    if (current !== lastPlaying) {
      if (lastPlaying) lastPlaying.classList.remove('playing');
      if (current) {
        current.classList.add('playing');
        if (followEnabled && !audio.paused && !userIsActivelyScrolling()) {
          current.scrollIntoView({behavior:'smooth', block:'center'});
        }
      }
      lastPlaying = current;
    }
    if (chapterStarts.length) {
      var active = 0;
      for (var k = 0; k < chapterStarts.length; k++) {
        if (t >= chapterStarts[k]) active = k; else break;
      }
      if (active !== lastChapter) {
        navChapters.forEach(function(c, i){ c.classList.toggle('active', i === active); });
        lastChapter = active;
      }
    }
  }
  audio.addEventListener('timeupdate', updatePlaying);

  document.getElementById('jump-current').addEventListener('click', function() {
    if (lastPlaying) {
      lastPlaying.scrollIntoView({behavior:'smooth', block:'center'});
      userInterruptedAt = 0;
    }
  });
})();
</script>
</body>
</html>
"""
}
