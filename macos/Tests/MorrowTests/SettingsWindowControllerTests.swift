import AppKit
import SwiftUI
import XCTest
@testable import Morrow

@MainActor
final class SettingsWindowControllerTests: XCTestCase {
    func testMakeWindowConfiguresUnifiedToolbarWithoutTitlebarSeparator() {
        let window = SettingsWindowController.makeWindow(
            appState: nil,
            screenSize: NSSize(width: 1440, height: 900)
        )
        defer {
            window.contentView = nil
            window.close()
        }

        XCTAssertTrue(window.styleMask.contains(.fullSizeContentView))
        XCTAssertEqual(window.titleVisibility, .visible)
        XCTAssertEqual(window.toolbarStyle, .unified)
        XCTAssertEqual(window.titlebarSeparatorStyle, .none)
        XCTAssertFalse(window.titlebarAppearsTransparent)
    }

    func testSettingsWindowPreservesUnifiedToolbarAndOmitsTitlebarSeparatorLayers() throws {
        let window = SettingsWindowController.makeWindow(
            appState: nil,
            screenSize: NSSize(width: 1440, height: 900)
        )
        defer {
            window.contentView = nil
            window.close()
        }

        for _ in 0..<4 {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        }

        XCTAssertNotNil(window.toolbar)
        XCTAssertEqual(window.titlebarSeparatorStyle, .none)
        let titlebarHeight = window.frame.height - window.contentLayoutRect.height
        XCTAssertGreaterThanOrEqual(titlebarHeight, 48)

        let themeFrame = try XCTUnwrap(window.contentView?.superview)
        let rootLayer = try XCTUnwrap(themeFrame.layer)
        let separatorLayers = Self.titlebarSeparatorLayers(in: themeFrame, rootLayer: rootLayer)
        XCTAssertTrue(
            separatorLayers.isEmpty,
            "Unexpected horizontal titlebar separator layers: \(separatorLayers)"
        )
    }

    func testShowPageDeepLinksExistingWindow() {
        let controller = SettingsWindowController()
        controller.show()
        defer {
            // The window is private; read it back only to close what this test opened.
            let mirror = Mirror(reflecting: controller)
            (mirror.children.first { $0.label == "window" }?.value as? NSWindow)?.close()
        }

        let pageDidChange = expectation(
            forNotification: SettingsWindowController.selectPageNotification,
            object: nil
        ) { note in
            (note.object as? SettingsPage) == .about
        }
        controller.show(page: .about)
        wait(for: [pageDidChange], timeout: 1)
    }

    func testMakeWindowOpensOnRequestedPage() throws {
        let window = SettingsWindowController.makeWindow(
            appState: nil,
            screenSize: NSSize(width: 1440, height: 900),
            initialPage: .about
        )
        defer {
            window.contentView = nil
            window.close()
        }

        let hostingView = try XCTUnwrap(window.contentView as? NSHostingView<SettingsView>)
        // SettingsView holds the page in @State; read its backing State directly.
        let selectedPage = Mirror(reflecting: hostingView.rootView)
            .children
            .first { $0.label == "_selectedPage" }?
            .value as? State<SettingsPage>
        XCTAssertEqual(selectedPage?.wrappedValue, .about)
    }

    private static func titlebarSeparatorLayers(in rootView: NSView, rootLayer: CALayer) -> [CGRect] {
        var hits: [CGRect] = []

        func inspectTitlebarContainer(_ view: NSView) {
            let className = String(describing: type(of: view))
            if className == "NSTitlebarContainerView" || className == "_NSTitlebarDecorationView" {
                if let layer = view.layer {
                    walkLayers(layer)
                }
            }
            for subview in view.subviews {
                inspectTitlebarContainer(subview)
            }
        }

        func walkLayers(_ layer: CALayer) {
            // Skip child NSView backing layers other than _NSTitlebarDecorationView / CUIWindowFrameLayer
            let delegateName = layer.delegate.map { String(describing: type(of: $0)) }
            let isTitlebarChrome = delegateName == nil
                || delegateName == "NSTitlebarContainerView"
                || delegateName == "_NSTitlebarDecorationView"
                || layer.name == "CUIWindowFrameLayer"
                || String(describing: type(of: layer)).contains("CUIWindowFrameLayer")

            if isTitlebarChrome && !layer.isHidden && layer.opacity > 0 {
                let rect = rootLayer.convert(layer.bounds, from: layer)
                if rect.height > 0 && rect.height <= 4 && rect.width >= 150 {
                    hits.append(rect)
                }
            }

            if isTitlebarChrome {
                for sublayer in layer.sublayers ?? [] {
                    walkLayers(sublayer)
                }
            }
        }

        inspectTitlebarContainer(rootView)
        return hits
    }
}
