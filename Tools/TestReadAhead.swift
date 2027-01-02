import Foundation

@main
struct CheckBuffer {
  static func main() {
    var movie = ReadAhead()
    movie.configure(size: 1_572_864_000, duration: 1000)
    precondition(movie.limit == 96 && movie.warmupBytes == 1_572_864)
    for _ in 0..<20 { movie.record(100000, now: movie.sampled + 1, starved: false) }
    precondition(movie.limit == 96)
    movie.configure(size: Int64.max, duration: 1)
    precondition(movie.limit == 128 && movie.warmupBytes == 4 << 20)
    movie.configure(bytesPerSecond: 500000)
    precondition(movie.limit == 64 && movie.warmupBytes == 1 << 20)
    var unknown = ReadAhead()
    unknown.configure(size: 100, duration: 0)
    precondition(unknown.limit == 96)
    print("OK: movie bitrate, warmup bounds and missing duration")
    var window = ReadAhead()
    for _ in 0..<12 { window.record(300000, now: window.sampled + 1, starved: false) }
    precondition(window.limit == 64)
    window.record(300000, now: window.sampled + 1, starved: true)
    precondition(window.limit == 80)
    window.record(40_000_000, now: window.sampled + 1, starved: false)
    precondition(window.limit == 128)
    window.record(40_000_000, now: window.sampled + 1, starved: true)
    precondition(window.limit == 128)
    var burst = ReadAhead()
    for _ in 0..<18 { burst.record(300000,now:burst.sampled+1,starved:false) }
    burst.record(2000000,now:burst.sampled+1,starved:false)
    precondition(burst.limit > 64)
    for _ in 0..<60 { burst.record(300000,now:burst.sampled+1,starved:false) }
    precondition(burst.limit == 64)
    var queue = ReadAhead()
    for _ in 0..<12 { queue.record(3000000, now:queue.sampled+1, starved:false, queued:16000000) }
    precondition(queue.limit == 64)
    for remaining in [13000000,10000000,7000000,4000000] {
      queue.record(3000000,now:queue.sampled+1,starved:false,queued:remaining)
    }
    precondition(queue.limit > 64)
    var disk = ReadAhead()
    for _ in 0..<12 { disk.record(2000000,now:disk.sampled+1,starved:false) }
    disk.readCompleted(in:0.9)
    disk.record(2000000,now:disk.sampled+1,starved:false)
    precondition(disk.limit > 64)
    print("OK: predicted depletion and slow disk")
    print("OK: 16 MiB minimum, stall response, 32 MiB maximum")
  }
}
