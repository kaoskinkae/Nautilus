import CryptoKit
import Foundation
import ImageIO

struct PosterQuery {
  let title: String, kind: String, year: String
  init?(_ file: String) {
    let path = file as NSString
    guard mime[path.pathExtension.lowercased()]?.hasPrefix("video/") == true else { return nil }
    let raw = (path.lastPathComponent as NSString).deletingPathExtension
    let episode =
      #"(?i)\b(?:s\d{1,2}[ ._-]*e\d+|\d{1,2}x\d{1,3}|cap(?:ítulo)?[ ._-]*\d+|temporada[ ._-]*\d+|episode[ ._-]*\d+)\b"#
    func match(_ pattern: String) -> String? {
      raw.range(of: pattern, options: .regularExpression).map { String(raw[$0]) }
    }
    kind = match(episode) == nil ? "movie" : "series"
    year = match(#"\b(?:19|20)\d{2}\b"#) ?? ""
    var value = raw
    for pattern in [
      episode, #"[\[\(]"#,
      #"(?i)\b(?:19\d{2}|20\d{2}|480p|720p|1080p|2160p|bluray|webrip|web-dl|hdtv|x26[45])\b"#,
    ] {
      if let r = value.range(of: pattern, options: .regularExpression) {
        value = String(value[..<r.lowerBound])
      }
    }
    title = value.replacingOccurrences(of: "[._]+", with: " ", options: .regularExpression)
      .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-")))
    guard title.count >= 2, title.count <= 120, title.rangeOfCharacter(from: .letters) != nil,
      !title.contains("@"), !title.contains("://")
    else { return nil }
  }
  var key: String {
    SHA256.hash(data: Data((kind + "|" + title.lowercased() + "|" + year).utf8)).map {
      String(format: "%02x", $0)
    }.joined()
  }
  var url: URL {
    FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(
      "com.kaoskinkae.Nautilus/Posters/" + key + ".jpg")
  }
  struct Reply: Decodable {
    struct Item: Decodable {
      let id: String, name: String, type: String
      let releaseInfo: String?
    }
    let metas: [Item]
  }
  func fetch() async throws {
    guard let query = title.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
      let endpoint = URL(
        string: "https://v3-cinemeta.strem.io/catalog/\(kind)/top/search=\(query).json")
    else { return }
    let session = URLSession(configuration: .ephemeral, delegate: Direct(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    func get(_ url: URL, _ limit: Int) async throws -> Data {
      let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 10))
      guard (response as? HTTPURLResponse)?.statusCode == 200, data.count <= limit else {
        throw URLError(.badServerResponse)
      }
      return data
    }
    let data = try await get(endpoint, 1_500_000)
    let matches = try JSONDecoder().decode(Reply.self, from: data).metas.filter {
      $0.type == kind
        && $0.name.compare(title, options: [.caseInsensitive, .diacriticInsensitive])
          == .orderedSame
        && (year.isEmpty || $0.releaseInfo?.hasPrefix(year) == true)
    }
    guard matches.count == 1, let item = matches.first,
      item.id.range(of: #"^tt[0-9]+$"#, options: .regularExpression) != nil,
      let image = URL(string: "https://images.metahub.space/poster/small/\(item.id)/img")
    else { return }
    let raw = try await get(image, 2_000_000)
    let buffer = NSMutableData()
    guard let source = CGImageSourceCreateWithData(raw as CFData, nil),
      CGImageSourceGetStatus(source) == .statusComplete,
      let thumbnail = CGImageSourceCreateThumbnailAtIndex(
        source, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 480,
        ] as CFDictionary),
      let output = CGImageDestinationCreateWithData(buffer, "public.jpeg" as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(output, thumbnail, nil)
    guard CGImageDestinationFinalize(output) else { return }
    let jpeg = buffer as Data
    try Task.checkCancellation()
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try jpeg.write(to: url, options: .atomic)
  }
}
private var loader: Task<Void, Never>?
func preparePosters() {
  loader?.cancel()
  let snapshot = state.sync { library }
  guard snapshot.online else { return }
  loader = Task.detached(priority: .background) {
    var seen = Set<String>()
    for node in snapshot.nodes.values {
      if Task.isCancelled { return }
      guard let file = node.file, let q = PosterQuery(file), localPoster(file) == nil,
        seen.insert(q.key).inserted, !safe(q.url.path)
      else { continue }
      try? await q.fetch()
      if safe(q.url.path) { state.sync { library.revision &+= 1 } }
      try? await Task.sleep(nanoseconds: 500_000_000)
    }
  }
}
