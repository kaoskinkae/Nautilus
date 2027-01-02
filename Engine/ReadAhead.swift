import Foundation

// Hold about four seconds of recent throughput. Grow faster after a reader stall.
struct ReadAhead {
  var limit = 96
  private var floorBlocks = 64
  private(set) var warmupBytes = 1 << 20

  // Use the entire movie, even when the player asks for a small byte range.
  mutating func configure(size: Int64, duration: Double?) {
    guard size > 0, let duration, duration.isFinite, duration > 0 else { return }
    configure(bytesPerSecond: Double(size) / duration)
  }

  mutating func configure(bytesPerSecond rate: Double) {
    guard rate.isFinite, rate > 0 else { return }
    let bounded = min(rate, 4 * 1024 * 1024)
    floorBlocks = max(64, min(128, Int(ceil(bounded * 16 / 262144))))
    limit = floorBlocks
    warmupBytes = max(1 << 20, Int(bounded))
  }
  var bytes = 0
  var sampled = ProcessInfo.processInfo.systemUptime
  var rate = 0.0
  private var variation = 0.0
  private var reserve = 0
  private var previousQueue: Int?
  private var drain = 0.0
  private var slowRead = 0.0
  private var peak = 0.0

  mutating func applyReserve(_ blocks: Int) {
    guard blocks > 0 else { return }
    floorBlocks = min(128, floorBlocks + min(64, blocks))
    limit = max(limit, floorBlocks)
    warmupBytes = min(4 << 20, warmupBytes + min(64, blocks) * 32768)
  }

  // Exclude time spent waiting for a full queue to drain.
  mutating func readCompleted(in seconds: Double) {
    slowRead = max(slowRead, min(5, seconds))
  }

  mutating func record(_ count: Int, now: Double, starved: Bool, queued: Int? = nil) {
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
    let target = max(floorBlocks, Int(ceil(rate * (4 + 4 * variation) / 262144)))
    peak = max(current, peak * 0.85)
    if let queued, let previousQueue {
      let loss = Double(max(0, previousQueue - queued)) / elapsed
      drain = 0.6 * drain + 0.4 * loss
      // Predict depletion if the current read deficit persists for three seconds.
      if drain > 0 && Double(queued) < drain * 3 && !starved {
        reserve = max(reserve, 24)
      }
    }
    previousQueue = queued
    let extra = Int(ceil(min(64, peak * max(0, slowRead - 0.05) / 262144)))
    slowRead *= 0.75
    let desired = min(128, target + reserve + extra + Int(variation * 32))
    limit = starved ? min(128, max(limit + 16, desired)) : max(limit - 8, desired)
    sampled = now
    bytes = 0
  }
}
