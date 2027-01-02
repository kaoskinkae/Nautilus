import CryptoKit
import Foundation

let group = "239.255.255.250"
let server = "macOS/13 UPnP/1.0 Nautilus/0.4.3"
let device = "urn:schemas-upnp-org:device:MediaServer:1"
let renderer = "urn:schemas-upnp-org:device:MediaRenderer:1"
let uid: String = {
  var bytes = UUID(uuidString: "6ba7b810-9dad-11d1-80b4-00c04fd430c8")!.uuid
  var digest = Array(
    Insecure.SHA1.hash(
      data: withUnsafeBytes(of: &bytes) { Data($0) }
        + Data((ProcessInfo.processInfo.hostName + ".nautilus").utf8)
    ).prefix(16))
  digest[6] = digest[6] & 15 | 80
  digest[8] = digest[8] & 63 | 128
  return "uuid:"
    + digest.withUnsafeBytes {
      UUID(uuid: $0.loadUnaligned(as: uuid_t.self)).uuidString.lowercased()
    }
}()
func addr(_ ip: String, _ port: UInt16) -> sockaddr_in {
  var a = sockaddr_in()
  a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  a.sin_family = sa_family_t(AF_INET)
  a.sin_addr.s_addr = inet_addr(ip)
  a.sin_port = port.bigEndian
  return a
}
func address<T>(
  _ a: inout sockaddr_in,
  _ body: (UnsafeMutablePointer<sockaddr>, UnsafeMutablePointer<socklen_t>) -> T
) -> T {
  var n = socklen_t(MemoryLayout<sockaddr_in>.size)
  return withUnsafeMutablePointer(to: &a) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, &n) }
  }
}
func localNetwork() -> (String, UInt32)? {
  let fd = socket(AF_INET, SOCK_DGRAM, 0)
  defer { close(fd) }
  var a = addr(group, 1900)
  guard address(&a, { connect(fd, $0, $1.pointee) }) == 0,
    address(&a, { getsockname(fd, $0, $1) }) == 0
  else { return nil }
  let value = a.sin_addr.s_addr.bigEndian
  guard value >> 24 == 10 || value >> 20 == 0xac1 || value >> 16 == 0xc0a8 || value >> 16 == 0xa9fe
  else { return nil }
  var list: UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&list) == 0 else { return nil }
  let first = list
  defer { freeifaddrs(first) }
  while let entry = list?.pointee {
    list = entry.ifa_next
    guard let p = entry.ifa_addr, p.pointee.sa_family == AF_INET, let m = entry.ifa_netmask else {
      continue
    }
    func readIP(_ p: UnsafeMutablePointer<sockaddr>) -> UInt32 {
      p.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
    }
    if readIP(p) == a.sin_addr.s_addr, readIP(m) != 0 {
      return (String(cString: inet_ntoa(a.sin_addr)), readIP(m))
    }
  }
  return nil
}
func local(_ a: sockaddr_in) -> Bool { (a.sin_addr.s_addr & mask) == (inet_addr(ip) & mask) }
func listenHTTP(_ port: UInt16) -> (Int32, UInt16)? {
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  var a = addr(ip, port)
  var one: Int32 = 1
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
  guard address(&a, { bind(fd, $0, $1.pointee) }) == 0, listen(fd, 32) == 0,
    address(&a, { getsockname(fd, $0, $1) }) == 0
  else {
    close(fd)
    return nil
  }
  return (fd, a.sin_port.bigEndian)
}
final class HTTPActivity {
  private let lock = NSLock()
  private var count = 0
  func enter() { lock.lock(); count += 1; lock.unlock() }
  func leave() { lock.lock(); count -= 1; lock.unlock() }
  func restartIfIdle() {
    lock.lock()
    defer { lock.unlock() }
    guard count == 0, !(daemon && control.paused) else { return }
    NSLog("Nautilus: HTTP no responde. Reinicio del motor.")
    exit(1)
  }
}
let activeHTTP = HTTPActivity()
func acceptHTTP(_ fd: Int32) {
  let slots = DispatchSemaphore(value: 32)
  // launchd reloads the replacement engine only after HTTP requests have drained.
  if daemon {
    let path = CommandLine.arguments[0]
    @Sendable func inode() -> ino_t? {
      var info = stat()
      return stat(path, &info) == 0 && access(path, X_OK) == 0 ? info.st_ino : nil
    }
    if let original = inode() {
      DispatchQueue.global(qos: .utility).async {
        while true {
          sleep(30)
          guard let current = inode(), current != original else { continue }
          var held = 0
          while held < 32 && slots.wait(timeout: .now()) == .success { held += 1 }
          if held == 32 { exit(0) }
          for _ in 0..<held { slots.signal() }
        }
      }
    }
  }
  while true {
    var a = sockaddr_in()
    let client = address(&a) { accept(fd, $0, $1) }
    if client < 0 {
      if errno == EINTR { continue }
      exit(1)
    }
    guard local(a), !(daemon && control.paused), slots.wait(timeout: .now()) == .success else {
      close(client)
      continue
    }
    let host = String(cString: inet_ntoa(a.sin_addr))
    activeHTTP.enter()
    DispatchQueue.global().async {
      defer { activeHTTP.leave(); slots.signal() }
      handle(client, host)
    }
  }
}
func descriptionXML(_ single: Bool) -> String {
  let arts = (single ? [512] : [512, 256, 120, 48]).compactMap { n -> String? in
    let p = "/shell-\(n).png"
    return icons[p] == nil
      ? nil
      : "<icon><mimetype>image/png</mimetype><width>\(n)</width><height>\(n)</height><depth>32</depth><url>\(p)</url></icon>"
  }.joined()
  let list = [cd, cm].map {
    "<service><serviceType>\(service($0))</serviceType><serviceId>urn:upnp-org:serviceId:\($0)</serviceId><SCPDURL>/\($0).xml</SCPDURL><controlURL>/\($0)</controlURL><eventSubURL>/\($0)/event</eventSubURL></service>"
  }.joined()
  return """
    <root xmlns="urn:schemas-upnp-org:device-1-0" xmlns:dlna="urn:schemas-dlna-org:device-1-0">
    <specVersion><major>1</major><minor>0</minor></specVersion><device><deviceType>\(device)</deviceType>
    <friendlyName>\(esc(name))</friendlyName><manufacturer>kaoskinkae</manufacturer><modelName>Nautilus</modelName>
    <UDN>\(uid)</UDN><dlna:X_DLNADOC>DMS-1.50</dlna:X_DLNADOC><iconList>\(arts)</iconList><serviceList>\(list)</serviceList></device></root>
    """
}
private func systemSocket(_ key: String) -> Int32? {
  guard daemon else { return nil }
  let storage = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
  defer { storage.deallocate() }
  var list = storage
  var count = 0
  guard launch_activate_socket(key, &list, &count) == 0, list != storage else { return nil }
  defer { free(list) }
  guard count > 0 else { return nil }
  if count > 1 { for i in 1..<count { close(list[i]) } }
  let fd = list[0]
  _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) & ~O_NONBLOCK)
  _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
  return fd
}
private let inboundFD = systemSocket("Discovery")
private let outboundFD = systemSocket("Announcements")
private let probeFD = systemSocket("Probe")
func udp(_ listen: Bool, probe: Bool = false) -> Int32 {
  let inherited = listen ? inboundFD : (probe ? probeFD : outboundFD)
  let fd = inherited.map { dup($0) } ?? socket(AF_INET, SOCK_DGRAM, 0)
  _ = fcntl(fd, F_SETFD, FD_CLOEXEC)

  var one: Int32 = 1
  var iface = in_addr(s_addr: inet_addr(ip))
  var timeout = timeval(tv_sec: 0, tv_usec: 300000)
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
  if setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IF, &iface, 4) != 0 { exit(1) }
  if !listen && inherited == nil {
    var source = addr(ip, 0)
    guard address(&source, { bind(fd, $0, $1.pointee) }) == 0 else { exit(1) }
  }
  if listen {
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, 4)
    setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &one, 4)
    var a = addr(group, 1900)
    var membership = ip_mreq(imr_multiaddr: in_addr(s_addr: inet_addr(group)), imr_interface: iface)
    if inherited == nil && address(&a, { bind(fd, $0, $1.pointee) }) != 0 { exit(1) }
    if setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &membership, 8) != 0 && errno != EADDRINUSE {
      exit(1)
    }
  }
  return fd
}
func transmit(_ fd: Int32, _ message: String, _ target: sockaddr_in) {
  var a = target
  let n = address(&a) { sendto(fd, message, message.utf8.count, 0, $0, $1.pointee) }
  if n < 0 { emit("diagnostic\t-\tSSDP · " + String(cString: strerror(errno))) }
}
func receive(_ fd: Int32) -> (sockaddr_in, String, [String: String])? {
  var a = sockaddr_in()
  var bytes = [UInt8](repeating: 0, count: 8192)
  let n = address(&a) { recvfrom(fd, &bytes, 8192, 0, $0, $1) }
  if n < 0 && errno != EAGAIN && errno != EINTR {
    emit("diagnostic\t-\tSSDP · " + String(cString: strerror(errno)))
    sleep(1)
  }
  guard n > 0, local(a) else { return nil }
  let lines = String(decoding: bytes.prefix(n), as: UTF8.self).components(separatedBy: "\r\n")
  return (a, lines[0], headers(lines))
}
func advertise() {
  var fd = udp(true)
  var outbound = udp(false)
  var renew = ProcessInfo.processInfo.systemUptime + 120
  var previous = Date()
  var next = 0.0
  var intervals = [45, 10, 3, 1]
  while true {
    if daemon && control.paused {
      next = 0
      sleep(1)
      continue
    }
    let now = ProcessInfo.processInfo.systemUptime
    if now >= renew || Date().timeIntervalSince(previous) > 10 {
      let fresh = udp(true)
      close(fd)
      fd = fresh
      close(outbound)
      outbound = udp(false)
      renew = now + 120
      next = 0
    }
    previous = Date()
    let notify = now >= next
    let target: sockaddr_in
    let kind: String
    let prefix: String
    if notify {
      next = now + Double(intervals.popLast() ?? 25)
      target = addr(group, 1900)
      kind = "ssdp:all"
      prefix = "NOTIFY * HTTP/1.1\r\nHOST: \(group):1900\r\nNTS: ssdp:alive\r\nNT"
    } else {
      guard let (remote, line, h) = receive(fd), line.hasPrefix("M-SEARCH "), let st = h["st"]
      else { continue }
      target = remote
      kind = st.lowercased()
      prefix = "HTTP/1.1 200 OK\r\nEXT:\r\nST"
    }
    for type in ["upnp:rootdevice", uid, device, service(cd), service(cm)]
    where kind == "ssdp:all" || kind == type.lowercased() {
      let usn = type == uid ? uid : uid + "::" + type
      transmit(
        outbound,
        "\(prefix): \(type)\r\nUSN: \(usn)\r\nLOCATION: \(base)/device.xml\r\nSERVER: \(server)\r\nCACHE-CONTROL: max-age=180\r\n\r\n",
        target)
    }
    if notify { emit("Servidor activo · " + ip) }
  }
}
func search(_ types: [String], seconds: Double, _ result: (String, [String: String]) -> Void) {
  let fd = udp(false, probe: true)
  defer { close(fd) }
  for type in types {
    transmit(
      fd,
      "M-SEARCH * HTTP/1.1\r\nHOST: \(group):1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: \(type)\r\n\r\n",
      addr(group, 1900))
  }
  let deadline = ProcessInfo.processInfo.systemUptime + seconds
  while ProcessInfo.processInfo.systemUptime < deadline {
    if let (a, line, h) = receive(fd), line.hasPrefix("HTTP/1.1 200") {
      result(String(cString: inet_ntoa(a.sin_addr)), h)
    }
  }
}
