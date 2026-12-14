import XCTest
@testable import Harbor

final class ProviderConnectionTests: XCTestCase {
    @MainActor
    func testConnectionClassifiesAuthQuotaNetworkAndProviderFailureWithoutRawDetails() async {
        let cases: [(Error, ProviderConnectionFailure)] = [
            (TMDBClientError.http(401), .invalidCredential),
            (TMDBClientError.http(403), .accessDenied),
            (TMDBClientError.http(429), .rateLimited),
            (TMDBClientError.http(503), .serviceUnavailable),
            (ProviderConnectionFailure.expiredCredential, .expiredCredential),
            (URLError(.notConnectedToInternet, userInfo: [NSURLErrorFailingURLStringErrorKey: "unit-only-secret"]), .network),
        ]
        for (error, expected) in cases {
            let tester = ProviderConnectionTester(tmdb: ResultValidator(error: error))
            let state = await tester.check(.tmdb, credential: "unit-only-secret")
            XCTAssertEqual(state, .failed(expected))
            XCTAssertFalse(state.title.contains("unit-only-secret"))
        }
        let offlineCinemeta = ProviderConnectionTester(cinemeta: { throw StremioAPIError.http(503) })
        let offline = await offlineCinemeta.check(.cinemeta)
        XCTAssertEqual(offline, .failed(.serviceUnavailable))
        let unavailable = await offlineCinemeta.check(.aioMetadata)
        XCTAssertEqual(unavailable, .unavailable)
        XCTAssertEqual(ProviderConnectionFailure.http(401, vendorCode: 33), .invalidOrExpiredCredential)
    }

    @MainActor
    func testStoredCredentialNeedsVerificationAndProfileRoundTripDiscardsResponse() async throws {
        let suite = "ProviderConnectionTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profiles = HarborProfiles(storage: defaults)
        let storage = MemoryKeychain()
        let credentials = ProfileProviderCredentials(profiles: profiles, storage: storage.adapter)
        let first = profiles.activeID
        _ = try credentials.replace("unit-only-saved", for: .tmdb, in: first)
        let other = try XCTUnwrap(profiles.save(name: "Anime", symbol: "sparkles", palette: 2, kind: .anime))
        let validator = PendingValidator()
        let settings = TMDBSettingsStore(client: validator, profiles: profiles, storage: storage.adapter)
        XCTAssertEqual(settings.connectionState, .credentialSaved)
        let initialCalls = await validator.calls
        XCTAssertEqual(initialCalls, 0)

        let request = Task { await settings.verifyAndSave("unit-only-new") }
        await validator.waitUntilStarted()
        let duplicate = await settings.verifyAndSave("unit-only-new")
        XCTAssertFalse(duplicate)
        let calls = await validator.calls
        XCTAssertEqual(calls, 1)

        profiles.select(other.id)
        settings.restoreForProfile()
        XCTAssertFalse(settings.hasAPIKey)
        profiles.select(first)
        settings.restoreForProfile()
        await validator.finish()
        let didSave = await request.value
        XCTAssertFalse(didSave)
        XCTAssertEqual(settings.connectionState, .credentialSaved)
        XCTAssertEqual(try credentials.credential(for: .tmdb, in: first), "unit-only-saved")
        XCTAssertNil(try credentials.credential(for: .tmdb, in: other.id))
    }

    @MainActor
    func testTMDBValidationRequiresFreshConfigurationResponseAndFiltersErrorBody() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TMDBVerificationProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let tester = ProviderConnectionTester(tmdb: TMDBClient(session: session))

        let success = await tester.check(.tmdb, credential: "fixture-valid")
        let malformed = await tester.check(.tmdb, credential: "fixture-malformed")
        let rejected = await tester.check(.tmdb, credential: "fixture-invalid-or-expired")
        XCTAssertEqual(success, .connected)
        XCTAssertEqual(malformed, .failed(.invalidResponse))
        XCTAssertEqual(rejected, .failed(.invalidOrExpiredCredential))
        XCTAssertFalse(rejected.title.contains("fixture-invalid-or-expired"))
    }

    @MainActor
    func testSuccessfulVerificationIsTheOnlyPathToConnected() async throws {
        let suite = "ProviderConnectionTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let profiles = HarborProfiles(storage: defaults)
        let storage = MemoryKeychain()
        let settings = TMDBSettingsStore(client: ResultValidator(), profiles: profiles, storage: storage.adapter)
        XCTAssertEqual(settings.connectionState, .notConfigured)
        let result = await settings.verifyAndSave("unit-only-key")
        XCTAssertTrue(result)
        XCTAssertEqual(settings.connectionState, .connected)
        settings.restoreForProfile()
        XCTAssertEqual(settings.connectionState, .credentialSaved)
    }
}

private final class TMDBVerificationProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, url.host == "api.themoviedb.org", url.path == "/3/configuration",
              request.cachePolicy == .reloadIgnoringLocalCacheData,
              request.value(forHTTPHeaderField: "Cache-Control") == "no-store",
              let key = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "api_key" })?.value else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let status: Int
        let body: String
        switch key {
        case "fixture-valid":
            status = 200
            body = "{\"images\":{\"secure_base_url\":\"https://image.tmdb.org/t/p/\"}}"
        case "fixture-invalid-or-expired":
            status = 401
            body = "{\"status_code\":33,\"status_message\":\"fixture-invalid-or-expired\"}"
        default:
            status = 200
            body = "{}"
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class ResultValidator: TMDBKeyValidating {
    let error: Error?

    init(error: Error? = nil) { self.error = error }

    func validate(apiKey: String) async throws {
        if let error { throw error }
    }
}

private actor PendingValidator: TMDBKeyValidating {
    private(set) var calls = 0
    private var started: CheckedContinuation<Void, Never>?
    private var pending: CheckedContinuation<Void, Never>?

    func validate(apiKey: String) async throws {
        calls += 1
        await withCheckedContinuation { continuation in
            pending = continuation
            started?.resume()
            started = nil
        }
    }

    func waitUntilStarted() async {
        if calls > 0 { return }
        await withCheckedContinuation { started = $0 }
    }

    func finish() {
        pending?.resume()
        pending = nil
    }
}