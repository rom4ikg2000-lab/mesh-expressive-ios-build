import XCTest
@testable import MeshExpressive

final class UpdateVerificationTests: XCTestCase {
    func testLocalNewerVersionDoesNotOfferAnOlderPublishedRelease() {
        func release(_ tag: String) -> AppRelease {
            AppRelease(id: 1, tag_name: tag, name: nil, body: nil, published_at: "2026-12-11T00:00:00Z", draft: false, assets: [])
        }
        XCTAssertFalse(UpdateChecker.isNewer(release("ios-2.10.1-release"), installedTag: "ios-2.10.2-local", installedVersion: "2.10.2"))
        XCTAssertTrue(UpdateChecker.isNewer(release("ios-2.10.3-release"), installedTag: "ios-2.10.2-local", installedVersion: "2.10.2"))
        XCTAssertTrue(UpdateChecker.isNewer(release("ios-2.10.2-final"), installedTag: "ios-2.10.2-local", installedVersion: "2.10.2"))
        XCTAssertTrue(UpdateChecker.isNewer(release("legacy-release"), installedTag: "ios-2.10.2-local", installedVersion: "2.10.2"))
        XCTAssertNil(UpdateChecker.versionInTag("v2.10.3"))
    }
    private let abcHash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    func testDigestValidation() {
        XCTAssertEqual(IPAVerifier.expectedHash("sha256:" + abcHash.uppercased()), abcHash)
        XCTAssertNil(IPAVerifier.expectedHash(nil))
        XCTAssertNil(IPAVerifier.expectedHash("sha512:" + abcHash))
        XCTAssertNil(IPAVerifier.expectedHash("sha256:123"))
        XCTAssertNil(IPAVerifier.expectedHash("sha256:" + String(repeating: "g", count: 64)))
    }

    func testFileVerificationAndMismatch() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("abc".utf8).write(to: file)
        XCTAssertNoThrow(try IPAVerifier.verify(file: file, expected: abcHash))
        try Data("changed".utf8).write(to: file)
        XCTAssertThrowsError(try IPAVerifier.verify(file: file, expected: abcHash)) { error in
            guard case IPAError.mismatch = error else { return XCTFail("Unexpected error: \(error)") }
        }
    }

    func testMissingHashStopsBeforeDownload() async {
        let asset = AppRelease.Asset(name: "test.ipa", browser_download_url: "https://github.com/example/test.ipa", digest: nil)
        do {
            _ = try await IPAVerifier.download(asset, tag: "v1")
            XCTFail("Expected missing hash error")
        } catch IPAError.missingHash {
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    func testReleaseURLAndRedirectRestrictions() throws {
        let good = try XCTUnwrap(URL(string: "https://github.com/rom4ikg2000-lab/mesh-expressive-ios-build/releases/download/v1/app.ipa"))
        XCTAssertTrue(IPAVerifier.validInitialURL(good, tag: "v1", name: "app.ipa"))
        XCTAssertFalse(IPAVerifier.validInitialURL(good, tag: "v2", name: "app.ipa"))
        XCTAssertFalse(IPAVerifier.validInitialURL(try XCTUnwrap(URL(string: "https://github.com/other/repo/releases/download/v1/app.ipa")), tag: "v1", name: "app.ipa"))
        XCTAssertFalse(IPAVerifier.validInitialURL(try XCTUnwrap(URL(string: "https://github.com.evil.test/rom4ikg2000-lab/mesh-expressive-ios-build/releases/download/v1/app.ipa")), tag: "v1", name: "app.ipa"))
        XCTAssertTrue(IPAVerifier.validRedirect(try XCTUnwrap(URL(string: "https://release-assets.githubusercontent.com/file?token=123"))))
        XCTAssertFalse(IPAVerifier.validRedirect(try XCTUnwrap(URL(string: "https://release-assets.githubusercontent.com.evil.test/file"))))
        XCTAssertFalse(IPAVerifier.validRedirect(try XCTUnwrap(URL(string: "http://release-assets.githubusercontent.com/file"))))
    }

    func testAssetDigestIsDecodedFromGitHubMetadata() throws {
        let json = """
        {"name":"app.ipa","browser_download_url":"https://github.com/example/app.ipa","digest":"sha256:\(abcHash)"}
        """
        let asset = try JSONDecoder().decode(AppRelease.Asset.self, from: Data(json.utf8))
        XCTAssertEqual(IPAVerifier.expectedHash(asset.digest), abcHash)
    }

    func testTrollStoreURLUsesOnlyValidatedReleaseAsset() throws {
        let ipa = "https://github.com/rom4ikg2000-lab/mesh-expressive-ios-build/releases/download/v1/Mesh%20Expressive.ipa"
        let asset = AppRelease.Asset(name: "Mesh Expressive.ipa", browser_download_url: ipa, digest: nil)
        func release(_ assets: [AppRelease.Asset]) -> AppRelease {
            AppRelease(id: 1, tag_name: "v1", name: nil, body: nil,
                       published_at: "2026-12-11T00:00:00Z", draft: false, assets: assets)
        }
        let install = try XCTUnwrap(TrollStoreInstall.url(for: release([asset])))
        let components = try XCTUnwrap(URLComponents(url: install, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "apple-magnifier")
        XCTAssertEqual(components.host, "install")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "url" })?.value, ipa)
        XCTAssertNil(TrollStoreInstall.url(for: release([])))
        XCTAssertNil(TrollStoreInstall.url(for: release([asset, asset])))
        let foreign = AppRelease.Asset(name: "app.ipa", browser_download_url: "https://example.com/app.ipa", digest: nil)
        XCTAssertNil(TrollStoreInstall.url(for: release([foreign])))
    }
}
