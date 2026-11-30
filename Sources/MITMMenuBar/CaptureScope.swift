import Foundation

struct CaptureScope: Equatable {
    let hosts: [String]
    static let pacURL = "http://127.0.0.1:8080/capture.pac"

    /// Exact host names, never arbitrary regex or JavaScript supplied by the user.
    init?(_ text: String) {
        let names = text.lowercased().split { $0 == "," || $0.isWhitespace }.map(String.init)
        let label = #"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"#
        guard !names.isEmpty, names.allSatisfy({
            $0.utf8.count <= 253 && $0.range(of: "^\(label)(?:\\.\(label))*$", options: .regularExpression) != nil
        }) else { return nil }
        hosts = Set(names).sorted()
    }

    static func suggestedHosts(from rules: [OverrideRule]) -> String {
        let names = rules.filter(\.enabled).compactMap { rule -> String? in
            guard let url = URL(string: rule.endpoint), ["http", "https"].contains(url.scheme?.lowercased()),
                  let host = url.host else { return nil }
            return CaptureScope(host)?.hosts.first
        }
        return Set(names).sorted().joined(separator: ", ")
    }

    var pattern: String {
        let names = hosts.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return #"(?i)^(?:"# + names + #")\.?:[0-9]+$"#
    }

    var pac: String {
        let names = hosts.map { "\"\($0)\"" }.joined(separator: ",")
        return """
        function FindProxyForURL(url, host) {
          var hosts = [\(names)];
          host = host.toLowerCase().replace(/\\.$/, "");
          for (var i = 0; i < hosts.length; i++) {
            if (host === hosts[i]) return "PROXY 127.0.0.1:8080; DIRECT";
          }
          return "DIRECT";
        }
        """
    }
}
