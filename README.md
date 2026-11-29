# Verba

*Verba volant, scripta manent.* Local, offline transcription and OCR for macOS.

Verba turns audio and images into text **on your Mac**, without sending anything anywhere:

- **Voice notes and audio files → text.** Drop a Telegram or WhatsApp voice note (`.ogg`/Opus) or any audio
  file: the text lands in the clipboard, and ⌘S saves it as a `.txt`.
- **Screenshots, images and PDFs → text or Markdown**, tables included.

Free, open source, native, with few settings. No account, no cloud, no telemetry.

> **Status: early.** Audio transcription works with Apple's on-device speech model; OCR is not there yet,
> and there are no releases. See [`ROADMAP.md`](ROADMAP.md).

## Why local

Transcribing a voice note or reading the text in a screenshot does not need a frontier model in a data
center: small models running on Apple Silicon do it well, for free, and without your recordings and
documents leaving your machine. Verba keeps those jobs local; the reasoning stays with whatever LLM you
prefer.

## Requirements

A Mac with Apple Silicon and macOS 27 or later.

## Contributing and security

[`CONTRIBUTING.md`](CONTRIBUTING.md) · [`SECURITY.md`](SECURITY.md) · MIT [`LICENSE`](LICENSE)
