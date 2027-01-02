@main
struct TestDiscoveryWatch {
  static func main() {
    var link = LinkWatch()
    let home = ("192.168.1.2", UInt32(1))
    let other = ("192.168.1.3", UInt32(1))
    for _ in 0..<100 { precondition(link.check(nil, original: home) == .wait) }
    precondition(link.check(home, original: home) == .rejoin)
    precondition(link.check(home, original: home) == .online)
    precondition(link.check(other, original: home) == .wait)
    precondition(link.check(home, original: home) == .rejoin)
    for _ in 0..<2 { precondition(link.check(other, original: home) == .wait) }
    precondition(link.check(other, original: home) == .rebind)
    print("OK: extended outage, recovery, transient and stable address changes")
    var watch = DiscoveryWatch()
    for i in 0..<20 { precondition(!watch.announced(now:Double(i),success:true)) }
    watch.heardSelf()
    for i in 0..<3 { precondition(!watch.announced(now:Double(i),success:true)) }
    precondition(watch.announced(now:3,success:true))
    for delay in [2,4,8,16,32,32] {
      precondition(watch.announced(now:10,success:false))
      precondition(watch.retryAt == 10 + Double(delay))
    }
    watch.resumed()
    precondition(watch.retryAt == 0)
    precondition(!watch.announced(now:50,success:true))
    watch.heardSelf()
    precondition(!watch.announced(now:51,success:true))
    print("OK: optional multicast echo, missed announcements, retry ceiling and resume")
  }
}
