import Foundation
import History

// Local control channel. The system job runs as the owner of the media, never root.
enum Service {
  static let home = FileManager.default.homeDirectoryForCurrentUser
  static let folder = home.appendingPathComponent("Library/Application Support/Nautilus")
  static let config = folder.appendingPathComponent("Service.json")
  static let socketPath = folder.appendingPathComponent("engine.sock").path
  static func endpoint(_ listenMode: Bool) -> Int32 {
    var a = sockaddr_un()
    let path = Array(socketPath.utf8) + [UInt8(0)]
    guard path.count <= MemoryLayout.size(ofValue: a.sun_path) else { exit(1) }
    a.sun_family = sa_family_t(AF_UNIX)
    a.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: path) }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { exit(1) }
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    if listenMode { unlink(socketPath) }
    let len = socklen_t(a.sun_len)
    let result = withUnsafePointer(to: &a) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        listenMode ? bind(fd, $0, len) : connect(fd, $0, len)
      }
    }
    guard result == 0 else {
      close(fd)
      return -1
    }
    if listenMode && listen(fd, 4) != 0 { exit(1) }
    return fd
  }
  static func verified(_ fd: Int32) -> Bool {
    var uid: uid_t = 0
    var gid: gid_t = 0
    return getpeereid(fd, &uid, &gid) == 0 && uid == getuid()
  }
  static func bridge() -> Never {
    let fd = endpoint(false)
    guard fd >= 0, verified(fd) else { exit(1) }
    DispatchQueue.global().async {
      while true {
        let data = FileHandle.standardInput.availableData
        if data.isEmpty {
          shutdown(fd, SHUT_WR)
          exit(0)
        }
        guard sendAll(fd, data) else { exit(1) }
      }
    }
    let file = FileHandle(fileDescriptor: fd)
    while true {
      let data = file.availableData
      guard !data.isEmpty else { exit(1) }
      do { try FileHandle.standardOutput.write(contentsOf: data) } catch { exit(0) }
    }
  }
  typealias Settings = [String: Any]
  static func load() -> Settings {
    guard let data = try? Data(contentsOf: config),
      let object = try? JSONSerialization.jsonObject(with: data) as? Settings
    else { return [:] }
    return object
  }
  static func save(_ value: Settings) throws {
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try JSONSerialization.data(withJSONObject: value).write(to: config, options: .atomic)
  }
  static func rescan(_ settings: Settings) -> Settings {
    var result = settings
    var files = [String: [String]]()
    let excluded = Set(settings["hidden"] as? [String] ?? [])
    for (path, kind) in settings["roots"] as? [String: String] ?? [:] {
      guard
        let list = FileManager.default.enumerator(
          at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.isRegularFileKey],
          options: [.skipsHiddenFiles, .skipsPackageDescendants])
      else { continue }
      for case let file as URL in list
      where mime[file.pathExtension.lowercased()] != nil && !excluded.contains(file.path)
        && safe(file.path)
      {
        files[kind, default: []].append(file.path)
      }
    }
    result["files"] = files.mapValues {
      Set($0).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    return result
  }
  static func supervise() -> Never {
    guard getuid() != 0, FileManager.default.fileExists(atPath: config.path) else { exit(1) }
    umask(0o077)
    let fd = endpoint(true)
    guard fd >= 0 else { exit(1) }
    let manager = control
    manager.start()
    while true {
      let peer = accept(fd, nil, nil)
      guard peer >= 0 else {
        if errno == EINTR { continue }
        exit(1)
      }
      guard verified(peer) else {
        close(peer)
        continue
      }
      _ = fcntl(peer, F_SETFD, FD_CLOEXEC)
      var timeout = timeval(tv_sec: 1, tv_usec: 0)
      setsockopt(peer, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
      manager.attach(peer)
      let file = FileHandle(fileDescriptor: peer)
      var buffer = Data()
      while true {
        let data = file.availableData
        if data.isEmpty { break }
        buffer.append(data)
        while let end = buffer.firstIndex(of: 10) {
          manager.receive(Data(buffer[..<end]))
          buffer.removeSubrange(...end)
        }
      }
      manager.detach()
      close(peer)
    }
  }
}
let control = Supervisor()
final class Supervisor {
  private let queue = DispatchQueue(label: "catalog.updates")
  private let lock = NSLock()
  private var peer: Int32 = -1
  private var settings = Service.load()
  private var activity: NSObjectProtocol?
  private var timer: DispatchSourceTimer?
  private var stopped = false
  var paused: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }
  func awake() {
    if activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: [.idleSystemSleepDisabled, .background], reason: "Nautilus DLNA")
    }
  }
  private let folderWatch = FolderWatch()
  private func scanIfDetached() {
    lock.lock()
    let detached = peer < 0 && !stopped
    lock.unlock()
    guard detached else { return }
    settings = Service.rescan(settings)
    if let data = try? JSONSerialization.data(withJSONObject: settings) { update(data) }
  }
  func start() {
    awake()
    let t = DispatchSource.makeTimerSource(queue: queue)
    t.setEventHandler { [weak self] in self?.scanIfDetached() }
    timer = t
    schedule()
    t.resume()
  }
  func schedule() {
    let roots = settings["roots"] as? [String:String] ?? [:]
    folderWatch.observe(Set(roots.keys), queue: queue) { [weak self] in self?.scanIfDetached() }
    let interval = max(1, min(525600, settings["minutes"] as? Int ?? 5)) * 60
    timer?.schedule(deadline: .now() + Double(interval), repeating: .seconds(interval))
  }
  func attach(_ socket: Int32) {
    lock.lock()
    peer = socket
    lock.unlock()
    publish("Servidor activo · " + ip)
  }
  func detach() {
    lock.lock()
    peer = -1
    lock.unlock()
  }
  func publish(_ line: String) {
    lock.lock()
    defer { lock.unlock() }
    if peer >= 0 && !sendAll(peer, Data((line + "\n").utf8)) { shutdown(peer, SHUT_RDWR) }
  }
  func update(_ data: Data) {
    guard let nextConfig = try? JSONDecoder().decode(Config.self, from: data) else { return }
    var next = state.sync { library }
    next.update(nextConfig)
    state.sync { library = next }
    preparePosters()
  }
  func receive(_ data: Data) {
    queue.sync {
      guard var message = try? JSONSerialization.jsonObject(with: data) as? Service.Settings else {
        return
      }
      if message["pause"] as? Bool == true {
        lock.lock()
        stopped = true
        lock.unlock()
        if let activity {
          ProcessInfo.processInfo.endActivity(activity)
          self.activity = nil
        }
        return
      }
      if message["diagnose"] as? Bool == true {
        Task.detached { await diagnose() }
        return
      }
      guard message["roots"] is [String: String], message["files"] is [String: [String]] else {
        return
      }
      if message["name"] == nil { message["name"] = name }
      settings = message
      do { try Service.save(settings) } catch { publish("No se pudo guardar la configuración") }
      if settings["name"] as? String != name { exit(0) }
      lock.lock()
      stopped = false
      lock.unlock()
      awake()
      schedule()
      update(data)
    }
  }
}
