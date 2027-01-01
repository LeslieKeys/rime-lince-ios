import UIKit
import SwiftUI
import LinceCore

final class KeyboardViewController: UIInputViewController {
    private let viewModel = KeyboardViewModel()
    private var hostingController: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?

    static let totalKeyboardHeight: CGFloat = 262

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        // Dynamically anchor UIInputViewController height to match preset + optional number row
        let initialHeight = viewModel.totalKeyboardHeight
        let height = view.heightAnchor.constraint(equalToConstant: initialHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        self.heightConstraint = height

        viewModel.onHeightChanged = { [weak self] newHeight in
            guard let self else { return }
            if self.heightConstraint?.constant != newHeight {
                self.heightConstraint?.constant = newHeight
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
            }
        }

        let rootView = KeyboardRootView(viewModel: viewModel)
        let hosting = UIHostingController(rootView: rootView)
        hosting.view.backgroundColor = .clear
        hosting.view.isMultipleTouchEnabled = true
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 16.4, *) {
            hosting.safeAreaRegions = []
        }

        addChild(hosting)
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hosting.didMove(toParent: self)
        self.hostingController = hosting
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        viewModel.attach(to: self)
        heightConstraint?.constant = viewModel.totalKeyboardHeight
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        viewModel.teardown()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        viewModel.handleTextDidChange()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        viewModel.handleMemoryWarning()
    }
}
