import XCTest
@testable import Luma

final class AppIconChannelTests: XCTestCase {
    @MainActor func testEveryIconCanBeSelectedAndClassicRestoresThePrimaryIcon() async {
        let application = FakeIconApplication()
        let channel = AppIconChannel(application: application)
        XCTAssertEqual(channel.currentIcon, .classic)

        for (icon, name) in [
            (AppIcon.azimuth, "AppIconAzimuth"),
            (.moon, "AppIconMoon"),
            (.tunnel, "AppIconTunnel"),
            (.classic, nil),
        ] as [(AppIcon, String?)] {
            let reply = expectation(description: icon.rawValue)
            channel.setIcon(icon) { actual in
                XCTAssertTrue(Thread.isMainThread)
                XCTAssertEqual(actual, icon.rawValue)
                reply.fulfill()
            }
            XCTAssertEqual(application.requests.last ?? nil, name)
            application.complete(with: name)
            await fulfillment(of: [reply], timeout: 1)
            XCTAssertEqual(channel.currentIcon, icon)
        }
        XCTAssertEqual(application.requests.count, 4)
    }

    @MainActor func testCancellationAndFailureReturnTheSystemIconAndClearThePendingRequest() async {
        let application = FakeIconApplication()
        application.alternateIconName = "AppIconMoon"
        let channel = AppIconChannel(application: application)

        for code in [NSUserCancelledError, NSFileNoSuchFileError] {
            let reply = expectation(description: "Return the current icon after a failed change")
            channel.setIcon(.tunnel) { actual in
                XCTAssertTrue(Thread.isMainThread)
                XCTAssertEqual(actual, "moon")
                reply.fulfill()
            }
            application.complete(with: "AppIconMoon", error: NSError(domain: NSCocoaErrorDomain, code: code))
            await fulfillment(of: [reply], timeout: 1)
        }
        XCTAssertEqual(application.requests, ["AppIconTunnel", "AppIconTunnel"])
    }

    @MainActor func testCurrentUnsupportedAndConcurrentSelectionsDoNotInvokeUIKitAgain() async {
        let application = FakeIconApplication()
        let channel = AppIconChannel(application: application)
        let unchanged = expectation(description: "All three skipped changes report the current icon")
        unchanged.expectedFulfillmentCount = 3
        let verifyUnchanged: (String) -> Void = { actual in
            XCTAssertEqual(actual, "classic")
            unchanged.fulfill()
        }

        channel.setIcon(.classic, result: verifyUnchanged)
        application.supportsAlternateIcons = false
        channel.setIcon(.moon, result: verifyUnchanged)
        XCTAssertTrue(application.requests.isEmpty)

        application.supportsAlternateIcons = true
        let reply = expectation(description: "Finish the single in-flight icon change")
        channel.setIcon(.azimuth) { actual in
            XCTAssertEqual(actual, "azimuth")
            reply.fulfill()
        }
        channel.setIcon(.tunnel, result: verifyUnchanged)
        XCTAssertEqual(application.requests, ["AppIconAzimuth"])
        application.complete(with: "AppIconAzimuth")
        await fulfillment(of: [unchanged, reply], timeout: 1)
    }

    func testBuiltAppDeclaresThePrimaryAndAlternateIcons() throws {
        let bundle = Bundle(for: AppDelegate.self)
        let phoneIcons = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let ipadIcons = bundle.object(forInfoDictionaryKey: "CFBundleIcons~ipad") as? [String: Any]

        for icons in [phoneIcons, ipadIcons ?? phoneIcons] {
            let primary = try XCTUnwrap(icons["CFBundlePrimaryIcon"] as? [String: Any])
            XCTAssertEqual(primary["CFBundleIconName"] as? String, "AppIcon")
            let alternates = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
            XCTAssertEqual(Set(alternates.keys), ["AppIconAzimuth", "AppIconMoon", "AppIconTunnel"])
        }
    }
}

@MainActor
private final class FakeIconApplication: AppIconApplication {
    var alternateIconName: String?
    var supportsAlternateIcons = true
    private(set) var requests: [String?] = []
    private var completion: ((Error?) -> Void)?

    func changeIcon(to name: String?, completion: @escaping (Error?) -> Void) {
        XCTAssertTrue(Thread.isMainThread)
        requests.append(name)
        self.completion = completion
    }

    func complete(with name: String?, error: Error? = nil) {
        guard let completion else {
            XCTFail("No pending icon change")
            return
        }
        self.completion = nil
        alternateIconName = name
        DispatchQueue.global().async { completion(error) }
    }
}
