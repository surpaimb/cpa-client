import Foundation

// Links carry exactly one address. No credentials, tool selection or actions.
// Manual settings remain available for LAN, loopback and custom deployments.
func setupAddress(_ link: String) -> String? {
  let prefix = "cpaclient://setup?url="
  guard link.hasPrefix(prefix), link.utf8.count <= 800,
    let raw = String(link.dropFirst(prefix.count)).removingPercentEncoding,
    raw.utf8.count <= 240, raw.hasPrefix("https://"),
    raw.utf8.allSatisfy({ $0.isASCIIAlphaNumeric || ":/._-".utf8.contains($0) }),
    let url = URLComponents(string: raw), let host = url.host?.lowercased(),
    url.port.map({ (1...65535).contains($0) }) ?? true,
    raw.dropFirst(8).split(separator: "/", omittingEmptySubsequences: false).first?.last != ":"
  else { return nil }
  let labels = host.split(separator: ".", omittingEmptySubsequences: false)
  guard labels.count >= 2, let suffix = labels.last, suffix.count >= 2,
    suffix.allSatisfy({ $0.isLetter }),
    !["localhost", "local", "localdomain", "internal", "lan", "home", "arpa"].contains(String(suffix)),
    labels.allSatisfy({ label in
      (1...63).contains(label.count) && !label.hasPrefix("xn--")
        && !label.hasPrefix("-") && !label.hasSuffix("-")
        && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
    }) else { return nil }
  let path = url.path
  guard !path.contains("//"), !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." })
  else { return nil }
  let clean = path.hasSuffix("/") ? String(path.dropLast()) : path
  guard clean.isEmpty || (clean.hasSuffix("/v1") && !clean.hasSuffix("/v1/v1")) else { return nil }
  return try? endpoint(raw)
}

private extension UInt8 {
  var isASCIIAlphaNumeric: Bool {
    (48...57).contains(self) || (65...90).contains(self) || (97...122).contains(self)
  }
}
