import XCTest
@testable import GMBotsi

final class GMBotsiClientTests: XCTestCase {
    private enum Path {
        static let profiles = "/v2/profiles"
        static let attributes = "/v2/custom-attributes"
        static let paywall = "/v2/paywall"
        static let events = "/v2/events"
    }

    private let publicKey = "public-key"
    private let offer = BotsiOffer(
        externalId: "tier1_399w_2999y",
        paywallSessionId: "v2.session",
        productIds: ["weekly", "annual"]
    )
    private let failure = StubTransport.Reply(status: 500, body: #"{"error":"Server Error.","code":"internal_server_error"}"#)
    private let profile = BotsiProfile(
        appUserId: "user-1",
        country: "USA",
        device: BotsiDevice(
            model: "iPhone17,2",
            os: "iOS 26.1",
            platform: "ios",
            appVersion: "1.4.22",
            appBuild: "1",
            locale: "en_US"
        )
    )

    private func makeTransport(delay: Duration = .zero) -> StubTransport {
        let transport = StubTransport(delay: delay)
        transport.stub(Path.profiles, .init(status: 201, body: #"{"ok":true,"data":{"profileId":"profile-1"}}"#))
        transport.stub(Path.attributes, .init(status: 200, body: #"{"ok":true,"data":[]}"#))
        transport.stub(Path.paywall, .init(status: 200, body: """
        {"ok":true,"data":{"id":42,"externalId":"tier1_399w_2999y","name":"Tier 1","isExperiment":true,\
        "aiPricingModelId":null,"paywallSessionId":"v2.session","paywallProducts":[\
        {"paywallProductId":1,"period":"weekly","appStore":{"productId":"weekly","offerId":null},"playStore":null},\
        {"paywallProductId":2,"period":"annual","appStore":{"productId":"annual"}},\
        {"paywallProductId":3,"period":"annual","appStore":null}]}}
        """))
        transport.stub(Path.events, .init(status: 200, body: #"{"ok":true}"#))
        return transport
    }

    private func makeClient(
        _ transport: StubTransport,
        store: BotsiProfileStoring = InMemoryProfileStore()
    ) -> GMBotsiClient {
        GMBotsiClient(
            publicKey: publicKey,
            placementId: "lyrix-main",
            transport: transport,
            store: store,
            retryDelays: [.zero, .zero]
        )
    }

    private func sentAttributes(_ call: StubTransport.Call) -> [[String: String]] {
        call.body["custom"] as? [[String: String]] ?? []
    }

    private func assertThrows<Value>(
        _ expected: GMBotsiError,
        _ operation: () async throws -> Value,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await operation()
            XCTFail("Expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? GMBotsiError, expected, file: file, line: line)
        }
    }

    // MARK: - Profile

    func testCreateProfileSendsTheDocumentedRequest() async throws {
        let transport = makeTransport()

        let profileId = try await makeClient(transport).createProfile(profile)

        let call = try XCTUnwrap(transport.calls.first)
        XCTAssertEqual(profileId, "profile-1")
        XCTAssertEqual(call.path, Path.profiles)
        XCTAssertEqual(call.method, "POST")
        XCTAssertEqual(call.authorization, publicKey)
        XCTAssertEqual(call.body as? [String: String], [
            "appUserId": "user-1",
            "country": "USA",
            "device": "iPhone17,2",
            "os": "iOS 26.1",
            "platform": "ios",
            "appVersion": "1.4.22",
            "appBuild": "1",
            "locale": "en_US"
        ])
    }

    func testStoredProfileIsReusedAcrossLaunches() async throws {
        let transport = makeTransport()
        let store = InMemoryProfileStore()

        try await makeClient(transport, store: store).createProfile(profile)
        let profileId = try await makeClient(transport, store: store).createProfile(profile)

        XCTAssertEqual(profileId, "profile-1")
        XCTAssertEqual(transport.calls(to: Path.profiles).count, 1)
    }

    func testStoredProfileOfAnotherUserOrKeyIsIgnored() async throws {
        let others = [
            StoredBotsiProfile(publicKey: publicKey, appUserId: "user-2", profileId: "old"),
            StoredBotsiProfile(publicKey: "other-key", appUserId: "user-1", profileId: "old")
        ]

        for stored in others {
            let transport = makeTransport()
            let profileId = try await makeClient(transport, store: InMemoryProfileStore(stored)).createProfile(profile)

            XCTAssertEqual(profileId, "profile-1")
        }
    }

    func testConcurrentCallsCreateOneProfile() async throws {
        let transport = makeTransport(delay: .milliseconds(50))
        let client = makeClient(transport)
        let profile = profile

        async let first = client.createProfile(profile)
        async let second = client.createProfile(profile)
        _ = try await (first, second)

        XCTAssertEqual(transport.calls(to: Path.profiles).count, 1)
    }

    func testFailedProfileIsCreatedAgainByTheNextCall() async throws {
        let transport = makeTransport()
        transport.stub(Path.profiles, failure, .init(status: 201, body: #"{"data":{"profileId":"profile-1"}}"#))
        let client = makeClient(transport)

        await assertThrows(.server(status: 500, code: "internal_server_error", message: "Server Error.")) {
            try await client.createProfile(profile)
        }
        let fetched = try await client.fetchOffer()

        XCTAssertEqual(fetched, offer)
        XCTAssertEqual(transport.calls(to: Path.profiles).count, 2)
    }

    func testCallsBeforeTheProfileFail() async {
        let client = makeClient(makeTransport())

        await assertThrows(.missingProfile) { try await client.fetchOffer() }
        await assertThrows(.missingProfile) { try await client.setAttributes(["car_brand": "Toyota"]) }
    }

    // MARK: - Attributes

    func testAttributesAreSentAsKeyValuePairsWithoutEmptyValues() async throws {
        let transport = makeTransport()
        let client = makeClient(transport)
        try await client.createProfile(profile)

        try await client.setAttributes(["car_model": "Corolla", "car_brand": "Toyota", "car_year": ""])

        let call = try XCTUnwrap(transport.calls(to: Path.attributes).first)
        XCTAssertEqual(call.body["profileId"] as? String, "profile-1")
        XCTAssertEqual(sentAttributes(call), [
            ["key": "car_brand", "value": "Toyota"],
            ["key": "car_model", "value": "Corolla"]
        ])
    }

    func testEmptyAttributesAreNotSent() async throws {
        let transport = makeTransport()
        let client = makeClient(transport)
        try await client.createProfile(profile)

        try await client.setAttributes(["car_year": ""])

        XCTAssertTrue(transport.calls(to: Path.attributes).isEmpty)
    }

    func testFailedAttributesAreSentBeforeTheOffer() async throws {
        let transport = makeTransport()
        transport.stub(Path.attributes, failure, .init(status: 200, body: #"{"ok":true}"#))
        let client = makeClient(transport)
        try await client.createProfile(profile)
        try? await client.setAttributes(["car_brand": "Toyota"])

        _ = try await client.fetchOffer()

        XCTAssertEqual(transport.calls.map(\.path), [Path.profiles, Path.attributes, Path.attributes, Path.paywall])
        XCTAssertEqual(sentAttributes(transport.calls[2]), [["key": "car_brand", "value": "Toyota"]])
    }

    func testSentAttributesAreNotSentAgain() async throws {
        let transport = makeTransport()
        let client = makeClient(transport)
        try await client.createProfile(profile)
        try await client.setAttributes(["car_brand": "Toyota"])

        _ = try await client.fetchOffer()

        XCTAssertEqual(transport.calls(to: Path.attributes).count, 1)
    }

    func testOfferWaitsForAttributesStillBeingSent() async throws {
        let transport = makeTransport(delay: .milliseconds(50))
        let client = makeClient(transport)
        try await client.createProfile(profile)

        let sending = Task { try await client.setAttributes(["car_brand": "Toyota"]) }
        while transport.calls(to: Path.attributes).isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        _ = try await client.fetchOffer()
        try await sending.value

        XCTAssertEqual(transport.calls.map(\.path), [Path.profiles, Path.attributes, Path.paywall])
    }

    // MARK: - Offer

    func testFetchOfferReturnsTheExternalIdSessionAndAppStoreProducts() async throws {
        let transport = makeTransport()
        let client = makeClient(transport)
        try await client.createProfile(profile)

        let fetched = try await client.fetchOffer()

        XCTAssertEqual(fetched, offer)
        XCTAssertEqual(transport.calls(to: Path.paywall).first?.body as? [String: String], [
            "profileId": "profile-1",
            "placementId": "lyrix-main"
        ])
    }

    func testOfferIsStillRequestedWhenAttributesFail() async throws {
        let transport = makeTransport()
        transport.stub(Path.attributes, failure)
        let client = makeClient(transport)
        try await client.createProfile(profile)
        try? await client.setAttributes(["car_brand": "Toyota"])

        let fetched = try await client.fetchOffer()

        XCTAssertEqual(fetched, offer)
    }

    func testFailedOfferIsNotRetried() async throws {
        let transport = makeTransport()
        transport.stub(Path.paywall, failure)
        let client = makeClient(transport)
        try await client.createProfile(profile)

        await assertThrows(.server(status: 500, code: "internal_server_error", message: "Server Error.")) {
            try await client.fetchOffer()
        }

        XCTAssertEqual(transport.calls(to: Path.paywall).count, 1)
    }

    func testOfferWithoutExternalIdFails() async throws {
        let transport = makeTransport()
        transport.stub(Path.paywall, .init(status: 200, body: #"{"data":{"externalId":null,"paywallSessionId":"v2.session"}}"#))
        let client = makeClient(transport)
        try await client.createProfile(profile)

        await assertThrows(.missingExternalId) { try await client.fetchOffer() }
    }

    func testUnreadableOfferFails() async throws {
        let transport = makeTransport()
        transport.stub(Path.paywall, .init(status: 200, body: "<html></html>"))
        let client = makeClient(transport)
        try await client.createProfile(profile)

        await assertThrows(.invalidResponse) { try await client.fetchOffer() }
    }

    // MARK: - Paywall shown

    func testPaywallShownSendsOnlyTheTwoAcceptedFields() async throws {
        let transport = makeTransport()

        try await makeClient(transport).reportPaywallShown(offer)

        XCTAssertEqual(transport.calls.map(\.path), [Path.events])
        XCTAssertEqual(transport.calls.first?.body as? [String: String], [
            "eventType": "paywall_shown",
            "paywallSessionId": "v2.session"
        ])
    }

    func testPaywallShownRetriesServerErrorsAndRateLimits() async throws {
        let transport = makeTransport()
        transport.stub(Path.events, failure, .init(status: 429, body: ""), .init(status: 200, body: #"{"ok":true}"#))

        try await makeClient(transport).reportPaywallShown(offer)

        XCTAssertEqual(transport.calls(to: Path.events).count, 3)
    }

    func testPaywallShownStopsAfterTheLastRetry() async {
        let transport = makeTransport()
        transport.stub(Path.events, failure)
        let client = makeClient(transport)

        await assertThrows(.server(status: 500, code: "internal_server_error", message: "Server Error.")) {
            try await client.reportPaywallShown(offer)
        }

        XCTAssertEqual(transport.calls(to: Path.events).count, 3)
    }

    func testExpiredSessionIsNotRetried() async {
        let transport = makeTransport()
        transport.stub(Path.events, .init(status: 400, body: #"{"error":"expired","code":"bad_request"}"#))
        let client = makeClient(transport)

        await assertThrows(.server(status: 400, code: "bad_request", message: "expired")) {
            try await client.reportPaywallShown(offer)
        }

        XCTAssertEqual(transport.calls(to: Path.events).count, 1)
    }
}
