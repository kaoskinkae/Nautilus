import History
import Foundation

func headers(_ lines: [String]) -> [String: String] {
  var result = [String: String]()
  for line in lines.dropFirst() {
    let fields = line.split(separator: ":", maxSplits: 1)
    if fields.count == 2 {
      result[fields[0].lowercased()] = fields[1].trimmingCharacters(in: .whitespaces)
    }
  }
  return result
}
func sendAll(_ fd: Int32, _ data: Data) -> Bool {
  data.withUnsafeBytes { raw in
    var sent = 0
    while sent < raw.count {
      let n = send(fd, raw.baseAddress!.advanced(by: sent), raw.count - sent, 0)
      if n < 0 && errno == EINTR { continue }
      guard n > 0 else { return false }
      sent += n
    }
    return true
  }
}
func bounds(_ range: String, _ size: Int64) -> (Int64, Int64)? {
  guard range.hasPrefix("bytes="), size > 0 else { return nil }
  let parts = range.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
  guard parts.count == 2 else { return nil }
  if parts[0].isEmpty {
    guard let count = Int64(parts[1]), count > 0 else { return nil }
    return (max(0, size - count), size - 1)
  }
  guard let start = Int64(parts[0]), let end = parts[1].isEmpty ? size - 1 : Int64(parts[1]),
    start >= 0, start < size, end >= start
  else { return nil }
  return (start, min(size - 1, end))
}

let pool = DispatchSemaphore(value: 4)
final class Stream {
  let lock = NSCondition()
  var blocks = [Data]()
  var first = 0, queued = 0
  var sent = 0
  var disconnected = false
  var journal: Journal?
  var window = ReadAhead()
  var tvProfile: String?
  var finished = false, cancelled = false
  func run(
    _ fd: Int32, _ file: FileHandle, _ length: Int64, cancel: () -> Void = {},
    _ report: @escaping (Int, Double, String) -> Void
  ) {
    let chunk = 256 * 1024
    guard length > chunk, pool.wait(timeout: .now()) == .success else {
      var left = length
      while left > 0, let data = try? file.read(upToCount: min(chunk, Int(left))), !data.isEmpty {
        guard sendAll(fd,data) else { disconnected = true; return }
        sent += data.count
        left -= Int64(data.count)
      }
      return
    }
    let beganSending = ProcessInfo.processInfo.systemUptime
    var shortages = 0
    if let tvProfile { window.applyReserve(TVReserve.blocks(tvProfile)) }
    defer {
      if let tvProfile {
        TVReserve.observe(tvProfile, shortages: shortages,
          elapsed: ProcessInfo.processInfo.systemUptime - beganSending, sent: sent)
      }
    }
    let reader = DispatchGroup()
    DispatchQueue.global(qos: .utility).async(group: reader) { [self] in
      defer {
        lock.lock()
        finished = true
        lock.broadcast()
        lock.unlock()
      }
      var left = length
      while left > 0 {
        lock.lock()
        while queued >= window.limit * chunk && !cancelled { lock.wait() }
        let stop = cancelled
        lock.unlock()
        let reading = ProcessInfo.processInfo.systemUptime
        guard !stop, let data = try? file.read(upToCount: min(chunk, Int(left))), !data.isEmpty
        else { return }
        left -= Int64(data.count)
        lock.lock()
        window.readCompleted(in: ProcessInfo.processInfo.systemUptime - reading)
        blocks.append(data)
        queued += data.count
        lock.signal()
        lock.unlock()
      }
    }
    defer {
      lock.lock()
      cancelled = true
      lock.broadcast()
      lock.unlock()
      cancel()
      reader.wait()
      pool.signal()
    }
    // Keep measuring the queue while the socket is blocked by the player.
    let meterQueue = DispatchQueue(label: "Nautilus.buffer")
    let meter = DispatchSource.makeTimerSource(queue: meterQueue)
    meter.schedule(deadline: .now(), repeating: .milliseconds(250))
    var previous = 0
    var sampled = ProcessInfo.processInfo.systemUptime
    var lastProgress = sampled
    meter.setEventHandler { [self] in
      lock.lock()
      let level = min(100, queued * 100 / (window.limit * chunk))
      let buffered = queued, capacity = window.limit * chunk
      let current = sent
      let empty = queued == 0
      lock.unlock()
      let now = ProcessInfo.processInfo.systemUptime
      if current != previous { lastProgress = now }
      let speed = Double(current - previous) * 8 / max(0.001, now - sampled) / 1_000_000
      previous = current
      sampled = now
      let status =
        now - lastProgress < 2
        ? "Envío" : (empty ? "Esperando datos del Mac" : "Esperando al reproductor o la red")
      journal?.tick(current,level)
      if let json = journal?.liveData(bytes:current,level:level,queued:buffered,
        capacity:capacity,rate:speed,status:status) {
        emit("meter\t-\t" + json)
      }
      report(level, speed, status)
    }
    meter.resume()
    defer {
      meter.cancel()
      meterQueue.sync {}
    }

    // Build a short reserve without delaying startup indefinitely on slow disks.
    let warmup = Date().addingTimeInterval(0.45)
    lock.lock()
    while !finished && queued < min(length, Int64(window.warmupBytes)) {
      if !lock.wait(until: warmup) { break }
    }
    lock.unlock()
    var starved = false
    while true {
      lock.lock()
      while queued == 0 && !finished {
        let began = ProcessInfo.processInfo.systemUptime
        lock.wait()
        let delay = ProcessInfo.processInfo.systemUptime - began
        if delay > 0.05 { starved = true }
        if delay > 0.25 && sent > 0 && queued > 0 { shortages += 1 }
      }
      guard queued > 0 else {
        lock.unlock()
        return
      }
      let data = blocks[first]
      blocks[first] = Data()
      first += 1
      if first >= 128 && first * 2 >= blocks.count {
        blocks.removeFirst(first)
        first = 0
      }
      queued -= data.count

      lock.signal()
      lock.unlock()

      if !sendAll(fd, data) { disconnected = true; return }
      lock.lock()
      sent += data.count
      let last = window.sampled
      window.record(data.count, now: ProcessInfo.processInfo.systemUptime, starved: starved, queued: finished ? nil : queued)
      if last != window.sampled {
        starved = false
        lock.signal()
      }
      lock.unlock()
    }
  }
}

