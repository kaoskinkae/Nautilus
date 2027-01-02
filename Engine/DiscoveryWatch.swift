import Foundation

struct LinkWatch {
  enum Action { case online, wait, rejoin, rebind }
  private var offline = false
  private var candidate = ""
  private var samples = 0

  mutating func check(_ current: (String, UInt32)?, original: (String, UInt32)) -> Action {
    if let current, current == original {
      samples = 0
      defer { offline = false }
      return offline ? .rejoin : .online
    }
    offline = true
    guard let current else { samples = 0; return .wait }
    let key = current.0 + "/" + String(current.1)
    samples = candidate == key ? samples + 1 : 1
    candidate = key
    // Only rebind through the supervisor after the new address settles.
    return samples >= 3 ? .rebind : .wait
  }
}

// A missing multicast echo is meaningful only on networks that previously
// returned our own announcements. It must never terminate a video stream.
struct DiscoveryWatch {
  private var echoSeen = false
  private var awaitingEcho = false
  private var misses = 0
  private var failures = 0
  private(set) var retryAt = 0.0

  mutating func heardSelf() {
    echoSeen = true
    awaitingEcho = false
    misses = 0
  }
  mutating func announced(now: Double, success: Bool) -> Bool {
    guard success else {
      failures = min(5, failures + 1)
      retryAt = now + Double(1 << failures)
      return true
    }
    failures = 0
    retryAt = 0
    if echoSeen && awaitingEcho { misses += 1 }
    awaitingEcho = true
    if misses >= 3 {
      misses = 0
      echoSeen = false
      return true
    }
    return false
  }
  mutating func resumed() {
    failures = 0
    misses = 0
    awaitingEcho = false
    retryAt = 0
  }
}
