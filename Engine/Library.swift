import Foundation

let mime = [
  "mp4": "video/mp4", "m4v": "video/mp4", "mov": "video/quicktime", "avi": "video/x-msvideo",
  "mkv": "video/x-matroska", "webm": "video/webm", "mpg": "video/mpeg", "mpeg": "video/mpeg",
  "ts": "video/mp2t", "m2ts": "video/mp2t", "mp3": "audio/mpeg", "aac": "audio/aac",
  "m4a": "audio/mp4",
  "wav": "audio/wav", "flac": "audio/flac", "ogg": "audio/ogg",
]
let subtitles = [
  "srt": "application/x-subrip", "vtt": "text/vtt", "ass": "text/x-ssa", "ssa": "text/x-ssa",
]
let cd = "ContentDirectory"
let cm = "ConnectionManager"
let actions = [
  cd: [
    "Browse": (
      "ObjectID BrowseFlag Filter StartingIndex RequestedCount SortCriteria",
      "Result NumberReturned TotalMatches UpdateID"
    ),
    "GetSystemUpdateID": ("", "Id"), "GetSearchCapabilities": ("", "SearchCaps"),
    "GetSortCapabilities": ("", "SortCaps"),
  ],
  cm: ["GetProtocolInfo": ("", "Source Sink"), "GetCurrentConnectionIDs": ("", "ConnectionIDs")],
]
func service(_ key: String) -> String { "urn:schemas-upnp-org:service:\(key):1" }
func esc(_ text: String) -> String {
  text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
    .replacingOccurrences(of: ">", with: "&gt;")
}
func scpd(_ key: String) -> String {
  var states = [String: String]()
  var list = ""
  for (name, args) in actions[key] ?? [:] {
    var params = ""
    for (direction, names) in [("in", args.0), ("out", args.1)] {
      for n in names.split(separator: " ").map(String.init) {
        states[n] =
          ["StartingIndex", "RequestedCount", "NumberReturned", "TotalMatches", "UpdateID", "Id"]
            .contains(n) ? "ui4" : "string"
        params +=
          "<argument><name>\(n)</name><direction>\(direction)</direction><relatedStateVariable>\(n)</relatedStateVariable></argument>"
      }
    }
    list += "<action><name>\(name)</name><argumentList>\(params)</argumentList></action>"
  }
  let table = states.map {
    "<stateVariable sendEvents=\"no\"><name>\($0.key)</name><dataType>\($0.value)</dataType></stateVariable>"
  }.joined()
  return
    "<scpd xmlns=\"urn:schemas-upnp-org:service-1-0\"><specVersion><major>1</major><minor>0</minor></specVersion><actionList>\(list)</actionList><serviceStateTable>\(table)</serviceStateTable></scpd>"
}
struct Config: Decodable {
  let language: String?
  let online: Bool?
  let durations: [String: String]?
  let profiles: [String: String]?
  let playback: String?
  let name: String?
  let roots: [String: String]
  let files: [String: [String]]
}
func safe(_ path: String) -> Bool {
  let url = URL(fileURLWithPath: path)
  guard let resolved = realpath(path, nil) else { return false }
  defer { free(resolved) }
  return String(cString: resolved) == path
    && (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
}
struct Node: Equatable {
  let parent: String, title: String
  var file: String? = nil
  var children: [String] = []
  func caption(_ ext: String) -> String? {
    guard let file, subtitles[ext] != nil,
      mime[(file as NSString).pathExtension.lowercased()]?.hasPrefix("video") == true
    else { return nil }
    let p = (file as NSString).deletingPathExtension + "." + ext
    return safe(p) ? p : nil
  }
  func xml(_ id: String, mode: String, lg: Bool, durations: [String: String], cover: String?)
    -> String
  {
    var tag = "container"
    var type = "container.storageFolder"
    var res = ""
    var attr = " childCount=\"\(children.count)\""
    if let file, let format = mime[(file as NSString).pathExtension.lowercased()], safe(file),
      let size = try? FileManager.default.attributesOfItem(atPath: file)[.size] as? NSNumber
    {
      tag = "item"
      attr = ""
      type = format.hasPrefix("audio") ? "item.audioItem.musicTrack" : "item.videoItem"
      let suffix = (file as NSString).pathExtension.lowercased()
      var timing = ""
      if let value = durations[file], seconds(value) != nil { timing = " duration=\"\(value)\"" }
      let flags = "DLNA.ORG_FLAGS=01700000000000000000000000000000"
      res =
        "<res protocolInfo=\"http-get:*:\(format):DLNA.ORG_OP=01;DLNA.ORG_CI=0;\(flags)\" size=\"\(size)\"\(timing)>\(base)/video/\(id).\(suffix)</res>"
      if lg && format.hasPrefix("video/") {
        // Only offer the fitted stream so a player cannot select the original by size.
        res = "<res protocolInfo=\"http-get:*:video/mp2t:DLNA.ORG_OP=10;\(speedFlags)DLNA.ORG_CI=1;\(flags)\"\(timing)>\(base)/wide/\(id).ts</res>"
      } else if compatibleStream(file, mode) {
        let live =
          "<res protocolInfo=\"http-get:*:video/mp2t:DLNA.ORG_OP=10;\(speedFlags)DLNA.ORG_CI=1;\(flags)\"\(timing)>\(base)/live/\(id).ts</res>"
        res = mode != "auto" ? live + res : res + live
      }
      for (ext, m) in subtitles where caption(ext) != nil {
        let url = "\(base)/subtitles/\(id).\(ext)"
        res +=
          "<res protocolInfo=\"http-get:*:\(m):*\">\(url)</res><sec:CaptionInfoEx sec:type=\"\(ext)\">\(url)</sec:CaptionInfoEx>"
      }
    } else if file != nil {
      return ""
    }
    if let cover { res = "<upnp:albumArtURI>\(base)/cover/\(cover).jpg</upnp:albumArtURI>" + res }
    return
      "<\(tag) id=\"\(id)\" parentID=\"\(parent)\" restricted=\"1\"\(attr)><dc:title>\(esc(title))</dc:title><upnp:class>object.\(type)</upnp:class>\(res)</\(tag)>"
  }
}
struct Catalog {
  var coverIDs = [String: String]()
  var online = false
  var durations = [String: String]()
  var profiles = [String: String]()
  var mode = "auto"
  var nodes = [String: Node]()
  var ids = [String: String]()
  private var shareIDs = [String:String]()
  private func shareName(_ path:String) -> String {
    let name = (path as NSString).lastPathComponent
    switch name.lowercased() {
    case "peliculas", "películas": return "Películas"
    case "amule downloads", "emule": return "eMule"
    default: return name
    }
  }
  var revision: UInt32 = 0
  mutating func update(_ config: Config) {
    let labels = ["es":"Carpetas","en":"Folders","fr":"Dossiers","de":"Ordner",
                  "it":"Cartelle","pt":"Pastas","ru":"Папки","zh":"文件夹"]
    let language = config.language ?? String((Locale.preferredLanguages.first ?? "es").prefix(2))
    var next = [
      "0": Node(parent: "-1", title: "Nautilus", children: ["1"]),
      "1": Node(parent: "0", title: labels[language] ?? "Carpetas"),
    ]
    // Publish configured shares independently from the media found by the scan.
    let paths = config.roots.keys.sorted {
      let a = shareName($0), b = shareName($1)
      if a == b { return $0 < $1 }
      if a == "Películas" || b == "Películas" { return a == "Películas" }
      return a.localizedStandardCompare(b) == .orderedAscending
    }
    var seen = [String:Int]()
    for path in paths {
      let id = shareIDs[path] ?? String(1_000_000_000 + shareIDs.count)
      shareIDs[path] = id
      let name = shareName(path)
      seen[name,default:0] += 1
      let count = seen[name] ?? 1
      next[id] = Node(parent:"1", title:count == 1 ? name : name + " (" + String(count) + ")")
      next["1"]?.children.append(id)
    }
    for kind in ["Películas", "Series"] {
      let roots = config.roots.filter { $0.value == kind }.keys.sorted { $0.count > $1.count }
      for p in config.files[kind] ?? [] {
        guard let root = roots.first(where: { p.hasPrefix($0 == "/" ? "/" : $0 + "/") }), safe(p),
          mime[(p as NSString).pathExtension.lowercased()] != nil
        else { continue }
        guard var parent = shareIDs[root] else { continue }
        let parts = p.dropFirst(root.count).split(separator: "/")
        for (i, s) in parts.enumerated() {
          let leaf = i == parts.count - 1
          let key = leaf ? p : parent + "/" + s
          let id = ids[key] ?? String(ids.count + 2)
          ids[key] = id
          if next[id] == nil {
            next[id] = Node(
              parent: parent,
              title: leaf ? (String(s) as NSString).deletingPathExtension : String(s),
              file: leaf ? p : nil)
            next[parent]?.children.append(id)
          }
          parent = id
        }
      }
    }
    if durations != (config.durations ?? [:]) || profiles != (config.profiles ?? [:])
      || online != (config.online ?? false) || nodes != next
      || mode != (config.playback ?? "auto")
    {
      durations = config.durations ?? [:]
      profiles = config.profiles ?? [:]
      online = config.online ?? false
      mode = config.playback ?? "auto"
      revision &+= 1
      nodes = next
      coverIDs.removeAll()
      for id in next.keys.sorted() {
        guard let file = next[id]?.file,
          mime[(file as NSString).pathExtension.lowercased()]?.hasPrefix("video/") == true
        else { continue }
        var key = id
        while key != "0" && key != "1" && coverIDs[key] == nil {
          coverIDs[key] = id
          key = next[key]?.parent ?? "0"
        }
      }
    }
  }
  func soap(_ key: String, _ data: Data, lg: Bool, host: String) -> String? {
    guard let doc = parseXML(data),
      let method = doc.elements(forLocalName: "Body", uri: doc.uri).first?.children?.compactMap({
        $0 as? XMLElement
      }).first,
      let name = method.localName, method.uri == service(key), actions[key]?[name] != nil
    else { return nil }
    func arg(_ k: String) -> String? { method.elements(forName: k).first?.stringValue }
    var values: [(String, String)]
    switch name {
    case "Browse":
      let id = arg("ObjectID") ?? "0"
      guard let node = nodes[id], let offset = Int(arg("StartingIndex") ?? "0"),
        let count = Int(arg("RequestedCount") ?? "0"), offset >= 0, count >= 0
      else { return nil }
      let ids = arg("BrowseFlag") == "BrowseMetadata" ? [id] : node.children
      let page = ids.dropFirst(min(offset, ids.count)).prefix(
        count == 0 ? ids.count : min(count, ids.count))
      let items = page.compactMap {
        nodes[$0]?.xml($0, mode: playback(host), lg: lg, durations: durations, cover: coverIDs[$0])
      }
      .joined()
      let xml =
        "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" xmlns:sec=\"http://www.sec.co.kr/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">\(items)</DIDL-Lite>"
      values = [
        ("Result", xml), ("NumberReturned", String(page.count)),
        ("TotalMatches", String(ids.count)), ("UpdateID", String(revision)),
      ]
    case "GetSystemUpdateID": values = [("Id", String(revision))]
    case "GetProtocolInfo":
      values = [
        (
          "Source",
          Set(mime.values).sorted().map { "http-get:*:" + $0 + ":*" }.joined(separator: ",")
        ), ("Sink", ""),
      ]
    case "GetCurrentConnectionIDs": values = [("ConnectionIDs", "0")]
    default: values = [(name.contains("Sort") ? "SortCaps" : "SearchCaps", "")]
    }
    let body = values.map { "<\($0.0)>\(esc($0.1))</\($0.0)>" }.joined()
    return
      "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:\(name)Response xmlns:u=\"\(service(key))\">\(body)</u:\(name)Response></s:Body></s:Envelope>"
  }
}
func parseXML(_ data: Data) -> XMLElement? {
  guard !data.contains(0), let text = String(data: data, encoding: .utf8), !text.contains("<!")
  else { return nil }
  return try? XMLDocument(xmlString: text, options: .nodeLoadExternalEntitiesNever).rootElement()
}
