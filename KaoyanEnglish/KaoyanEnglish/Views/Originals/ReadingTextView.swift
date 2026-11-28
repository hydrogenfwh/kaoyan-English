import ImageIO
import SwiftUI
import UIKit

struct ReadingSelection: Identifiable {
    let id = UUID()
    let match: ReadingMatch
    let rect: CGRect
    let edge: Edge
}

struct ReadingTextView: View {
    @EnvironmentObject private var model: LibraryViewModel
    let article: Article
    @State private var selection: ReadingSelection?
    @State private var draft: Vocabulary?
    var body: some View {
        let text = ReadingLayout.prose(article.body)
        ReadingText(text: text, matches: ReadingMatches.find(in: text, vocabulary: model.snapshot.vocabulary, writing: model.snapshot.writing)) { item in
            selection = item
        } add: { expression, sentence in
            draft = Vocabulary(id: UUID().uuidString.lowercased(), expression: expression, meaning: "",
                               sourceArticleIds: [article.id], originalSentence: sentence, topics: article.theme.map { [$0] })
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .popover(item: $selection, attachmentAnchor: .rect(.rect(selection?.rect ?? .zero)), arrowEdge: selection?.edge ?? .bottom) { item in
            ReadingLookup(match: item.match)
                .presentationCompactAdaptation(.popover)
        }
        .sheet(item: $draft) { VocabularyEditor(initial: $0, isNew: true) }
    }
}

private struct ReadingText: UIViewRepresentable {
    let text: String
    let matches: [ReadingMatch]
    let tapped: (ReadingSelection) -> Void
    let add: (String, String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false; view.isScrollEnabled = false; view.isSelectable = true
        view.backgroundColor = .clear; view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0; view.delegate = context.coordinator
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        let style = NSMutableParagraphStyle(); style.lineSpacing = 3; style.paragraphSpacing = 8
        let content = NSMutableAttributedString(string: text, attributes: [.font: UIFont.preferredFont(forTextStyle: .callout), .foregroundColor: UIColor.label, .paragraphStyle: style])
        for (index, match) in matches.enumerated() {
            content.addAttributes([.link: URL(string: "kaoyan-lookup://entry/\(index)")!,
                                   .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDash.rawValue,
                                   .underlineColor: UIColor.systemGray, .foregroundColor: UIColor.label], range: match.range)
        }
        view.linkTextAttributes = [.foregroundColor: UIColor.label, .underlineColor: UIColor.systemGray,
                                   .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDash.rawValue]
        if !view.attributedText.isEqual(to: content) { view.attributedText = content }
    }
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ReadingText
        init(parent: ReadingText) { self.parent = parent }
        func textView(_ textView: UITextView, shouldInteractWith URL: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool {
            guard URL.scheme == "kaoyan-lookup", let index = Int(URL.lastPathComponent), parent.matches.indices.contains(index) else { return false }
            guard let start = textView.position(from: textView.beginningOfDocument, offset: characterRange.location),
                  let end = textView.position(from: start, offset: characterRange.length),
                  let range = textView.textRange(from: start, to: end) else { return false }
            let rect = textView.firstRect(for: range)
            let inWindow = textView.convert(rect, to: textView.window)
            let safe = textView.window?.safeAreaLayoutGuide.layoutFrame ?? .zero
            let edge: Edge = inWindow.minY - safe.minY > safe.maxY - inWindow.maxY ? .bottom : .top
            parent.tapped(ReadingSelection(match: parent.matches[index], rect: rect, edge: edge))
            return false
        }
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let source = textView.text as NSString
            guard range.length > 0, NSMaxRange(range) <= source.length else { return nil }
            let phrase = source.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !phrase.isEmpty else { return nil }
            var contextRange = range
            source.enumerateSubstrings(in: source.paragraphRange(for: range), options: .bySentences) { _, sentence, _, _ in
                if NSIntersectionRange(range, sentence).length > 0 { contextRange = NSUnionRange(contextRange, sentence) }
            }
            let context = source.substring(with: contextRange)
            let action = UIAction(title: "加入词库", image: UIImage(systemName: "text.badge.plus")) { [weak self] _ in
                self?.parent.add(phrase, context)
            }
            return UIMenu(children: [action] + suggestedActions)
        }
    }
}

private struct ReadingLookup: View {
    @EnvironmentObject private var model: LibraryViewModel
    let match: ReadingMatch
    private var words: [VocabularyEntry] {
        VocabularyGrouping.entries(model.snapshot.vocabulary).filter { entry in
            entry.records.contains { match.vocabularyIDs.contains($0.id) }
        }
    }
    private var expressions: [WritingExpression] { model.snapshot.writing.filter { match.writingIDs.contains($0.id) } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(words) { word in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(word.lemma).font(.headline)
                            Spacer()
                            Button {
                                Task { await model.favoriteVocabulary(ids: word.records.map(\.id), value: !word.isFavorite(model.snapshot.favoriteVocabulary)) }
                            } label: { Image(systemName: word.isFavorite(model.snapshot.favoriteVocabulary) ? "star.fill" : "star") }
                                .accessibilityLabel(word.isFavorite(model.snapshot.favoriteVocabulary) ? "取消收藏" : "收藏词汇")
                            MasteryButton(key: "word:" + word.id)
                        }
                        ForEach(word.phonetics, id: \.self) { Text($0).foregroundStyle(.secondary) }
                        ForEach(word.senses) { sense in
                            ForEach(sense.englishDefinitions, id: \.self) { definition in
                                Text(definition).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Text((sense.partOfSpeech.map { $0 + " · " } ?? "") + sense.meaning)
                        }
                    }
                }
                ForEach(expressions) { expression in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(expression.expression).font(.headline); Spacer()
                            Button {
                                Task { await model.favorite(expression.id, kind: .writing, value: !model.snapshot.favoriteWriting.contains(expression.id)) }
                            } label: { Image(systemName: model.snapshot.favoriteWriting.contains(expression.id) ? "star.fill" : "star") }
                                .accessibilityLabel(model.snapshot.favoriteWriting.contains(expression.id) ? "取消收藏" : "收藏表达")
                            MasteryButton(key: "writing:" + expression.id)
                        }
                        Text(expression.meaning)
                    }
                }
            }.padding(18).frame(minWidth: 240, maxWidth: 340, alignment: .leading)
        }.frame(maxHeight: 420)
    }
}

private struct FigurePreview: View {
    let image: UIImage
    var body: some View {
        Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("原文配图")
    }
}

struct OriginalFigure: View {
    let article: Article
    @State private var expanded = false
    var body: some View {
        Group {
            if let image {
                Button { expanded = true } label: { FigurePreview(image: image) }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $expanded) {
                        NavigationStack {
                            FigurePreview(image: image)
                                .toolbar { Button("完成") { expanded = false } }
                        }
                    }
            }
        }
    }
    private var image: UIImage? {
        guard article.kind == .original else { return nil }
        if let encoded = article.imageBase64, let data = Data(base64Encoded: encoded),
           let source = CGImageSourceCreateWithData(data as CFData, nil),
           let preview = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: 2200
           ] as CFDictionary) {
            return UIImage(cgImage: preview)
        } else if let url = Bundle.main.url(forResource: article.id, withExtension: "png") {
            return UIImage(contentsOfFile: url.path)
        }
        return nil
    }
}
