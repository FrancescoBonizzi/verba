# Verba

*Verba volant, scripta manent.* Local, offline transcription for macOS.

Verba turns voice notes and audio files into text **on your Mac**. Drop a Telegram or WhatsApp voice note
(`.ogg`/Opus) or any audio file on the window or the Dock icon, or use "Transcribe with Verba" in Finder:
the text lands in the clipboard, and ⌘S saves it as a `.txt`. Several files at once work too.

Free, open source, native, with few settings. No account, no cloud, no telemetry.

> **Status: done for now.** Transcription uses Apple's on-device speech model (`SpeechTranscriber`), which
> needs no download. Other engines (Whisper, Parakeet and others) are worth evaluating only if a real need
> shows up in use; `Tools/Benchmark` measures any of them on real voice notes before one is added. There are
> no releases: build it with Xcode.

## Why local

Transcribing a voice note does not need a frontier model in a data center: models running on Apple Silicon
do it well, for free, and without your recordings leaving your machine. Verba keeps those jobs local; the reasoning stays with whatever LLM you
prefer.

## Requirements

A Mac with Apple Silicon and macOS 27 or later.

## Contributing and security

[`CONTRIBUTING.md`](CONTRIBUTING.md) · [`SECURITY.md`](SECURITY.md) · MIT [`LICENSE`](LICENSE)
