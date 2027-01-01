// What Apple Intelligence says a skill does, in a card of its own on top of the skill's other facts.

import AppKit
import SwiftUI

/// The card. It's there as soon as the page opens, with lines where the words will be, so nothing
/// has to make room later than it can be seen.
final class InsightCard: NSView {
    private let model = InsightModel()
    private lazy var host = NSHostingView(rootView: InsightText(model: model))
    private lazy var height = heightAnchor.constraint(equalToConstant: 0)
    private static let margin: CGFloat = 14

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.borderWidth = 1
        layer?.masksToBounds = true
        translatesAutoresizingMaskIntoConstraints = false
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            height,
            host.topAnchor.constraint(equalTo: topAnchor, constant: Self.margin),
            host.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.margin),
            host.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.margin),
            host.heightAnchor.constraint(equalToConstant: 400)   // the card's edge cuts it, not its own
        ])
        isHidden = true
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func updateLayer() {
        layer?.borderColor = Theme.outline.cgColor
        layer?.backgroundColor = Theme.page.cgColor
    }
    override var wantsUpdateLayer: Bool { true }

    /// Waits for the words.
    func wait() {
        model.start(nil, quick: false)
        height.constant = InsightText.height(of: nil) + Self.margin * 2
        isHidden = false
    }

    /// Brings the words in. `quick`: they were there already, so there was nothing to wait for.
    func say(_ text: String, quick: Bool) {
        guard model.text != text || isHidden else { return }
        let tall = InsightText.height(of: text) + Self.margin * 2
        model.start(text, quick: quick)
        move(quick || isHidden) { [self] in
            isHidden = false
            height.constant = tall
        }
    }

    func leave() {
        guard !isHidden else { return }
        move(false) { [self] in isHidden = true }
    }

    /// The cards below follow.
    private func move(_ atOnce: Bool, _ change: @escaping () -> Void) {
        guard !atOnce, window != nil, Animation.flow != nil else { return change() }
        superview?.superview?.layoutSubtreeIfNeeded()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
            context.allowsImplicitAnimation = true
            change()
            superview?.superview?.layoutSubtreeIfNeeded()
        }
    }
}

@MainActor @Observable
private final class InsightModel {
    var text: String?
    /// How much of the text's arrival is done, 0 to 1.
    var arrived = 0.0

    func start(_ text: String?, quick: Bool) {
        arrived = 0
        self.text = text
        guard text != nil else { return }
        guard Animation.flow != nil else { return arrived = 1 }
        DispatchQueue.main.async {                           // drawn once as it starts, or there is nothing to move from
            withAnimation(.linear(duration: quick ? 0.7 : 1).delay(quick ? 0.2 : 0)) { self.arrived = 1 }
        }
    }
}

private struct InsightText: View {
    let model: InsightModel
    @State private var breath = false

    private static let font = NSFont.skelf(13.5), gap: CGFloat = 10, icon: CGFloat = 14
    private static let column: CGFloat = 248 - icon - gap
    private static let spacing: CGFloat = 3

    static func height(of text: String?) -> CGFloat {
        guard let text else { return 18 * 3 }
        let controller = NSHostingController(rootView: words(text))
        return max(18, controller.sizeThatFits(in: CGSize(width: column, height: 1000)).height.rounded(.up))
    }

    /// The text, every word a piece of its own. Its lines are broken here: left to SwiftUI, one can
    /// come out a little wider than the column.
    private static func words(_ text: String) -> some View {
        let lines = Rag.lines(of: NSAttributedString(string: text, attributes: [.font: font]), in: column)
            .map { $0.split(separator: " ").map(String.init) }
        let count = lines.reduce(0) { $0 + $1.count }
        var whole = Text(verbatim: ""), place = 0
        for (row, line) in lines.enumerated() {
            for (at, word) in line.enumerated() {
                let after = at < line.count - 1 ? " " : row < lines.count - 1 ? "\n" : ""
                let piece = Text(verbatim: word + after).customAttribute(Word(place: place, of: count))
                whole = Text("\(whole)\(piece)")
                place += 1
            }
        }
        return whole.font(Font(font)).lineSpacing(spacing).fixedSize()
    }

    var body: some View {
        HStack(alignment: .top, spacing: Self.gap) {
            Image(icon: .sparkles, Self.icon)
                .padding(.top, 2)
                .opacity(model.text == nil && breath ? 0.35 : 1)
            ZStack(alignment: .topLeading) {
                lines
                if let text = model.text {
                    Self.words(text).textRenderer(Arriving(done: model.arrived))
                        .accessibilityLabel("Apple Intelligence: \(text)")
                }
            }
        }
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            guard Animation.flow != nil else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { breath = true }
        }
    }

    /// Where the words will be. They go as the words come, line after line.
    private var lines: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(0..<3) { line in
                Capsule().fill(Color.ink.opacity(0.1))
                    .frame(width: Self.column * [1, 0.9, 0.56][line], height: 8)
                    .opacity(model.text == nil ? (breath ? 0.55 : 1) : 0)
                    .blur(radius: model.text == nil ? 0 : 6)
                    .animation(Animation.flow == nil ? nil : .easeOut(duration: 0.35).delay(Double(line) * 0.1), value: model.text == nil)
            }
        }
        .padding(.top, 5)
        .accessibilityHidden(true)
    }
}

private struct Word: TextAttribute {
    let place: Int
    let of: Int
}

/// The words come up into focus one after the other, as they'd be said.
private struct Arriving: TextRenderer {
    var done: Double
    var animatableData: Double { get { done } set { done = newValue } }
    var displayPadding: EdgeInsets { EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10) }
    /// How much of the whole time one word takes.
    private static let share = 0.38

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            guard done < 1 else {
                context.draw(line)
                continue
            }
            for run in line {
                let word = run[Word.self]
                let start = Double(word?.place ?? 0) / Double(max(1, word?.of ?? 1)) * (1 - Self.share)
                let left = pow(1 - min(1, max(0, (done - start) / Self.share)), 3)
                guard left < 1 else { continue }
                var ink = context
                ink.opacity = 1 - left
                ink.translateBy(x: 0, y: left * 6)
                if left > 0.01 { ink.addFilter(.blur(radius: left * 6)) }
                ink.draw(run)
            }
        }
    }
}
