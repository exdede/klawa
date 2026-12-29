import UIKit
import KlawaCore

/// Switches QWERTY and Colemak from the bar and shows which one is on.
final class LayoutButton: UIControl {
    /// Three drafts for the owner to pick from; the chosen one stays.
    enum Look: String { case toggle, keycap, symbol }

    var layoutName = LayoutName.qwerty { didSet { if layoutName != oldValue { update(animated: window != nil) } } }

    private let look: Look
    private let box = UIView()
    private let knob = UIView()
    private let first = UILabel()
    private let second = UILabel()
    private let icon = UIImageView()

    static let width: CGFloat = 44

    init(look: Look, action: @escaping () -> Void) {
        self.look = look
        super.init(frame: .zero)
        backgroundColor = KeyStyle.touchable
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Układ klawiszy"
        addAction(UIAction { _ in action() }, for: .touchUpInside)
        for l in [first, second] {
            l.textAlignment = .center
            l.font = .systemFont(ofSize: 12, weight: .semibold)
        }
        for v in [box, icon] as [UIView] {
            v.isUserInteractionEnabled = false
            addSubview(v)
        }
        for v in [knob, first, second] as [UIView] { box.addSubview(v) }
        icon.contentMode = .center
        icon.tintColor = .secondaryLabel
        switch look {
        case .toggle:
            first.text = "Q"
            second.text = "C"
            box.backgroundColor = KeyStyle.track
            knob.backgroundColor = KeyStyle.knob
        case .keycap:
            first.font = .systemFont(ofSize: 11, weight: .semibold)
            box.backgroundColor = KeyStyle.letterKey
        case .symbol:
            icon.image = UIImage(systemName: "keyboard", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15))
            first.font = .systemFont(ofSize: 8.5, weight: .medium)
        }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: LayoutButton, _: UITraitCollection) in view.setNeedsLayout() }
        update(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: Self.width, height: UIView.noIntrinsicMetric) }

    override var isHighlighted: Bool {
        didSet { box.alpha = isHighlighted ? 0.5 : 1; icon.alpha = isHighlighted ? 0.4 : 1 }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let mid = bounds.midY
        switch look {
        case .toggle:
            box.frame = CGRect(x: 2, y: mid - 12, width: bounds.width - 4, height: 24)
            box.layer.cornerRadius = 7
            let half = (box.bounds.width - 4) / 2
            first.frame = CGRect(x: 2, y: 2, width: half, height: 20)
            second.frame = first.frame.offsetBy(dx: half, dy: 0)
            knob.frame = layoutName == .qwerty ? first.frame : second.frame
            knob.layer.cornerRadius = 5
            shadow(knob, radius: 5)
        case .keycap:
            box.frame = CGRect(x: 4, y: mid - 12, width: bounds.width - 8, height: 24)
            box.layer.cornerRadius = 6
            first.frame = box.bounds
            shadow(box, radius: 6)
        case .symbol:
            icon.frame = CGRect(x: 0, y: mid - 15, width: bounds.width, height: 18)
            box.frame = CGRect(x: 0, y: mid + 3, width: bounds.width, height: 11)
            first.frame = box.bounds
        }
        [box, knob].forEach { $0.layer.cornerCurve = .continuous }
    }

    private func shadow(_ v: UIView, radius: CGFloat) {
        v.layer.shadowColor = UIColor.black.cgColor
        v.layer.shadowOffset = CGSize(width: 0, height: 1)
        v.layer.shadowRadius = 0
        v.layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0 : 0.15
        v.layer.shadowPath = UIBezierPath(roundedRect: v.bounds, cornerRadius: radius).cgPath
    }

    private func update(animated: Bool) {
        accessibilityValue = layoutName.title
        let changes = { [self] in
            switch look {
            case .toggle:
                first.textColor = layoutName == .qwerty ? .label : .secondaryLabel
                second.textColor = layoutName == .colemak ? .label : .secondaryLabel
                setNeedsLayout()
                layoutIfNeeded()
            case .keycap:
                first.text = layoutName == .qwerty ? "QWE" : "COL"
                first.textColor = KeyStyle.barText
            case .symbol:
                first.text = layoutName.title
                first.textColor = .secondaryLabel
            }
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return changes() }
        if look == .toggle {
            UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: .allowUserInteraction, animations: changes)
        } else {
            UIView.transition(with: box, duration: 0.25, options: [look == .keycap ? .transitionFlipFromBottom : .transitionCrossDissolve, .allowUserInteraction],
                              animations: changes)
        }
    }
}
