import AppKit
import SwiftUI

struct WindowContentAccessibilityLabel: NSViewRepresentable {
    let label: String

    func makeNSView(context: Context) -> WindowAttachmentView {
        WindowAttachmentView(label: label)
    }

    func updateNSView(_ view: WindowAttachmentView, context: Context) {
        view.label = label
        view.labelWindowContent()
    }

    final class WindowAttachmentView: NSView {
        var label: String

        init(label: String) {
            self.label = label
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            labelWindowContent()
        }

        func labelWindowContent() {
            // The native hosting group sits above the SwiftUI accessibility tree.
            window?.contentView?.setAccessibilityLabel(label)
        }
    }
}
