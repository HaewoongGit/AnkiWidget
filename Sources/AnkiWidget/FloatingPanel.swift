import AppKit
import SwiftUI

final class FloatingPanel: NSPanel {
    init<Content: View>(contentView: Content) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 260),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false

        let hostingView = NSHostingView(rootView: contentView)
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        self.contentView = hostingView

        positionBottomRight()
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    func positionBottomRight(margin: CGFloat = 16) {
        let targetScreen = NSScreen.screens.first(where: { Self.isBuiltIn($0) })
            ?? NSScreen.screens.first
            ?? NSScreen.main
        guard let screen = targetScreen else { return }
        let visible = screen.visibleFrame
        let x = visible.maxX - frame.width - margin
        let y = visible.minY + margin
        setFrameOrigin(NSPoint(x: x, y: y))
    }

    private static func isBuiltIn(_ screen: NSScreen) -> Bool {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return false
        }
        return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0
    }
}
