import Foundation

func emit(_ line: String) {
  if daemon {
    control.publish(line)
    return
  }
  print(line)
  fflush(stdout)
}
final class Direct: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
func readXML(_ location: String, host: String) async -> XMLElement? {
  guard let url = URL(string: location), url.scheme == "http", url.host == host, url.user == nil,
    url.password == nil
  else { return nil }
  let config = URLSessionConfiguration.ephemeral
  config.timeoutIntervalForResource = 2
  config.connectionProxyDictionary = [:]
  let session = URLSession(configuration: config, delegate: Direct(), delegateQueue: nil)
  defer { session.invalidateAndCancel() }
  do {
    let (bytes, response) = try await session.bytes(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
    var data = Data()
    for try await b in bytes {
      if data.count >= 131072 { return nil }
      data.append(b)
    }
    return parseXML(data)
  } catch { return nil }
}
struct Peer: Encodable {
  let player: Bool, identifier: String, server: String
  var friendlyName: String?, modelName: String?, manufacturer: String?, modelDescription: String?
}
func devices() async {
  var found = [String: [String: String]]()
  search([renderer, device], seconds: 2.5) { host, h in
    guard host != ip, let kind = h["st"],
      [renderer, device].contains(where: { kind.hasPrefix($0.dropLast()) })
    else { return }
    if found[host] == nil || kind.contains("MediaRenderer") { found[host] = h }
  }
  var peers = [String: Peer]()
  await withTaskGroup(of: (String, Peer).self) { tasks in
    for (host, h) in found.prefix(32) {
      tasks.addTask {
        var peer = Peer(
          player: h["st"]?.contains("MediaRenderer") == true,
          identifier: String((h["usn"] ?? "").components(separatedBy: "::")[0].prefix(128)),
          server: String((h["server"] ?? "").prefix(100)))
        if let root = await readXML(h["location"] ?? "", host: host),
          let node = root.elements(forName: "device").first
        {
          func field(_ key: String) -> String? {
            node.elements(forName: key).first?.stringValue.map { String($0.prefix(80)) }
          }
          peer.friendlyName = field("friendlyName")
          let model = field("modelName") ?? ""
          let number = field("modelNumber") ?? ""
          peer.modelName = !number.isEmpty && !model.localizedCaseInsensitiveContains(number)
            ? [model,number].filter { !$0.isEmpty }.joined(separator:" ") : model
          peer.manufacturer = field("manufacturer")
          peer.modelDescription = field("modelDescription")
        }
        return (host, peer)
      }
    }
    for await (host, peer) in tasks { peers[host] = peer }
  }
  if let data = try? JSONEncoder().encode(peers) { emit(String(decoding: data, as: UTF8.self)) }
}
func diagnose() async {
  var seen = false
  search([uid], seconds: 1.5) { _, h in if h["location"] == base + "/device.xml" { seen = true } }
  let ok = await readXML(base + "/device.xml", host: ip) != nil
  emit("diagnostic\t-\t\(ip) · HTTP \(ok ? "✓":"✗") · SSDP \(seen ? "✓":"sin respuesta local")")
}

signal(SIGPIPE, SIG_IGN)
let daemon = CommandLine.arguments.contains("--service")
if CommandLine.arguments.contains("--bridge") { Service.bridge() }
if CommandLine.arguments.contains("--setup") {
  guard let d = UserDefaults(suiteName: "com.kaoskinkae.Nautilus"),
    let folders = d.dictionary(forKey: "folders") as? [String: String], !folders.isEmpty
  else { exit(1) }
  let settings: Service.Settings = [
    "name": d.string(forKey: "serverName") ?? "Nautilus",
    "language": d.string(forKey:"introLanguage") ?? String((Locale.preferredLanguages.first ?? "es").prefix(2)),
    "roots": folders.mapValues { _ in "Películas" },
    "hidden": d.stringArray(forKey: "hiddenVideos") ?? [],
    "minutes": max(1, d.object(forKey: "minutes") as? Int ?? 5),
    "profiles": d.dictionary(forKey: "devicePlayback") ?? [:],
    "playback": d.string(forKey: "playbackMode") ?? "auto",
    "online": d.bool(forKey: "onlinePosters"),
  ]
  try Service.save(Service.rescan(settings))
  exit(0)
}

let testing = CommandLine.arguments.contains("--loopback")
guard let network = testing ? ("127.0.0.1", UInt32(0xffff_ffff)) : localNetwork() else { exit(1) }
let (ip, mask) = network
if CommandLine.arguments.contains("--devices") {
  Task.detached {
    await devices()
    exit(0)
  }
  dispatchMain()
}
func decode(_ line: String) -> Config? {
  try? JSONDecoder().decode(Config.self, from: Data(line.utf8))
}
func initialConfig() -> Config? {
  if daemon {
    guard getuid() != 0,
      let data = try? JSONSerialization.data(withJSONObject: Service.rescan(Service.load()))
    else { return nil }
    return try? JSONDecoder().decode(Config.self, from: data)
  }
  return readLine().flatMap(decode)
}
guard let config = initialConfig(),
  let listener = listenHTTP(testing ? 0 : 8896) ?? listenHTTP(0)
else { exit(1) }
let base = "http://\(ip):\(listener.1)"
let name = config.name ?? "Nautilus"
let resources = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
  .deletingLastPathComponent()
var icons = [String: Data]()
for n in [48, 120, 256, 512] {
  let path = "/shell-\(n).png"
  icons[path] = try? Data(contentsOf: resources.appendingPathComponent(String(path.dropFirst())))
}
let state = DispatchQueue(label: "catalog")
var library = Catalog()
library.update(config)
preparePosters()
DispatchQueue.global().async { acceptHTTP(listener.0) }
if testing {
  emit(base)
} else {
  DispatchQueue.global().async { advertise() }
  // Watch the HTTP listener independently of SSDP multicast loopback.
  Task.detached(priority:.background) {
    var failures = 0
    while true {
      try? await Task.sleep(nanoseconds:30_000_000_000)
      if daemon && control.paused { failures = 0; continue }
      let reply = await readXML(base + "/device.xml",host:ip)
      if reply?.localName == "root" { failures = 0; continue }
      if daemon && control.paused { failures = 0; continue }
      failures += 1
      emit("diagnostic\t-\tHTTP sin respuesta · " + String(failures) + "/3")
      if failures >= 3 { activeHTTP.restartIfIdle() }
    }
  }
  DispatchQueue.global(qos: .utility).async {
    var misses = 0
    while true {
      sleep(10)
      if let current = localNetwork(), current.0 == ip && current.1 == mask {
        misses = 0
      } else {
        misses += 1
        if misses >= 2 { exit(1) }
      }
    }
  }
}

if daemon { Service.supervise() }
while let line = readLine() {
  if let config = decode(line) {
    var next = state.sync { library }
    next.update(config)
    state.sync { library = next }
    preparePosters()
  } else if line.contains("diagnose") {
    Task.detached { await diagnose() }
  }
}
