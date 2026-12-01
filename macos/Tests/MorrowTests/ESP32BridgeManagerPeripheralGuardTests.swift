import CoreBluetooth
import MorrowCore
import XCTest
@testable import Morrow

@MainActor
final class ESP32BridgeManagerPeripheralGuardTests: XCTestCase {
    private func makeManager(active: UUID,
                             selected: UUID,
                             status: ESP32BridgeStatus = .connected) -> ESP32BridgeManager {
        let manager = ESP32BridgeManager.makeForTesting()
        manager.configureForTesting(status: status,
                                    selectedBuddyIdentifier: selected,
                                    activePeripheralIdentifier: active)
        return manager
    }

    func testActiveIdentityIsAcceptedAndOtherIdentitiesAreIgnored() {
        let active = UUID()
        let stale = UUID()
        let manager = makeManager(active: active, selected: stale)

        XCTAssertEqual(manager.activePeripheralIdentifier, active)
        XCTAssertTrue(manager.isActivePeripheral(active))
        XCTAssertFalse(manager.isActivePeripheral(stale))
        XCTAssertFalse(manager.isActivePeripheral(UUID()))
    }

    func testStaleDisconnectLeavesActivePeripheralUntouched() {
        let active = UUID()
        let stale = UUID()
        let manager = makeManager(active: active, selected: stale)

        manager.handlePeripheralDisconnect(peripheralIdentifier: stale, error: nil)

        XCTAssertEqual(manager.activePeripheralIdentifier, active)
        XCTAssertEqual(manager.status, .connected)
        XCTAssertNil(manager.lastError)
    }

    func testActiveDisconnectClearsPeripheralAndSchedulesReconnect() {
        let active = UUID()
        let newlySelected = UUID()
        let manager = makeManager(active: active, selected: newlySelected)

        manager.handlePeripheralDisconnect(peripheralIdentifier: active, error: nil)

        XCTAssertNil(manager.activePeripheralIdentifier)
        XCTAssertEqual(manager.status, .reconnecting(1))
    }

    func testStaleConnectFailureDoesNotTouchActivePeripheral() {
        let active = UUID()
        let stale = UUID()
        let manager = makeManager(active: active, selected: stale, status: .connecting)

        manager.handleConnectFailure(peripheralIdentifier: stale, error: nil)

        XCTAssertEqual(manager.activePeripheralIdentifier, active)
        XCTAssertEqual(manager.status, .connecting)
        XCTAssertNil(manager.lastError)
    }

    func testActiveConnectFailureClearsPeripheral() {
        let active = UUID()
        let newlySelected = UUID()
        let manager = makeManager(active: active, selected: newlySelected, status: .connecting)

        manager.handleConnectFailure(peripheralIdentifier: active, error: nil)

        XCTAssertNil(manager.activePeripheralIdentifier)
        XCTAssertEqual(manager.status, .reconnecting(1))
    }

    func testStaleNotificationDoesNotDispatchFocusRequest() {
        let active = UUID()
        let stale = UUID()
        let manager = makeManager(active: active, selected: active)
        var received: [MascotID] = []
        manager.onFocusRequest = { received.append($0) }
        let notifyUUID = CBUUID(string: ESP32Protocol.notifyCharacteristicUUID)
        let focusPayload = Data([MascotID.claude.rawValue])

        manager.handleUplinkValue(peripheralIdentifier: stale,
                                  characteristicUUID: notifyUUID,
                                  value: focusPayload,
                                  error: nil)
        XCTAssertTrue(received.isEmpty)

        manager.handleUplinkValue(peripheralIdentifier: active,
                                  characteristicUUID: notifyUUID,
                                  value: focusPayload,
                                  error: nil)
        XCTAssertEqual(received, [.claude])
    }
}
