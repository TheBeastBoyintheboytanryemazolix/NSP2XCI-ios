import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var model = ConverterModel()
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 64)).foregroundStyle(.tint)

                if let url = model.inputURL {
                    Label(url.lastPathComponent, systemImage: "doc.fill")
                        .lineLimit(2).font(.subheadline)
                }

                Button("Select NSP…") { showPicker = true }
                    .buttonStyle(.bordered).disabled(model.isRunning)

                if model.isRunning {
                    ProgressView(value: model.progress)
                    Text("\(Int(model.progress * 100))%").monospacedDigit()
                    Button("Cancel", role: .destructive) { model.cancel() }
                } else {
                    Button("Convert to XCI") { model.start() }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.inputURL == nil)
                }

                Text(model.status).font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                if let out = model.outputURL {
                    ShareLink(item: out) { Label("Share / Save XCI", systemImage: "square.and.arrow.up") }
                }
                Spacer()
            }
            .padding()
            .navigationTitle("NSP → XCI")
            .fileImporter(isPresented: $showPicker,
                          allowedContentTypes: [UTType(filenameExtension: "nsp") ?? .data, .data]) { result in
                if case .success(let url) = result { model.pick(url) }
            }
        }
    }
}
