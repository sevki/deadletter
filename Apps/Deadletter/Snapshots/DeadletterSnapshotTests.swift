import SnapshotPreferences
import SnapshotPreviewsCore
import SwiftUI
import UIKit
import XCTest
@testable import Deadletter

/// Renders each snapshot screen (SnapshotScreen in
/// Sources/Deadletter/SnapshotScreens.swift) with SnapshotPreviews' renderer
/// and attaches it to the test as a PNG named after the screen, the same
/// names the Android test uses. Scripts/snapshots.sh extracts the
/// attachments. Scripts/generate.sh adds this file to the generated project
/// as the DeadletterSnapshotTests target.
///
/// SnapshotPreviews' own SnapshotTest first rotates the window to each
/// preview's orientation. These tests run in a plain test runner with no
/// host app, where iOS 26 refuses the rotation and every render fails, so
/// this calls the renderer directly at the simulator's own orientation, in
/// its Core Animation mode.
final class DeadletterSnapshotTest: XCTestCase {
    @MainActor
    func testScreens() throws {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        window.backgroundColor = .systemBackground
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        var failures: [String] = []
        for screen in SnapshotScreen.allCases {
            // Drawn from the layer tree: drawHierarchy needs the render
            // server, which a test runner without a host app can't reach.
            let view = screen.view.snapshotRenderingMode(.coreAnimation)
            let controller = view.makeExpandingView(layout: .device, window: window)
            var result: SnapshotResult?
            let rendered = expectation(description: screen.rawValue)
            view.snapshot(layout: .device, controller: controller, window: window, async: false) {
                result = $0
                rendered.fulfill()
            }
            wait(for: [rendered], timeout: 30)
            do {
                guard let image = try result?.image.get() else {
                    failures.append("\(screen.rawValue): did not render")
                    continue
                }
                let attachment = XCTAttachment(image: image)
                attachment.name = screen.rawValue
                attachment.lifetime = .keepAlways
                add(attachment)
            } catch {
                failures.append("\(screen.rawValue): \(error)")
            }
        }
        XCTAssert(failures.isEmpty, "screens that failed to render:\n" + failures.joined(separator: "\n"))
    }
}
