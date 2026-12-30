import UIKit
import KlawaCore

/// Switches QWERTY and Colemak from the bar: a small slider whose lit letter is the layout in use.
final class LayoutButton: UIControl {
    var layoutName = LayoutName.qwerty { didSet { if layoutName != oldValue { update(animated: window != nil) } } }

    private let track = UIView()
    private let knob = UIView()
    private let qwerty = UILabel()
    private let colemak = UILabel()

    init(action: @escaping () -> Void) {
        super.init(frame: .zero)
        backgroundColor = KeyStyle.touchable
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Układ klawiszy"
        addAction(UIAction { _ in action() }, for: .touchUpInside)
        for (label, text) in [(qwerty, "Q"), (colemak, "C")] {
            label.text = text
            label.textAlignment = .center
            label.font = .systemFont(ofSize: 12, weight: .semibold)
        }
        track.isUserInteractionEnabled = false
        track.backgroundColor = KeyStyle.track
        knob.backgroundColor = KeyStyle.knob
        addSubview(track)
        for v in [knob, qwerty, colemak] as [UIView] { track.addSubview(v) }
        for v in [track, knob] { v.layer.cornerCurve = .continuous }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: LayoutButton, _: UITraitCollection) in view.setNeedsLayout() }
        update(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: 44, height: UIView.noIntrinsicMetric) }

    override var isHighlighted: Bool { didSet { track.alpha = isHighlighted ? 0.5 : 1 } }

    override func layoutSubviews() {
        super.layoutSubviews()
        track.frame = CGRect(x: 2, y: bounds.midY - 12, width: bounds.width - 4, height: 24)
        track.layer.cornerRadius = 7
        let half = (track.bounds.width - 4) / 2
        qwerty.frame = CGRect(x: 2, y: 2, width: half, height: 20)
        colemak.frame = qwerty.frame.offsetBy(dx: half, dy: 0)
        knob.frame = layoutName == .qwerty ? qwerty.frame : colemak.frame
        knob.layer.cornerRadius = 5
        knob.layer.shadowColor = UIColor.black.cgColor
        knob.layer.shadowOffset = CGSize(width: 0, height: 1)
        knob.layer.shadowRadius = 0
        knob.layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0 : 0.15
        knob.layer.shadowPath = UIBezierPath(roundedRect: knob.bounds, cornerRadius: 5).cgPath
    }

    private func update(animated: Bool) {
        accessibilityValue = layoutName.title
        let changes = { [self] in
            qwerty.textColor = layoutName == .qwerty ? .label : .secondaryLabel
            colemak.textColor = layoutName == .colemak ? .label : .secondaryLabel
            setNeedsLayout()
            layoutIfNeeded()
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return changes() }
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0, options: .allowUserInteraction, animations: changes)
    }
}
