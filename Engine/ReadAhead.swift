import Foundation

// Hold about four seconds of recent throughput. Grow faster after a reader stall.
struct ReadAhead {
  var limit = 64
  var bytes = 0
  var sampled = ProcessInfo.processInfo.systemUptime
  var rate = 0.0
  mutating func record(_ count: Int, now: Double, starved: Bool) {
    bytes += count
    let elapsed = now - sampled
    guard elapsed >= 0.75 else { return }
    let current = Double(bytes) / elapsed
    rate = rate == 0 ? current : 0.7 * rate + 0.3 * current
    let target = min(128, max(16, Int(ceil(rate * 4 / 262144))))
    limit = starved ? min(128, max(limit + 16, target)) : max(limit - 8, target)
    sampled = now
    bytes = 0
  }
}
