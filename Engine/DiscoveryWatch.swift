import Foundation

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
    misses = 0
    awaitingEcho = false
    retryAt = 0
  }
}
