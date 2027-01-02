import Foundation

@main
struct TestTVReserve {
  static func main() {
    let name = "TestTV." + UUID().uuidString
    let db = UserDefaults(suiteName: name)!
    defer { db.removePersistentDomain(forName: name) }
    let tv = TVReserve.profile(host: "a", agent: "LG webOS", wide: false)!
    let other = TVReserve.profile(host: "b", agent: "LG webOS", wide: false)!
    precondition(TVReserve.profile(host: "c", agent: "iPhone", wide: false) == nil)
    func record(_ n: Int, seconds: Double = 60) {
      TVReserve.observe(tv, shortages: n, elapsed: seconds, sent: 8000000, defaults: db)
    }
    record(3, seconds: 4)
    precondition(TVReserve.blocks(tv, defaults: db) == 0)
    record(3)
    let extra = TVReserve.blocks(tv, defaults: UserDefaults(suiteName: name)!)
    precondition(extra == 16 && TVReserve.blocks(other, defaults: db) == 0)
    var window = ReadAhead()
    window.configure(bytesPerSecond: 500000)
    window.applyReserve(extra)
    precondition(window.limit == 80)
    for _ in 0..<10 { record(4) }
    precondition(TVReserve.blocks(tv, defaults: db) == 64)
    for _ in 0..<10 { record(0) }
    precondition(TVReserve.blocks(tv, defaults: db) == 0)
    print("OK: isolated TV profiles, short probes, reserve growth, cap and decay")
  }
}
