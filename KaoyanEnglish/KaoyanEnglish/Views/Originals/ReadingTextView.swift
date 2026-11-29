import ImageIO
import SwiftUI
import UIKit

struct ReadingSelection: Identifiable {
    let id = UUID()
    let match: ReadingMatch
    let rect: CGRect
    let edge: Edge
}

enum ReadingDetailRoute: Hashable {
    case vocabulary(String)
    case writing(String)

    @ViewBuilder var destination: some View {
        switch self {
        case .vocabulary(let id): VocabularyDetailView(id: id)
        case .writing(let id): WritingDetailView(id: id)
        }
    }
}

struct ReadingTextView: View {
    let article: Article
    var isTitle = false
    let openDetail: (ReadingDetailRoute) -> Void
    @AppStorage("tapToCollectWhileReading") private var quickMode = false
    var body: some View {
        if isTitle {
            passage(ReadingLayout.prose(article.title))
        } else {
            Toggle("点词即收", isOn: $quickMode).font(.subheadline)
            let blocks = ReadingLayout.blocks(for: article)
            ForEach(blocks.indices, id: \.self) { index in
                switch blocks[index] {
                case .text(let text):
                    passage(text)
                case .figure(let index):
                    if let figure = article.figures?[index] {
                        OriginalFigure(encodedImage: figure.imageBase64, label: figure.label ?? "原文配图")
                    }
                }
            }
        }
    }

    private func passage(_ text: String) -> some View {
        SelectablePassage(article: article, text: text, isTitle: isTitle, quickMode: quickMode, openDetail: openDetail)
    }
}

private struct SelectablePassage: View {
    @EnvironmentObject private var model: LibraryViewModel
    let article: Article
    let text: String
    let isTitle: Bool
    let quickMode: Bool
    let openDetail: (ReadingDetailRoute) -> Void
    @State private var selection: ReadingSelection?
    @State private var draft: Vocabulary?
    var body: some View {
        ReadingText(text: text, isTitle: isTitle, quickMode: quickMode, matches: ReadingMatches.find(in: text, vocabulary: model.snapshot.vocabulary, writing: model.snapshot.writing)) { item in
            selection = item
        } add: { expression, sentence, quick in
            let word = Vocabulary(id: UUID().uuidString.lowercased(), expression: expression, meaning: "",
                               sourceArticleIds: [article.id], originalSentence: isTitle ? article.title : sentence, topics: article.theme.map { [$0] })
            if quick { Task { await model.quickCollect(word) } } else { draft = word }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .popover(item: $selection, attachmentAnchor: .rect(.rect(selection?.rect ?? .zero)), arrowEdge: selection?.edge ?? .bottom) { item in
            ReadingLookup(match: item.match) { route in
                selection = nil
                openDetail(route)
            }
            .presentationCompactAdaptation(.popover)
        }
        .sheet(item: $draft) { VocabularyEditor(initial: $0, isNew: true) }
    }
}

private struct ReadingText: UIViewRepresentable {
    let text: String
    let isTitle: Bool
    let quickMode: Bool
    let matches: [ReadingMatch]
    let tapped: (ReadingSelection) -> Void
    let add: (String, String, Bool) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.accessibilityIdentifier = isTitle ? "articleTitleText" : "articleBodyText"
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
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: isTitle ? .title2 : .callout)
        let font = UIFont(descriptor: isTitle ? descriptor.withSymbolicTraits(.traitBold) ?? descriptor : descriptor, size: 0)
        let content = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: UIColor.label, .paragraphStyle: style])
        for (index, match) in matches.enumerated() {
            content.addAttributes([.link: URL(string: "kaoyan-lookup://entry/\(index)")!,
                                   .underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDash.rawValue,
                                   .underlineColor: UIColor.systemGray, .foregroundColor: UIColor.label], range: match.range)
        }
        if quickMode {
            for range in ReadingMatches.unmarkedWords(in: text, excluding: matches) {
                content.addAttribute(.link, value: URL(string: "kaoyan-collect://word")!, range: range)
            }
        }
        view.linkTextAttributes = [.foregroundColor: UIColor.label]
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
            if URL.scheme == "kaoyan-collect" {
                if interaction == .invokeDefaultAction, parent.quickMode,
                   let (phrase, sentence) = selectedText(textView, range: characterRange) {
                    parent.add(phrase, sentence, true)
                }
                return false
            }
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
        private func selectedText(_ textView: UITextView, range: NSRange) -> (String, String)? {
            let source = textView.text as NSString
            guard range.length > 0, NSMaxRange(range) <= source.length else { return nil }
            let phrase = source.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !phrase.isEmpty else { return nil }
            var contextRange = range
            source.enumerateSubstrings(in: source.paragraphRange(for: range), options: .bySentences) { _, sentence, _, _ in
                if NSIntersectionRange(range, sentence).length > 0 { contextRange = NSUnionRange(contextRange, sentence) }
            }
            let context = source.substring(with: contextRange)
            return (phrase, context)
        }
        func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard let (phrase, context) = selectedText(textView, range: range) else { return nil }
            let quick = UIAction(title: "快速收词", image: UIImage(systemName: "plus.circle")) { [weak self] _ in
                self?.parent.add(phrase, context, true)
            }
            let action = UIAction(title: "编辑后收词", image: UIImage(systemName: "text.badge.plus")) { [weak self] _ in
                self?.parent.add(phrase, context, false)
            }
            return UIMenu(children: [quick, action] + suggestedActions)
        }
    }
}

