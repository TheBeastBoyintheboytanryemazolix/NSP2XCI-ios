import SwiftUI
import NSP2XCICore

@MainActor
final class ConverterModel: ObservableObject {
    @Published var inputURL: URL?
    @Published var outputURL: URL?
    @Published var progress = 0.0
    @Published var status = "Choose an NSP file to begin."
    @Published var isRunning = false
    private var task: Task<Void, Never>?

    func pick(_ url: URL) {
        inputURL = url; outputURL = nil; progress = 0
        status = "Ready to convert \(url.lastPathComponent)"
    }

    func start() {
        guard let input = inputURL, !isRunning else { return }
        isRunning = true; outputURL = nil; progress = 0; status = "Converting…"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let output = docs.appendingPathComponent(input.deletingPathExtension().lastPathComponent + ".xci")

        task = Task.detached { [weak self] in
            let scoped = input.startAccessingSecurityScopedResource()
            defer { if scoped { input.stopAccessingSecurityScopedResource() } }
            do {
                try Converter.convert(input: input, output: output) { p in
                    Task { @MainActor in self?.progress = p }
                }
                await MainActor.run {
                    self?.outputURL = output
                    self?.status = "Done. Saved to Files › On My iPhone › NSP2XCI."
                    self?.isRunning = false
                }
            } catch is CancellationError {
                try? FileManager.default.removeItem(at: output)
                await MainActor.run { self?.status = "Cancelled."; self?.isRunning = false }
            } catch {
                try? FileManager.default.removeItem(at: output)
                await MainActor.run {
                    self?.status = "Failed: \(error.localizedDescription)"
                    self?.isRunning = false
                }
            }
        }
    }

    func cancel() { task?.cancel() }
}
