import Foundation

// Hold about four seconds of recent throughput. Grow faster after a reader stall.
struct ReadAhead {
  var limit = 96
  var bytes = 0
  var sampled = ProcessInfo.processInfo.systemUptime
  var rate = 0.0
  private var variation = 0.0
  private var reserve = 0
  mutating func record(_ count: Int, now: Double, starved: Bool) {
    bytes += count
    let elapsed = now - sampled
    guard elapsed >= 0.75 else { return }
    let current = Double(bytes) / elapsed
    if rate > 0 {
      variation = 0.8 * variation + 0.2 * min(1, abs(current-rate)/rate)
    }
    rate = rate == 0 ? current : 0.7 * rate + 0.3 * current
    // Keep an extra reserve during bursts and decay slowly after starvation.
    reserve = starved ? min(64, reserve + 16) : max(0, reserve - 2)
    let target = max(64, Int(ceil(rate * (4 + 4 * variation) / 262144)))
    let desired = min(128, target + reserve + Int(variation * 32))
    limit = starved ? min(128, max(limit + 16, desired)) : max(limit - 8, desired)
    sampled = now
    bytes = 0
  }
}
