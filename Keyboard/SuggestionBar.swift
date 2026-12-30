import UIKit
import KlawaCore

/// Strip above the keys: three suggestion slots like iOS (best in the middle), or the
/// emoji search query with matching emoji.
final class SuggestionBar: UIView {
    var onSlot: ((Int) -> Void)?
    var onEmoji: ((String) -> Void)?
    var onCloseSearch: (() -> Void)?
    var onClipboard: (() -> Void)?
    var onSnippets: (() -> Void)?
    var onTranslate: (() -> Void)?
    var onTranslationTap: (() -> Void)?
    var onLayout: (() -> Void)?
    var onNoticeAction: (() -> Void)?
    var layoutName: LayoutName {
        get { layoutButton.layoutName }
        set { layoutButton.layoutName = newValue }
    }

    private let slots = UIStackView()
    private let slotRow = UIStackView()
    private var slotLabels: [UILabel] = []
    private var texts: [String?] = []
    private var highlighted: Int?
    /// Slot under the finger; the bar handles slot touches itself, so a tap anywhere in a slot's
    /// third of the bar counts, even if the finger slides a bit.
    private var pressedSlot: Int?
    private let search = UIStackView()
    private let queryLabel = UILabel()
    private let results = UIScrollView()
    private let resultsStack = UIStackView()
    private lazy var layoutButton: LayoutButton = LayoutButton { [weak self] in self?.onLayout?() }
    private let noticeRow = UIStackView()
    private let noticeLabel = UILabel()
    private let noticeButton = UIButton(type: .system)
    private let translateRow = UIStackView()
    private let translateSource = UILabel()
    private let translateResult = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = KeyStyle.touchable
        slots.distribution = .fillEqually
        slots.spacing = 4
        slotRow.addArrangedSubview(icon("clipboard", label: "Schowek") { [weak self] in self?.onClipboard?() })
        slotRow.addArrangedSubview(icon("text.bubble", label: "Szybkie teksty") { [weak self] in self?.onSnippets?() })
        let translate = icon("translate", label: "Tłumacz") { [weak self] in self?.onTranslate?() }
        translate.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: 15), forImageIn: .normal) // the widest symbol
        slotRow.addArrangedSubview(translate)
        slotRow.setCustomSpacing(4, after: translate)
        slotRow.addArrangedSubview(layoutButton)
        slotRow.setCustomSpacing(4, after: layoutButton)
        slotRow.addArrangedSubview(slots)
        for _ in 0..<3 {
            let l = UILabel()
            l.font = .systemFont(ofSize: 17)
            l.textColor = KeyStyle.barText
            l.lineBreakMode = .byTruncatingMiddle
            l.adjustsFontSizeToFitWidth = true // long Polish words shrink a bit before they get cut
            l.minimumScaleFactor = 0.75
            l.textAlignment = .center
            l.layer.cornerRadius = 8
            l.layer.cornerCurve = .continuous
            l.clipsToBounds = true
            slotLabels.append(l)
            slots.addArrangedSubview(l)
        }

        queryLabel.font = .systemFont(ofSize: 16)
        queryLabel.widthAnchor.constraint(equalToConstant: 110).isActive = true
        resultsStack.spacing = 2
        resultsStack.translatesAutoresizingMaskIntoConstraints = false
        results.showsHorizontalScrollIndicator = false
        results.delaysContentTouches = false
        results.addSubview(resultsStack)
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        close.tintColor = .secondaryLabel
        close.widthAnchor.constraint(equalToConstant: 40).isActive = true
        close.addAction(UIAction { [weak self] _ in self?.onCloseSearch?() }, for: .touchUpInside)
        search.spacing = 6
        [queryLabel, results, close].forEach { search.addArrangedSubview($0) }
        search.isHidden = true

        translateSource.font = .systemFont(ofSize: 12)
        translateSource.textColor = .secondaryLabel
        translateSource.lineBreakMode = .byTruncatingHead
        translateResult.font = .systemFont(ofSize: 16)
        translateResult.lineBreakMode = .byTruncatingHead
        let texts = UIStackView(arrangedSubviews: [translateSource, translateResult])
        texts.axis = .vertical
        let closeTranslate = UIButton(type: .system)
        closeTranslate.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal)
        closeTranslate.tintColor = .secondaryLabel
        closeTranslate.widthAnchor.constraint(equalToConstant: 40).isActive = true
        closeTranslate.addAction(UIAction { [weak self] _ in self?.onCloseSearch?() }, for: .touchUpInside)
        translateRow.spacing = 6
        [texts, closeTranslate].forEach { translateRow.addArrangedSubview($0) }
        translateRow.isHidden = true

        let check = UIImageView(image: UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16)))
        check.tintColor = .secondaryLabel
        check.contentMode = .center
        check.setContentHuggingPriority(.required, for: .horizontal)
        check.setContentCompressionResistancePriority(.required, for: .horizontal)
        noticeLabel.font = .systemFont(ofSize: 15)
        noticeLabel.textColor = KeyStyle.barText
        noticeLabel.adjustsFontSizeToFitWidth = true
        noticeLabel.minimumScaleFactor = 0.75
        noticeButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        noticeButton.setTitleColor(.label, for: .normal)
        noticeButton.backgroundColor = KeyStyle.letterKey
        noticeButton.layer.cornerRadius = 8
        noticeButton.layer.cornerCurve = .continuous
        noticeButton.widthAnchor.constraint(equalToConstant: 84).isActive = true
        noticeButton.addAction(UIAction { [weak self] _ in self?.onNoticeAction?() }, for: .touchUpInside)
        noticeRow.spacing = 8
        noticeRow.isLayoutMarginsRelativeArrangement = true
        noticeRow.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 0)
        [check, noticeLabel, noticeButton].forEach { noticeRow.addArrangedSubview($0) }
        noticeRow.isHidden = true

        for v in [slotRow, search, translateRow, noticeRow] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: topAnchor, constant: 4),
                v.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
                v.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
                v.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            ])
        }
        NSLayoutConstraint.activate([
            resultsStack.topAnchor.constraint(equalTo: results.contentLayoutGuide.topAnchor),
            resultsStack.bottomAnchor.constraint(equalTo: results.contentLayoutGuide.bottomAnchor),
            resultsStack.leadingAnchor.constraint(equalTo: results.contentLayoutGuide.leadingAnchor),
            resultsStack.trailingAnchor.constraint(equalTo: results.contentLayoutGuide.trailingAnchor),
            resultsStack.heightAnchor.constraint(equalTo: results.frameLayoutGuide.heightAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    private func icon(_ symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: symbol), for: .normal)
        b.tintColor = .secondaryLabel
        b.accessibilityLabel = label
        b.backgroundColor = KeyStyle.touchable
        b.widthAnchor.constraint(equalToConstant: 34).isActive = true
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }

    private func slot(at p: CGPoint) -> Int? {
        guard !slotRow.isHidden, bounds.insetBy(dx: 0, dy: -20).contains(p) else { return nil }
        let x = convert(p, to: slots).x
        guard x >= 0, x <= slots.bounds.width, slots.bounds.width > 0 else { return nil }
        return min(2, Int(x / (slots.bounds.width / 3)))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        pressedSlot = slot(at: t.location(in: self)).flatMap { texts.indices.contains($0) && texts[$0] != nil ? $0 : nil }
        paint()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if !translateRow.isHidden { return onTranslationTap?() ?? () }
        let picked = pressedSlot
        pressedSlot = nil
        paint()
        if let picked, let t = touches.first, bounds.insetBy(dx: -10, dy: -30).contains(t.location(in: self)) {
            onSlot?(picked)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        pressedSlot = nil
        paint()
    }

    private func paint() {
        for (i, l) in slotLabels.enumerated() {
            l.backgroundColor = i == pressedSlot ? KeyStyle.pressedKey : (i == highlighted ? KeyStyle.letterKey : KeyStyle.touchable)
        }
    }

    private func reveal(_ row: UIView) {
        for v in [slotRow, search, translateRow, noticeRow] as [UIView] { v.isHidden = v !== row }
    }

    /// One line instead of the suggestions, with a button when it can be taken back.
    func showNotice(_ text: String, action: String?) {
        let new = noticeRow.isHidden
        reveal(noticeRow)
        noticeLabel.text = text
        noticeButton.setTitle(action, for: .normal)
        noticeButton.isHidden = action == nil
        guard new else { return }
        UIAccessibility.post(notification: .announcement, argument: text)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        noticeRow.alpha = 0
        noticeRow.transform = CGAffineTransform(translationX: 0, y: 6)
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.noticeRow.alpha = 1
            self.noticeRow.transform = .identity
        }
    }

    /// `highlighted`: the slot space will pick (autocorrect), drawn like a key.
    func show(_ texts: [String?], highlighted: Int?) {
        reveal(slotRow)
        self.texts = (0..<3).map { $0 < texts.count ? texts[$0] : nil }
        self.highlighted = highlighted
        for (l, text) in zip(slotLabels, self.texts) { l.text = text }
        paint()
    }

    /// Translator: what is typed (small) and its translation; tapping the bar inserts the translation.
    func showTranslate(direction: String, query: String, result: String) {
        reveal(translateRow)
        translateSource.text = direction + "  " + query + "▏"
        translateResult.text = result.isEmpty ? "Pisz, tłumaczenie pojawi się tutaj" : result
        translateResult.textColor = result.isEmpty ? .tertiaryLabel : .label
    }

    func showSearch(query: String, emoji: [String]) {
        reveal(search)
        queryLabel.text = "🔍 " + query + "▏"
        resultsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for e in emoji {
            let b = UIButton(type: .custom)
            b.setTitle(e, for: .normal)
            b.titleLabel?.font = .systemFont(ofSize: 28)
            b.widthAnchor.constraint(equalToConstant: 40).isActive = true
            b.addAction(UIAction { [weak self] _ in self?.onEmoji?(e) }, for: .touchUpInside)
            resultsStack.addArrangedSubview(b)
        }
        results.contentOffset = .zero
    }
}
