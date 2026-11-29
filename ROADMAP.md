# Roadmap

What Verba will do, in which order, and why. Decisions are recorded with the reason and with what would
reopen them: when one changes, this file changes in the same PR.

## Principles

- **Local only.** Audio, images and documents never leave the Mac. The only network traffic is a model
  download from a pinned source, checked against its SHA-256.
- **Native and quiet.** SwiftUI/AppKit, Apple-style UI, a good default instead of a setting.
- **Measured, not assumed.** Engines and models are chosen by a benchmark on real voice notes and
  documents. Public benchmarks are read speech in clean conditions; voice notes are not.

## Decisions

| Topic | Decision | Why | Reopen if |
|---|---|---|---|
| Platform | macOS 27+, Apple Silicon only | MLX runs only on Apple Silicon; one code path for the native speech and audio APIs | someone who matters to the project is stuck on an older macOS |
| Shape | A regular app (one window, drop on the Dock icon) plus a Finder Quick Action "Transcribe with Verba" | Every job starts from a file; nothing needs to run in the background | dictation comes back (it needs a menu bar presence) |
| Project | Xcode project with synchronized folders for the app shell; all logic in the local Swift package `VerbaKit` | Apple's standard layout; logic testable with `swift test`; the opaque `.pbxproj` changes only when targets or settings do | — |
| Audio decoding | AVFoundation, no ffmpeg | macOS opens Ogg/Opus natively (verified on macOS 27.2 with a generated file and with 11 real WhatsApp notes); no LGPL/GPL code. On one WhatsApp note `AVAudioFile` stops 960 frames (20 ms, silent there) before the length it reports, with `eofErr`: Verba reads the file itself and takes `eofErr` as the end | real WhatsApp or Telegram voice notes fail to decode, or lose audible speech at the end |
| Transcription engine | Chosen by the M1 benchmark. Until then the app uses Apple `SpeechTranscriber` (the only candidate measured so far, nothing to download); `DictationTranscriber` is not a fallback for a language whose `SpeechTranscriber` model is missing | No public data on noisy, spontaneous Italian voice notes | M1 picks another engine |
| Output | The text always goes to the clipboard and shows in the window; a `.txt` only through "Save as Text…" (⌘S): a save panel for one file, or one folder panel for one file per recording. Not "related items", not an extended attribute | Apple DTS advised in 2026 against relying on related items ("design your product in ways that intentionally avoid relying on related item support", [forum thread 813856](https://developer.apple.com/forums/thread/813856)), and doubts they work for an app that opens any file type ([thread 780237](https://developer.apple.com/forums/thread/780237)). A panel is what Apple recommends, and it asks before replacing a file | daily use shows the `.txt` is wanted almost every time: then open the panel by itself |
| OCR | Apple Vision first; a local VLM only where it beats Vision on real documents | Vision is free, instant and installed; a VLM is gigabytes to download | — |
| Distribution | GitHub Releases only, no App Store | — | — |
| Signing | A stable self-signed certificate, no Apple Developer ID | No yearly fee for a free project. Cost: macOS asks to confirm the first launch once (Privacy & Security → Open Anyway) | an update asks for Open Anyway again or disables the Quick Action (checked in M5): then compare paying for a Developer ID with other packaging. An Electron app is not a way out: it hits the same Gatekeeper and permission rules, and loses the native APIs Verba is built on |
| License | MIT | Same as the main dependencies; no restriction on reuse | — |
| Language | Everything in English; UI in English and Italian | Open to any contributor | — |

## Milestones

Each milestone ends with its exit criteria met, not with its list done. An item is checked in the PR
that completes it.

### M0 — Foundations

- [x] Install full Xcode on the development Mac.
- [x] Create `App/Verba.xcodeproj` (app target with App Sandbox, Quick Action extension) and
  `Packages/VerbaKit`, as described in `CLAUDE.md`.
- [x] CI: build and test on a macOS runner, `swift format lint --strict`; add the `swift` ecosystem to
  Dependabot; make the new checks required in the `main` ruleset.
- [ ] Add Swift to the CodeQL matrix: blocked until CodeQL supports Swift 6.4 (issue #3).
- [ ] ~~Verify the signing plan~~: moved to M5. The permission it was to test does not exist: Apple's
  `SpeechTranscriber` transcribes in the sandboxed app without asking for Speech Recognition (verified in M2).
- [x] **Verify the sandbox can write the `.txt` next to the dropped file** (sandbox "related items"), or
  decide where the output goes instead.
- [x] **Verify the GitHub macOS runners have an Xcode with the macOS 27 SDK**; if not, decide between a
  self-hosted runner and lowering the deployment target.

Exit: an empty app builds, and an ad-hoc signed Release build launches on a clean Mac, and the three checks above have a
written answer here.

**Status: not exited.** Left for the maintainer: launch a Release build on a Mac other than the development
one (PR #2's artifact has expired, and PRs no longer publish one: build it locally), and check the Quick
Action in Finder.

What the checks found:

- **Signing.** A self-signed code-signing certificate gives every build the same designated requirement
  (`identifier "io.github.francescobonizzi.verba" and certificate leaf = H"…"`): verified on two different
  builds. The certificate and its key must be kept: a new one changes the hash. A Release build with the
  hardened runtime on launches when signed ad hoc (verified); with the self-signed certificate it is
  deduced, not yet run. A Debug build with the runtime on crashes at launch, so Debug keeps it off. The Quick Action extension registers with
  the system (`pluginkit -m -i io.github.francescobonizzi.verba.QuickAction`) without the app being in
  `/Applications`. **Still to verify by hand**, because they need someone at the screen: that the action
  shows in Finder's Quick Actions, and that a granted Speech Recognition permission survives an update.
  The second turned out not to apply: the app asks for no permission (see M2), and the update check moves
  to M5. The self-signed certificate made in M0 is not in the keychain any more: M5 creates it again.
- **Sandbox.** A sandboxed app that receives `note.ogg` can write `note.txt` next to it, through "related
  items": the `.txt` type declared with `NSIsRelatedItemType`, and an `NSFilePresenter` whose primary item
  is the audio file (verified with `open -a`). It works only for the same base name, so the numbered name
  that avoids overwriting (`note 2.txt`) is not covered; Apple's DTS also advised in 2026 against relying
  on related items. M2 does not use them: the output goes through panels (see Decisions, Output), and
  `TextOutput` was removed.
- **Runners.** Only GitHub's `xcode-27` image, a public preview, has the macOS 27 SDK; CI uses it. If it
  turns out unstable, the alternative is a self-hosted runner on a Mac. **WARNING:** a self-hosted runner
  must never serve `pull_request` workflows from forks: a fork's PR runs its own code on that Mac.

### M1 — Transcription benchmark

A command-line tool in `Tools/` that transcribes a corpus with every candidate engine behind one
`TranscriptionEngine` protocol, and reports the numbers.

Candidates:

| Engine | Runs via | Weights | Notes |
|---|---|---|---|
| Apple `SpeechTranscriber` | Speech framework | System-managed, already installed for Italian | Nothing to download |
| Apple `DictationTranscriber` | Speech framework | System-managed | Close to system dictation; decides whether dictation comes back |
| Whisper large-v3-turbo | WhisperKit (MIT) | ~1.6 GB, MIT | Built-in VAD; known to hallucinate on silence and to loop |
| Parakeet TDT 0.6B v3 and Ultra | FluidAudio (Apache-2.0) | ~0.6 GB, CC-BY-4.0 (attribution) | ~25× faster than Whisper turbo; native punctuation |
| Voxtral Mini (optional) | mlx-audio-swift | ~2.3 GB at 4-bit | Best public Italian score; include only if the Swift port runs |

whisper.cpp is not a separate candidate: it runs the same Whisper weights as WhisperKit, through a C bridge
instead of native Swift and Core ML, so measuring Whisper once is enough.

What public data says (FLEURS Italian, read speech, word error rate; lower is better):

| Engine | WER | Source |
|---|---|---|
| Whisper large-v3-turbo | 2.6–2.8% | [Whisper Notes](https://whispernotes.app/blog/apple-speech-vs-whisper), [Handy](https://models.handy.computer/languages/it) |
| Parakeet Ultra | 2.0–2.6% | Moondream, Handy, Whisper Notes |
| Parakeet v3 | 3.0% | [NVIDIA model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) |
| Apple SpeechTranscriber | 4.4% | Whisper Notes |
| Apple DictationTranscriber | 6.9% | Whisper Notes |

On FLEURS, differences under about one point are ties. No public number exists for noisy, spontaneous
Italian: that is what M1 measures.

Protocol:

- **Corpus**: a small one, about ten real voice notes with references transcribed by hand from scratch
  (not corrected from an engine's draft, which would favor that engine), plus a few clips of silence or
  background noise. Fifty notes were the first plan; correcting them by hand is too much work to happen.
  With a few minutes of audio the WER interval is wide: enough to drop a clearly worse engine, not to
  split close ones. **Reopen if** the two best engines' intervals overlap: then add notes until they do
  not, or call it a tie. **The corpus never enters the repository**: it lives outside it, and
  `.gitignore` blocks `Tools/**/corpus/` as a safety net.
- **Corpus layout**: `<name>.<audio>` with its reference `<name>.txt` in one folder, clips in `silence/`.
  A recording without a reference is left out and listed, a reference without a recording is listed.
- **Text normalization**, identical for every engine: Unicode NFC, lowercase, punctuation removed with the
  apostrophe turned into a space (`l'ora` → `l ora`), accents kept (`e` and `è` are different words),
  digits spelled as words (`23` → `ventitré`, `1.200` → `milleduecento`), the `e`/`and` between two
  numbers dropped (`ventitré e milleduecento` and `23 1200` compare equal), Italian number words respelled
  one way (`centotto` and `centootto`) with thousands joined to the hundreds after them (`duemila e
  cinquecento` and `2500`), fillers and interjections (`ehm`, `eh`, `ah`, `oh`) removed on both sides.
  A time with a separator becomes two numbers (`10.30` matches `dieci e trenta`); ordinals and decimals
  are not converted and count as errors when one side writes them differently.
- **Metrics**: corpus-level WER (total errors over total reference words, not an average of notes) with a
  95% bootstrap interval over notes, CER as a cross-check; hallucinations: any letter or digit on silence
  clips, and notes where a 3-gram occurs at least three times and more often than in the reference; time of
  the first transcription in the process (cold, model loading included) and real-time factor of the others
  (warm);
  peak memory of the process and, for Apple's engines, of the system process that runs the model
  (`localspeechrecognition`, sampled every 50 ms), reported apart.
- **Running it**: `swift run -c release verba-bench run --engine apple-speech --corpus <folder> --locale
  it_IT --out <folder>` in `Tools/Benchmark`. The output folder must be outside any git repository: the
  report holds the transcripts. Only numbers and note names go to the terminal.

**Status: in progress.** The tool and the first engine, Apple `SpeechTranscriber`, are done. On 11 real
Italian voice notes (157 s) and 2 synthetic clips (silence, pink noise): WER 13.8% (95% interval
7.9–19.7%), CER 7.4%, no text on the clips, no loops; over four runs, cold 0.14–0.45 s (the system process
may already hold the model), warm real-time factor 0.009–0.010, 21–22 MB in the process and 105–110 MB in
the system process. The other candidates come next, one per PR.

Exit: a report with these numbers, and the chosen engine recorded in the Decisions table with its reason.
An engine joins the app only if it wins on something the others do not cover.

### M2 — Transcribe audio files

- [ ] Drop on the window or the Dock icon, or the Finder Quick Action. Built with Apple `SpeechTranscriber`;
  opening files from LaunchServices (`open -a`, the path the Dock uses) is verified. **Still to verify by
  hand**: a drag onto the window and onto the Dock icon, and "Transcribe with Verba" in Finder, including a
  selection with a PDF in it (the Quick Action passes on only the audio: one undeclared type makes macOS
  refuse the whole selection).
- [x] Language: Italian or English chosen explicitly, default from the system language, remembered.
  Auto-detection is off: on short voice notes it guesses wrong. A language whose Apple model is not
  installed shows as such; Verba never asks for a download.
- [x] Batches: files that arrive during a transcription join it; a file that fails keeps its place in the
  text with "Not transcribed: <reason>", and the window says "Copied to the clipboard — 3 of 4"; files that
  are not audio are listed as skipped. Cancel stops the batch and nothing of it reaches the clipboard.
- [x] Output: see Decisions, Output. With one file per recording, names follow the recording
  (`note.ogg` → `note.txt`), two recordings with the same name get `note 2.txt`, and existing files are
  listed once with Skip (the default) or Replace; a file that appears in between is never replaced.
- [x] Investigate Apple DTS's 2026 advice against related items: done, see Decisions, Output.
- [ ] If the engine is Whisper: VAD to cut silence and loop detection on the output. Waits for M1.
- [ ] Model download manager (if the engine needs weights): pinned revision, SHA-256 check, progress, resume,
  delete from the app. Waits for M1: Apple's models are managed by the system.

Exit: a week of daily use on real voice notes without falling back to another tool.

### M3 — OCR with Apple Vision

- [ ] Images, screenshots and PDFs (pages rendered through PDFKit; text PDFs read directly).
- [ ] Output: plain text in the clipboard and a `.txt`, same rules as M2.

Exit: screenshots and simple documents come out right; a set of documents where Vision fails is collected
for M4.

### M4 — OCR for complex documents

- [ ] GLM-OCR through `mlx-swift-lm` (MIT code, MIT weights, officially supported, MLX weights ready).
  Markdown output with tables.
- [ ] Qwen3-VL (4B or 8B, also supported by `mlx-swift-lm`) as the general-purpose alternative, measured in
  the same benchmark: several times larger than GLM-OCR, so it earns its download only where GLM-OCR fails,
  for example on handwriting.
- [ ] Benchmark against Vision on the M3 failure set: tables, multi-column layouts, handwriting.
- [ ] The VLM is offered only for documents where it wins, and is downloaded only when first needed.

Exit: the M3 failure set comes out usable, with numbers on time and memory.

### M5 — Releases

- [ ] A release workflow: build, sign with the self-signed certificate (key in GitHub secrets, used only by
  that workflow, in a protected environment), zip, SHA-256, build provenance attestation, GitHub Release.
  The key goes into a temporary keychain with `security set-key-partition-list`, or codesign stops on a
  keychain access prompt that nobody can click.
- [ ] Install notes in the README: first launch, how to verify the archive and the certificate.
- [ ] `THIRD_PARTY_NOTICES.md` with every dependency and model license (Parakeet's CC-BY-4.0 attribution).
- [ ] **Verify updates with the self-signed certificate** (moved from M0): install a release, then a second
  one signed with the same certificate, and check that macOS does not ask for Open Anyway again and that the
  Quick Action stays enabled.

Exit: someone who is not the maintainer installs Verba from a release, following only the README.

## Parked

Not planned. Each one says what would bring it back.

- **Global dictation** (hotkey, record, paste into the active app). The question behind it: is macOS's
  built-in dictation good enough, given that the one on an older iPhone is not? M1 measures Apple's
  dictation engine (`DictationTranscriber`) on real voice notes; dictation comes back if it is clearly
  worse than the winner.
- **Meeting notes** (system audio through ScreenCaptureKit, microphone and others on separate tracks).
  Comes back after M2 is in daily use.
- **Summaries with a local LLM.** Out: summaries go to a frontier LLM anyway.
- **PaddleOCR-VL.** Only a young third-party Swift port exists; comes back with official `mlx-swift-lm`
  support.
- **Video files.** Out for now.

## Open questions

- Minimum macOS version that decodes Ogg/Opus natively: irrelevant while the target is macOS 27, matters
  if it is ever lowered.
- Whether Parakeet Ultra's weights and conversion are stable enough to pin (published by Moondream, not by
  NVIDIA; training method not published).
