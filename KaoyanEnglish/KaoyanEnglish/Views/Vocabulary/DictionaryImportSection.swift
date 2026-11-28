import SwiftUI
import PhotosUI
import Vision

struct DictionaryImportSection: View {
    let term: String
    @State private var lookingUp = false
    @Binding var meaning: String
    @State private var photo: PhotosPickerItem?
    @State private var lines: [String] = []
    @State private var reading = false
    @State private var error: String?

    var body: some View {
        Section("从词典填入释义") {
            if !term.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("查看系统词典") { lookingUp = true }
                    .sheet(isPresented: $lookingUp) {
                        NavigationStack {
                            SystemDefinition(term: term)
                                .toolbar { Button("返回收词") { lookingUp = false } }
                        }
                    }
            }
            PasteButton(payloadType: String.self) { values in
                let text = values.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { meaning = text }
            }
            .accessibilityLabel("粘贴到中文释义")
            PhotosPicker(selection: $photo, matching: .images) {
                Label("从词典截图选释义", systemImage: "text.viewfinder")
            }
            if reading { ProgressView("正在识别截图") }
            if let error { Text(error).foregroundStyle(.secondary) }
            if !lines.isEmpty {
                Text("点选一行填入中文释义，保存前可以修改。").font(.footnote)
                ForEach(lines, id: \.self) { line in
                    Button(line) { meaning = line; lines = []; photo = nil }
                }
            }
        }
        .task(id: photo) {
            guard let photo else { reading = false; return }
            reading = true
            error = nil
            lines = []
            do {
                guard let data = try await photo.loadTransferable(type: Data.self) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                let result = try await DictionaryScreenshot.lines(in: data)
                try Task.checkCancellation()
                lines = result
                if result.isEmpty { error = "没有识别到中文释义。可选用更清晰的截图，或直接粘贴。" }
            } catch {
                guard !Task.isCancelled else { return }
                self.error = "截图读取失败，请重新选择或粘贴释义。"
            }
            reading = false
        }
    }
}

private struct SystemDefinition: UIViewControllerRepresentable {
    let term: String
    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController {
        UIReferenceLibraryViewController(term: term)
    }
    func updateUIViewController(_ view: UIReferenceLibraryViewController, context: Context) {}
}

enum DictionaryScreenshot {
    nonisolated static func lines(in data: Data) async throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        try VNImageRequestHandler(data: data, options: [:]).perform([request])
        var seen = Set<String>()
        let recognized: [String] = (request.results ?? []).compactMap {
            guard let text = $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines),
                  text.range(of: #"\p{Han}"#, options: .regularExpression) != nil,
                  seen.insert(text).inserted else { return nil }
            return text
        }
        if let title = recognized.firstIndex(of: "词典"), title + 1 < recognized.count {
            return Array(recognized.dropFirst(title + 1))
        }
        return recognized
    }
}
