import Foundation

@main
struct CheckBuffer {
  static func main() {
    var window = ReadAhead()
    for _ in 0..<12 { window.record(300000, now: window.sampled + 1, starved: false) }
    precondition(window.limit == 64)
    window.record(300000, now: window.sampled + 1, starved: true)
    precondition(window.limit == 80)
    window.record(40_000_000, now: window.sampled + 1, starved: false)
    precondition(window.limit == 128)
    window.record(40_000_000, now: window.sampled + 1, starved: true)
    precondition(window.limit == 128)
    print("OK: 16 MiB minimum, stall response, 32 MiB maximum")
  }
}
