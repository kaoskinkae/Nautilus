@main
struct TestDiscoveryWatch {
  static func main() {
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
