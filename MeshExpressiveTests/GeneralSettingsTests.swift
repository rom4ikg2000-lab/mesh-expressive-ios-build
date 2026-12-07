import XCTest
@testable import MeshExpressive

final class GeneralSettingsTests: XCTestCase {
    func testInstalledFlagMatchesBuildTag() {
        let release = AppRelease(
            id: 1,
            tag_name: "ios-test-20261207",
            name: "Тест",
            body: nil,
            published_at: "2026-12-07T10:00:00Z",
            draft: false,
            assets: []
        )
        XCTAssertTrue(ReleaseListLoader.isInstalled(release, buildTag: "ios-test-20261207"))
        XCTAssertFalse(ReleaseListLoader.isInstalled(release, buildTag: "ios-test-20261206"))
        XCTAssertFalse(ReleaseListLoader.isInstalled(release, buildTag: ""), "Пустой тег не считается установленной сборкой")
    }

    func testInstallableSkipsDraftsAndReleasesWithoutIPA() {
        let withIPA = AppRelease(
            id: 1, tag_name: "a", name: nil, body: nil, published_at: "2026-12-07T10:00:00Z", draft: false,
            assets: [.init(name: "MeshExpressive-unsigned.ipa", browser_download_url: "https://example.com/a.ipa", digest: "sha256:00")]
        )
        let withoutIPA = AppRelease(
            id: 2, tag_name: "b", name: nil, body: nil, published_at: "2026-12-06T10:00:00Z", draft: false, assets: []
        )
        let draft = AppRelease(
            id: 3, tag_name: "c", name: nil, body: nil, published_at: "2026-12-08T10:00:00Z", draft: true,
            assets: [.init(name: "x.ipa", browser_download_url: "https://example.com/c.ipa", digest: nil)]
        )
        let twoIPAs = AppRelease(
            id: 4, tag_name: "d", name: nil, body: nil, published_at: "2026-12-05T10:00:00Z", draft: false,
            assets: [
                .init(name: "one.ipa", browser_download_url: "https://example.com/1.ipa", digest: nil),
                .init(name: "two.ipa", browser_download_url: "https://example.com/2.ipa", digest: nil)
            ]
        )
        let state = ReleaseListState(releases: [withIPA, withoutIPA, draft, twoIPAs])
        XCTAssertEqual(state.installable.map(\.tag_name), ["a"])
    }

    func testStorageUsageCountsAndClearsFiles() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent("storage-test-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }

        let nested = root.appendingPathComponent("nested", isDirectory: true)
        try manager.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data(repeating: 0, count: 100).write(to: root.appendingPathComponent("a.bin"))
        try Data(repeating: 0, count: 250).write(to: nested.appendingPathComponent("b.bin"))

        XCTAssertEqual(AppStorageUsage.size(of: root), 350)
        XCTAssertEqual(AppStorageUsage.size(of: root.appendingPathComponent("missing")), 0)

        let item = AppStorageUsage.Item(id: "test", title: "Тест", url: root, bytes: 350)
        XCTAssertFalse(item.readable.isEmpty)
        XCTAssertTrue(AppStorageUsage.clear(item))
        XCTAssertFalse(manager.fileExists(atPath: root.path))
        XCTAssertTrue(AppStorageUsage.clear(item), "Повторная очистка не должна падать")
    }

    func testRealDirectoriesMatchDiaryPaths() {
        let items = AppStorageUsage.items()
        let ids = items.map(\.id)
        XCTAssertEqual(Set(ids), ["cache", "attachments", "portfolio"])
        let cache = items.first { $0.id == "cache" }
        XCTAssertEqual(cache?.url.lastPathComponent, "diary-cache", "Кеш ответов лежит в Application Support/diary-cache")
        XCTAssertEqual(items.first { $0.id == "attachments" }?.url.lastPathComponent, "mesh_attachments")
        XCTAssertEqual(items.first { $0.id == "portfolio" }?.url.lastPathComponent, "portfolio-attachments")
    }

    func testProbeReportsInvalidURLForGarbageRegion() async {
        let base = RegionRegistry.presets[0]
        let broken = RegionConfig(
            rgn: base.rgn,
            name: base.name,
            shortName: base.shortName,
            apiSchoolUrl: "not a url",
            apiBaseUrl: base.apiBaseUrl,
            authBaseUrl: base.authBaseUrl,
            usesMosRuOAuth: base.usesMosRuOAuth,
            providerType: base.providerType,
            mesSubsystem: base.mesSubsystem,
            isCollege: base.isCollege,
            deeplinkScheme: base.deeplinkScheme
        )
        let result = await NetworkBehavior.probe(region: broken)
        XCTAssertFalse(result.isEmpty)
    }

    func testAndroidDifferenceExplainsPlatformLimit() {
        XCTAssertTrue(NetworkBehavior.androidDifference.contains("iOS"))
        XCTAssertTrue(NetworkBehavior.androidDifference.localizedCaseInsensitiveContains("VPN"))
    }
}
