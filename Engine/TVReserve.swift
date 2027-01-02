import Foundation
import CryptoKit

// One bounded, local profile per address and player. Do not retain movie names.
enum TVReserve {
  private static let lock = NSLock()
  private static let key = "NautilusTVBufferV1"
  static func profile(host: String, agent: String, wide: Bool) -> String? {
    let player = agent.lowercased()
    guard wide || isLGPlayer(player) || ["smarttv", "smart-tv", "smart tv", "android tv", "bravia", "tizen", "hbbtv"].contains(where: player.contains) else { return nil }
    return Data(SHA256.hash(data: Data((host + "|" + player).utf8))).base64EncodedString()
  }

  static func blocks(_ profile: String, defaults: UserDefaults = .standard) -> Int {
    lock.lock()
    defer { lock.unlock() }
    let table = defaults.dictionary(forKey: key) as? [String:Int] ?? [:]
    return min(64, max(0, table[profile] ?? 0))
  }

  static func observe(_ profile: String, shortages: Int, elapsed: Double, sent: Int,
                      defaults: UserDefaults = .standard) {
    guard elapsed >= 30, sent >= 4 << 20 else { return }
    lock.lock()
    defer { lock.unlock() }
    var table = defaults.dictionary(forKey: key) as? [String:Int] ?? [:]
    let old = min(64, max(0, table[profile] ?? 0))
    let next = shortages >= 2 ? min(64, old + 16) : (shortages == 0 ? max(0, old - 8) : old)
    guard old != next else { return }
    if table.count >= 64, table[profile] == nil, let first = table.keys.first { table[first] = nil }
    table[profile] = next == 0 ? nil : next
    defaults.set(table, forKey: key)
  }
}
