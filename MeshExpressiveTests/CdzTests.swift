import XCTest
@testable import MeshExpressive

final class CdzTests: XCTestCase {
    func testChallengeParsing() {
        XCTAssertEqual(Cdz.challengeOf("https://uchebnik.mos.ru/exam/challenge/123456?x=1"), "123456")
        XCTAssertNil(Cdz.challengeOf("https://uchebnik.mos.ru/exam/works"))
    }

    func testLauncherDerivesActivityAndKeepsParams() {
        let launcher = "https://school.mos.ru/launch?activity_url=https%3A%2F%2Fuchebnik.mos.ru%2Fexam%2Fchallenge%2F987%3Frole%3Dstudent&registration=abc"
        let parsed = Cdz.derivePageURL(from: launcher)
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.page, "https://uchebnik.mos.ru/exam/challenge/987?role=student")
        XCTAssertEqual(parsed?.params["registration"], "abc")
    }

    func testJwtPayloadClaims() {
        let payload = #"{"usr":"u1","sub":"s1","prf":[{"id":"44","type":"student"},{"id":"55","type":"teacher"}]}"#
        let encoded = Data(payload.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let token = "header.\(encoded).signature"
        XCTAssertEqual(CdzJWT.userID(token), "u1")
        XCTAssertEqual(CdzJWT.profileID(token), "44")
        XCTAssertNil(CdzJWT.profileID("not-a-jwt"))
    }

    func testCookieJarHeader() {
        let jar = CdzCookieJar(cookies: ["a": "1", "b": "2"])
        XCTAssertTrue(jar.header.contains("a=1"))
        XCTAssertTrue(jar.header.contains("b=2"))
    }

    func testRefreshPayloadVariants() throws {
        let json = try XCTUnwrap(#"{"accessTokenEom":"jwt-token"}"#.data(using: .utf8))
        XCTAssertEqual(CdzClient.parseToken(json), "jwt-token")
        let raw = try XCTUnwrap("raw.jwt.token".data(using: .utf8))
        XCTAssertEqual(CdzClient.parseToken(raw), "raw.jwt.token")
    }
}
