import XCTest
@testable import MeshExpressive

final class UpdateVerificationTests: XCTestCase {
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
}