func handle(_ fd: Int32, _ host: String) {
  defer { close(fd) }
  var timeout = timeval(tv_sec: 10, tv_usec: 0)
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
  timeout.tv_sec = 180
  setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
  var raw = Data()
  var buf = [UInt8](repeating: 0, count: 8192)
  func more() -> Bool {
    let n = recv(fd, &buf, 8192, 0)
    if n <= 0 { return false }
    raw.append(contentsOf: buf.prefix(n))
    return true
  }
  let sep = Data("\r\n\r\n".utf8)
  while raw.range(of: sep) == nil { if raw.count > 32768 || !more() { return } }
  guard let end = raw.range(of: sep) else { return }
  let lines = String(decoding: raw[..<end.lowerBound], as: UTF8.self).components(
    separatedBy: "\r\n")
  let req = lines[0].split(separator: " ")
  guard req.count == 3 else { return }
  let verb = req[0]
  let target = String(req[1])
  let relative = target.hasPrefix(base + "/") ? String(target.dropFirst(base.count)) : target
  let path = String(relative.prefix { $0 != "?" })
  let h = headers(lines)
  let agent = String((h["user-agent"] ?? "DLNA").filter { !$0.isNewline && $0 != "\t" }.prefix(72))
  var journal: Journal?
  func event(_ kind: String, _ value: String? = nil) {
    if kind == "end", let journal { emit("meterEnd\t-\t" + journal.transferID) }
    if kind == "route" { journal?.route(value ?? "") }
    if host != ip { emit(kind + "\t" + host + "\t" + (value ?? agent)) }
  }
  func head(_ status: String, _ size: Int64, _ type: String, _ extra: String = "") -> Bool {
    sendAll(
      fd,
      Data(
        "HTTP/1.1 \(status)\r\nServer: \(server)\r\nConnection: close\r\nContent-Type: \(type)\r\nContent-Length: \(size)\r\n\(extra)\r\n"
          .utf8))
  }
  func fail(_ status: String = "404 Not Found", _ extra: String = "") {
    journal?.finish(0,status,error:true)
    _ = head(status, 0, "text/plain", extra)
  }
  func reply(_ data: Data, _ type: String) {
    event("visit")
    if head("200 OK", Int64(data.count), type, "Vary: User-Agent\r\n"), verb != "HEAD" {
      _ = sendAll(fd, data)
    }
  }
  func xml(_ text: String) {
    reply(
      Data(("<?xml version=\"1.0\" encoding=\"utf-8\"?>" + text).utf8), "text/xml; charset=utf-8")
  }
  let catalog = state.sync { library }
  let key = String(path.dropFirst())
  if verb == "POST" {
    guard let len = Int(h["content-length"] ?? ""), (1...65536).contains(len) else {
      return fail("400 Bad Request")
    }
    while raw.count < end.upperBound + len { if !more() { return } }
    let lg = isLGPlayer(h["user-agent"] ?? agent)
    guard let text = catalog.soap(key, Data(raw[end.upperBound...].prefix(len)), lg: lg, host: host)
    else {
      return fail("400 Bad Request")
    }
    return xml(text)
  }
  guard verb == "GET" || verb == "HEAD" else { return fail("405 Method Not Allowed") }
  if path == "/device.xml" { return xml(descriptionXML(agent.lowercased().contains("8player"))) }
  for k in actions.keys where path == "/" + k + ".xml" { return xml(scpd(k)) }
  if let data = icons[path] { return reply(data, "image/png") }
  let parts = path.split(separator: "/")
  guard parts.count == 2 else { return fail() }
  let id = (String(parts[1]) as NSString).deletingPathExtension
  guard let node = catalog.nodes[id] else { return fail() }
  if path == "/cover/" + id + ".jpg", let file = node.file {
    guard let data = artwork(file, online: catalog.online) else { return fail() }
    if head("200 OK", Int64(data.count), "image/jpeg", "Cache-Control: private, max-age=300\r\n"),
      verb != "HEAD"
    {
      _ = sendAll(fd, data)
    }
    return
  }
  if !testing, verb == "GET", let file = node.file, ["live","video","wide"].contains(String(parts[0])) {
    journal = Journal(host:host,agent:agent,file:file)
  }
  let tv = testing || verb != "GET" ? nil :
    TVReserve.profile(host: host, agent: agent, wide: parts[0] == "wide")
  if path == "/wide/" + id + ".ts", let file = node.file, safe(file),
    compatibleStream(file, "compatible") {
    return live(fd, file, verb == "HEAD", h, catalog.playback(host), journal, event, tv: tv, wide: true)
  }
  if path == "/live/" + id + ".ts", let file = node.file, safe(file),
    compatibleStream(file, catalog.playback(host))
  {
    return live(fd, file, verb == "HEAD", h, catalog.playback(host), journal, event, tv: tv)
  }
  let suffix = ((node.file ?? "") as NSString).pathExtension.lowercased()
  let video = path == "/video/" + id || path == "/video/" + id + "." + suffix

  let ext = (path as NSString).pathExtension
  guard
    let file = video
      ? node.file : (path == "/subtitles/" + id + "." + ext ? node.caption(ext) : nil),
    safe(file),
    let type = video ? mime[(file as NSString).pathExtension.lowercased()] : subtitles[ext]
  else { return fail() }
  let descriptor = open(file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
  guard descriptor >= 0 else { return fail() }
  let stream = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
  defer { try? stream.close() }
  var info = stat()
  guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return fail() }
  let size = info.st_size
  var start: Int64 = 0
  var last = size - 1
  var extra = "Accept-Ranges: bytes\r\ntransferMode.dlna.org: Streaming\r\n"
  if let r = h["range"] {
    guard let pair = bounds(r.lowercased().replacingOccurrences(of: " ", with: ""), size) else {
      return fail("416 Range Not Satisfiable", "Content-Range: bytes */\(size)\r\n")
    }
    (start, last) = pair
    extra += "Content-Range: bytes \(start)-\(last)/\(size)\r\n"
  }
  if video || h["getcontentfeatures.dlna.org"] == "1" {
    extra +=
      "contentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n"
  }
  if video, h["getcaptioninfo.sec"] != nil,
    let s = subtitles.keys.sorted().first(where: { node.caption($0) != nil })
  {
    extra += "CaptionInfo.sec: \(base)/subtitles/\(id).\(s)\r\n"
  }
  let count = last - start + 1
  guard lseek(descriptor, start, SEEK_SET) == start,
    head(h["range"] == nil ? "200 OK" : "206 Partial Content", count, type, extra), verb != "HEAD"
  else { return }
  event("start")
  defer { event("end") }
  event("route", "Directa" + (start > 0 ? " · byte " + String(start) : ""))
  let transfer = Stream()
  if video {
    transfer.tvProfile = tv
    transfer.window.configure(size: size, duration: catalog.durations[file].flatMap(seconds))
  }
  transfer.journal = journal
  defer {
    let complete = transfer.sent == count
    journal?.finish(transfer.sent, complete ? (count == size ? "Archivo enviado" : "Rango enviado") :
      (transfer.disconnected ? "Conexión cerrada" : "Lectura incompleta"),error: !complete && !transfer.disconnected)
  }
  transfer.run(fd, stream, count) { level, rate, status in
    event("buffer", String(level))
    event("metric", String(format: "%.1f Mbps · ", rate) + status)
  }
}
