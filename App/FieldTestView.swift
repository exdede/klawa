#if DEBUG
import SwiftUI
import UIKit
import WebKit

/// Test screen for CI (`-fieldTest <scenario>`): one kind of text field at a time, so the simulator
/// can show which keyboard iOS picks for it. Not in release builds.
struct FieldTestView: UIViewControllerRepresentable {
    let scenario: String

    static var requested: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-fieldTest"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    func makeUIViewController(context: Context) -> UIViewController { FieldTestController(scenario: scenario) }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

private final class FieldTestController: UIViewController {
    private let scenario: String

    init(scenario: String) {
        self.scenario = scenario
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func field(_ id: String, _ setUp: (UITextField) -> Void = { _ in }) -> UITextField {
        let f = UITextField()
        f.accessibilityIdentifier = id
        f.placeholder = id
        f.borderStyle = .roundedRect
        f.heightAnchor.constraint(equalToConstant: 44).isActive = true
        setUp(f)
        return f
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let title = UILabel()
        title.text = scenario
        let password = { self.field("password") { $0.isSecureTextEntry = true; $0.textContentType = .password } }
        var fields: [UIView]
        switch scenario {
        case "ascii": fields = [field("target") { $0.keyboardType = .asciiCapable }]
        case "email": fields = [field("target") { $0.keyboardType = .emailAddress }]
        case "url": fields = [field("target") { $0.keyboardType = .URL }]
        case "username": fields = [field("target") { $0.textContentType = .username }]
        case "loginForm": fields = [field("target") { $0.textContentType = .username }, password()]
        case "loginFormEmail":
            fields = [field("target") { $0.textContentType = .username; $0.keyboardType = .emailAddress }, password()]
        case "loginFormAscii":
            fields = [field("target") { $0.keyboardType = .asciiCapable; $0.autocorrectionType = .no }, password()]
        case "loginFormUntyped": fields = [field("target"), field("password") { $0.isSecureTextEntry = true }]
        case "password": fields = [field("target") { $0.isSecureTextEntry = true }]
        case "web", "webLogin":
            let web = WKWebView()
            web.heightAnchor.constraint(equalToConstant: 200).isActive = true
            let inputs = scenario == "web" ? "<input aria-label=target name=q>"
                : "<input aria-label=target name=username autocomplete=username><br><br><input type=password name=password autocomplete=current-password>"
            web.loadHTMLString("<meta name=viewport content='width=device-width'><form action=/login method=post>\(inputs)</form>",
                               baseURL: URL(string: "https://example.com/login"))
            fields = [web]
        default: fields = [field("target")]
        }
        let stack = UIStackView(arrangedSubviews: [title] + fields)
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16),
        ])
    }
}
#endif
