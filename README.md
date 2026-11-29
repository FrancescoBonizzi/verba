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

## Install

There are no releases: you build Verba from source, which takes a few minutes.

1. You need a Mac with Apple Silicon and macOS 27 or later, and **Xcode** from the App Store (open it once
   to let it finish installing; the Command Line Tools alone are not enough).
2. Build it and copy it to Applications:

   ```sh
   git clone https://github.com/FrancescoBonizzi/verba.git
   cd verba
   xcodebuild -project App/Verba.xcodeproj -scheme Verba -configuration Release -derivedDataPath build build
   ditto build/Build/Products/Release/Verba.app /Applications/Verba.app
   ```

3. Open Verba from Applications. An app you built yourself opens without any security prompt.

To update, quit Verba, run `git pull` in the `verba` folder, and repeat the last two commands of step 2.

## Use

- **Drop** voice notes or audio files on the window or on Verba's Dock icon. The text goes to the
  clipboard and shows in the window; **⌘S** saves it as a `.txt`. With several files, Verba asks whether
  you want one file or one per recording.
- **From Finder**: select audio files, right-click → Quick Actions → **Transcribe with Verba**. If it is
  not there, turn it on in System Settings → General → Login Items & Extensions.
- **Language**: pick Italian or English under the drop area. Verba uses the speech models macOS already
  has and never downloads one; a language whose model is not on your Mac shows in grey.

## Contributing and security

[`CONTRIBUTING.md`](CONTRIBUTING.md) · [`SECURITY.md`](SECURITY.md) · MIT [`LICENSE`](LICENSE)
