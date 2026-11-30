import JavaScriptCore
import XCTest
@testable import MITMMenuBar

final class CaptureScopeTests: XCTestCase {
    @MainActor func testRoutingAndInspectionAgree() throws {
        let scope = try XCTUnwrap(CaptureScope("API.example.test, assets.example.test api.example.test"))
        XCTAssertEqual(scope.hosts, ["api.example.test", "assets.example.test"])
        let js = try XCTUnwrap(JSContext())
        js.evaluateScript(scope.pac)
        let route = try XCTUnwrap(js.objectForKeyedSubscript("FindProxyForURL"))
        let args = MitmwebManager.arguments(for: scope, webPort: 8081, addon: "/test.py")
        let index = try XCTUnwrap(args.firstIndex(of: "--allow-hosts"))
        let matcher = try NSRegularExpression(pattern: args[index + 1])
        for (host, selected) in [("api.example.test", true), ("ASSETS.example.test.", true),
                                 ("sub.api.example.test", false), ("api.example.test.other", false),
                                 ("example.test", false), ("files.oaiusercontent.com", false)] {
            let result = route.call(withArguments: ["https://\(host)/x", host])?.toString()
            XCTAssertEqual(result, selected ? "PROXY 127.0.0.1:8080; DIRECT" : "DIRECT", host)
            let target = "\(host):8443"
            XCTAssertEqual(matcher.numberOfMatches(in: target, range: NSRange(target.startIndex..., in: target)),
                           selected ? 1 : 0, host)
        }
    }

    func testInvalidSelectionCannotStartCapture() {
        for text in ["", ", ", "*", "*.test.com", "https://api.test/path", "ok.test, a..b", "host:8000", "a|b"] {
            XCTAssertNil(CaptureScope(text), text)
        }
    }

    func testSuggestionsUseEnabledAbsoluteURLsOnly() {
        let rules = [OverrideRule(endpoint: "https://api.example.test/v1"),
                     OverrideRule(endpoint: "https://api.example.test/v2"),
                     OverrideRule(endpoint: "/api/users"),
                     OverrideRule(endpoint: "https://unused.test", enabled: false)]
        XCTAssertEqual(CaptureScope.suggestedHosts(from: rules), "api.example.test")
    }
}