private struct ReadingLookup: View {
    @EnvironmentObject private var model: LibraryViewModel
    let match: ReadingMatch
    let openDetail: (ReadingDetailRoute) -> Void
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
                        ForEach(word.senses) { sense in
                            PronunciationLines(records: sense.records, lemma: word.lemma)
                            ForEach(sense.englishDefinitions, id: \.self) { definition in
                                Text(definition).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Text(sense.meaning)
                            if sense.records.contains(where: { $0.glossSource == "apple-translation" }) { Text("系统参考译文").font(.caption).foregroundStyle(.secondary) }
                            if #available(iOS 18.0, *), let pending = sense.records.first(where: { $0.glossSource == "pending" }) {
                                TranslateSavedWord(word: pending)
                            }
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
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Spacer()
                if words.count + expressions.count == 1 {
                    if let word = words.first {
                        Button { openDetail(.vocabulary(word.id)) } label: { detailLabel("单词详情") }
                    } else if let expression = expressions.first {
                        Button { openDetail(.writing(expression.id)) } label: { detailLabel("表达详情") }
                    }
                } else if !words.isEmpty || !expressions.isEmpty {
                    Menu {
                        ForEach(words) { word in
                            Button("词汇 · " + word.lemma) { openDetail(.vocabulary(word.id)) }
                        }
                        ForEach(expressions) { expression in
                            Button("写作 · " + expression.expression) { openDetail(.writing(expression.id)) }
                        }
                    } label: { detailLabel("查看详情") }
                }
            }
            .padding(.horizontal, 18)
            .background(.bar)
        }
        .frame(maxHeight: 420)
    }

    private func detailLabel(_ title: String) -> some View {
        HStack(spacing: 5) {
            Text(title)
            Image(systemName: "forward.end.fill").accessibilityHidden(true)
        }
        .font(.subheadline.weight(.semibold))
        .frame(minHeight: 44)
    }
}

private struct FigurePreview: View {
    let image: UIImage
    let label: String
    var body: some View {
        Image(uiImage: image).resizable().scaledToFit().accessibilityLabel(label)
    }
}

struct OriginalFigure: View {
    let encodedImage: String?
    var bundledArticleId: String? = nil
    var label = "原文配图"
    @State private var expanded = false
    var body: some View {
        Group {
            if let image {
                Button { expanded = true } label: { FigurePreview(image: image, label: label) }
                    .buttonStyle(.plain)
                    .sheet(isPresented: $expanded) {
                        NavigationStack {
                            FigurePreview(image: image, label: label)
                                .toolbar { Button("完成") { expanded = false } }
                        }
                    }
            }
        }
    }
    private var image: UIImage? {
        if let encoded = encodedImage, let data = Data(base64Encoded: encoded),
           let source = CGImageSourceCreateWithData(data as CFData, nil),
           let preview = CGImageSourceCreateThumbnailAtIndex(source, 0, [
               kCGImageSourceCreateThumbnailFromImageAlways: true,
               kCGImageSourceCreateThumbnailWithTransform: true,
               kCGImageSourceThumbnailMaxPixelSize: 2200
           ] as CFDictionary) {
            return UIImage(cgImage: preview)
        } else if let bundledArticleId, let url = Bundle.main.url(forResource: bundledArticleId, withExtension: "png") {
            return UIImage(contentsOfFile: url.path)
        }
        return nil
    }
}


@available(iOS 18.0, *)
struct TranslateSavedWord: View {
    @EnvironmentObject private var model: LibraryViewModel
    let word: Vocabulary
    var body: some View {
        Button("补上系统译文") { model.requestTranslation(word) }
    }
}
