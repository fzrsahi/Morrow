import ApplicationServices
import XCTest
@testable import Morrow

final class NowPlayingAutomationPermissionTests: XCTestCase {
    func testDetermineAutomationPermissionPassesLiveBundleIdentifierDescriptor() {
        let targets = ["com.spotify.client", "com.apple.Music"]

        for _ in 0..<50 {
            autoreleasepool {
                for target in targets {
                    var seenTarget: String?
                    let status = NowPlayingManager.determineAutomationPermission(
                        forBundleIdentifier: target
                    ) { ptr in
                        XCTAssertEqual(ptr.pointee.descriptorType, DescType(typeApplicationBundleID))
                        XCTAssertNotNil(ptr.pointee.dataHandle)

                        let size = AEGetDescDataSize(ptr)
                        XCTAssertGreaterThan(size, 0)
                        var bytes = [UInt8](repeating: 0, count: Int(size))
                        let readStatus = AEGetDescData(ptr, &bytes, size)
                        XCTAssertEqual(readStatus, OSErr(noErr))
                        seenTarget = String(decoding: bytes, as: UTF8.self)
                        return noErr
                    }

                    XCTAssertEqual(status, noErr)
                    XCTAssertEqual(seenTarget, target)
                }
            }
        }
    }

    func testDetermineAutomationPermissionReturnsCallbackStatus() {
        let expectedStatus: OSStatus = OSStatus(errAEEventNotPermitted)
        let status = NowPlayingManager.determineAutomationPermission(
            forBundleIdentifier: "com.spotify.client"
        ) { _ in
            expectedStatus
        }

        XCTAssertEqual(status, expectedStatus)
    }
}
