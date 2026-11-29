import SwiftUI
import VerbaKit

struct ContentView: View {
    let model: TranscriptionModel
    @Environment(\.openWindow) private var openWindow
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 16) {
            switch model.batch.phase {
            case .idle: idle
            case .transcribing: transcribing
            case .done: done
            }
        }
        .padding(20)
        .frame(minWidth: 480, minHeight: 360)
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: {
            isDropTargeted = $0
        }
        .onAppear { model.showWindow = { openWindow(id: "main") } }
    }

    // MARK: - Idle

    private var idle: some View {
        VStack(spacing: 16) {
            VStack(spacing: 10) {
                Image(systemName: "waveform")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("Drop voice notes or audio files here")
                    .font(.title3)
                Text("The text goes to the clipboard. Transcription happens on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                RoundedRectangle(cornerRadius: 12)
                    .fill(isDropTargeted ? Color.accentColor.opacity(0.08) : .clear)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.4),
                        style: StrokeStyle(lineWidth: 2, dash: [6]))
            }
            languagePicker
        }
    }

    private var languagePicker: some View {
        @Bindable var model = model
        return VStack(spacing: 6) {
            Picker("Language", selection: $model.language) {
                ForEach(TranscriptionLanguage.allCases, id: \.self) { language in
                    Text(language.displayName).tag(language)
                        .selectionDisabled(!model.isInstalled(language))
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            if !model.isInstalled(model.language) {
                Text("The speech model for this language is not installed on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.orange)
            } else if !TranscriptionLanguage.allCases.allSatisfy(model.isInstalled) {
                Text("Languages in grey have no speech model installed on this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Transcribing

    private var transcribing: some View {
        VStack(spacing: 14) {
            Spacer()
            ProgressView(value: Double(model.batch.completedCount), total: Double(max(model.batch.items.count, 1)))
                .frame(maxWidth: 320)
            Text(
                "Transcribing \(min(model.batch.completedCount + 1, model.batch.items.count)) of \(model.batch.items.count)"
            )
            .font(.headline)
            if let name = model.batch.currentFileName {
                Text(name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button("Cancel", role: .cancel) { model.reset() }
                .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: - Done

    private var done: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.batch.transcribedCount > 0 {
                Label(copiedMessage, systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.green)
                ScrollView {
                    Text(model.batch.text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(RoundedRectangle(cornerRadius: 8).fill(.background.secondary))
            } else {
                Label("Nothing was transcribed", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(.orange)
                Spacer()
            }
            problems
            if let message = model.saveMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("New Transcription") { model.reset() }
                Spacer()
                Button("Save as Text…") { model.save() }
                    .keyboardShortcut("s")
                    .disabled(!model.canSave)
            }
        }
    }

    private var copiedMessage: String {
        model.batch.transcribedCount == model.batch.items.count
            ? String(localized: "Copied to the clipboard")
            : String(
                localized: "Copied to the clipboard — \(model.batch.transcribedCount) of \(model.batch.items.count)")
    }

    @ViewBuilder private var problems: some View {
        let failed = model.batch.items.compactMap { item -> (id: UUID, line: String)? in
            if case .failed(let reason) = item.state {
                (item.id, "\(item.url.lastPathComponent): \(reason)")
            } else {
                nil
            }
        }
        // Failures are already in the text when something was transcribed; listed here only when nothing was.
        let listed = model.batch.transcribedCount > 0 ? [] : failed
        if !listed.isEmpty || !model.batch.skipped.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(listed, id: \.id) { failure in
                    Text(verbatim: failure.line)
                }
                if !model.batch.skipped.isEmpty {
                    Text("Skipped, not audio: \(model.batch.skipped.joined(separator: ", "))")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}

extension TranscriptionLanguage {
    var displayName: LocalizedStringKey {
        switch self {
        case .italian: "Italian"
        case .english: "English"
        }
    }
}
