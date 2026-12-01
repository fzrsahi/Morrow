import XCTest
@testable import Morrow

final class MailSenderFilterTests: XCTestCase {
    func testEmptyAllowlistAllowsEverySender() {
        XCTAssertTrue(MailManager.isSenderAllowed("Spam Bot <spam@example.com>", allowlist: ""))
        XCTAssertTrue(MailManager.isSenderAllowed("Spam Bot <spam@example.com>", allowlist: "  \n , ; "))
    }

    func testExactAddressMatchesOnlyThatAddress() {
        let allowlist = "alex@morrow.dev"
        XCTAssertTrue(MailManager.isSenderAllowed("Alex Chen <alex@morrow.dev>", allowlist: allowlist))
        XCTAssertFalse(MailManager.isSenderAllowed("Other <other@morrow.dev>", allowlist: allowlist))
    }

    func testAddressEntryIgnoresDisplayNameCase() {
        XCTAssertTrue(MailManager.isSenderAllowed("ALEX <Alex@Morrow.Dev>", allowlist: "alex@morrow.dev"))
    }

    func testAtDomainEntryMatchesThatDomainOnly() {
        let allowlist = "@morrow.dev"
        XCTAssertTrue(MailManager.isSenderAllowed("Alex <alex@morrow.dev>", allowlist: allowlist))
        XCTAssertFalse(MailManager.isSenderAllowed("Alex <alex@mail.morrow.dev>", allowlist: allowlist))
        XCTAssertFalse(MailManager.isSenderAllowed("Alex <alex@evilmorrow.dev>", allowlist: allowlist))
    }

    func testBareDomainEntryMatchesDomainAndSubdomains() {
        let allowlist = "morrow.dev"
        XCTAssertTrue(MailManager.isSenderAllowed("Alex <alex@morrow.dev>", allowlist: allowlist))
        XCTAssertTrue(MailManager.isSenderAllowed("Alex <alex@mail.morrow.dev>", allowlist: allowlist))
        XCTAssertFalse(MailManager.isSenderAllowed("Alex <alex@evilmorrow.dev>", allowlist: allowlist))
    }

    func testNameFragmentMatchesDisplayName() {
        XCTAssertTrue(MailManager.isSenderAllowed("Alex Chen <alex@elsewhere.io>", allowlist: "alex chen"))
        XCTAssertFalse(MailManager.isSenderAllowed("Alex Chen <alex@elsewhere.io>", allowlist: "morrow"))
    }

    func testEntriesSplitOnCommasSemicolonsAndNewlines() {
        let allowlist = "alex@morrow.dev,\n@github.com; Grace Hopper"
        XCTAssertTrue(MailManager.isSenderAllowed("Alex <alex@morrow.dev>", allowlist: allowlist))
        XCTAssertTrue(MailManager.isSenderAllowed("GitHub <noreply@github.com>", allowlist: allowlist))
        XCTAssertTrue(MailManager.isSenderAllowed("Grace Hopper <grace@navy.mil>", allowlist: allowlist))
        XCTAssertFalse(MailManager.isSenderAllowed("Spam <spam@promo.example>", allowlist: allowlist))
    }

    func testWildcardMatchesEverySender() {
        XCTAssertTrue(MailManager.isSenderAllowed("Spam <spam@promo.example>", allowlist: "*"))
    }

    func testBareAddressWithoutDisplayNameStillMatches() {
        XCTAssertTrue(MailManager.isSenderAllowed("alex@morrow.dev", allowlist: "alex@morrow.dev"))
    }
}
