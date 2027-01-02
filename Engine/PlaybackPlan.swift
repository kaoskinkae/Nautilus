import Foundation

// A device override applies only to its own catalog and HTTP requests.
extension Catalog {
  func playback(_ host: String) -> String {
    switch profiles[host] {
    case "original": return "direct"
    case "compatible": return "compatible"
    case "720": return "720"
    default: return mode
    }
  }
}

func seconds(_ value: String) -> Double? {
  let pieces = value.split(separator: ":", omittingEmptySubsequences: false)
  guard pieces.count == 1 || pieces.count == 3 else { return nil }
  var result = 0.0
  for (index, piece) in pieces.enumerated() {
    guard !piece.isEmpty,
      piece.allSatisfy({ $0.isNumber || ($0 == "." && index == pieces.count - 1) }),
      let n = Double(piece), n.isFinite, n >= 0, index == 0 || n < 60
    else { return nil }
    result = result * 60 + n
  }
  return result <= 604800 ? result : nil
}
struct TimeRange {
  let start: Double
  let end: Double?
  init?(_ raw: String, reverse: Bool = false) {
    let s = raw.lowercased().replacingOccurrences(of: " ", with: "")
    guard s.hasPrefix("npt=") else { return nil }
    let interval = s.dropFirst(4).prefix { $0 != "/" }.split(
      separator: "-", omittingEmptySubsequences: false)
    guard interval.count == 2, let first = seconds(String(interval[0])) else { return nil }
    start = first
    if interval[1].isEmpty {
      end = nil
    } else {
      guard let last = seconds(String(interval[1])), reverse ? last < first : last > first else {
        return nil
      }
      end = last
    }
  }
}
let inputRestrictions = [
  "-nostdin", "-hide_banner", "-protocol_whitelist", "file", "-format_whitelist",
  "avi,matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,mpeg,mpegts",
]
private let probeCache = NSCache<NSString, MediaInfo>()
final class MediaInfo {
  var video = "", audio = ""
  private var tracks = 0
  private var score = -1
  private(set) var audioIndex = 0
  private(set) var spanish = false

  func considerAudio(_ line: String) {
    guard let marker = line.range(of: "Audio: ") else { return }
    defer { tracks += 1 }
    let prefix = line[..<marker.lowerBound].lowercased()
    let matched = prefix.range(of: #"\((spa|esp|es|castellano|español|spanish)([-_][a-z0-9]+)?\)"#, options: .regularExpression) != nil
    let lower = line.lowercased()
    let alternate = lower.contains("(comment") || lower.contains("(visual impaired)") || lower.contains("(descriptions)")
    let rank = matched ? (alternate ? 1 : 3) + (lower.contains("(default)") ? 1 : 0) : 0
    guard rank > score else { return }
    score = rank
    audio = line
    audioIndex = tracks
    spanish = matched
  }
  var duration: Double?
  static func read(_ path: String) -> MediaInfo {
    let info = MediaInfo()
    guard safe(path), let attrs = try? FileManager.default.attributesOfItem(atPath: path) else {
      return info
    }
    let key = "\(path)|\(attrs[.size] ?? "")|\(attrs[.modificationDate] ?? "")" as NSString
    if let cached = probeCache.object(forKey: key) { return cached }
    let task = Process()
    let pipe = Pipe()
    task.executableURL = resources.appendingPathComponent("Runtime/ffmpeg")
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    task.standardError = pipe
    task.arguments = inputRestrictions + ["-i", path]
    do { try task.run() } catch { return info }
    DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
      if task.isRunning { task.terminate() }
    }
    var data = Data()
    while true {
      let next = pipe.fileHandleForReading.availableData
      if next.isEmpty { break }
      data.append(next.prefix(max(0, 131072 - data.count)))
    }
    task.waitUntilExit()
    for line in String(decoding: data, as: UTF8.self).components(separatedBy: "\n") {
      if let range = line.range(of: "Duration: ") {
        info.duration = seconds(String(line[range.upperBound...].prefix { $0 != "," }))
      }
      guard line.trimmingCharacters(in: .whitespaces).hasPrefix("Stream #0:") else { continue }
      if info.video.isEmpty, line.contains("Video: ") { info.video = line }
      info.considerAudio(line)
    }
    if !info.video.isEmpty {
      probeCache.countLimit = 512
      probeCache.setObject(info, forKey: key)
    }
    return info
  }
  var canCopyVideo: Bool {
    video.contains("Video: h264 ") && video.contains("yuv420p(")
      || video.contains("Video: h264 ") && video.contains("yuv420p,")
  }
  var canCopyAudio: Bool {
    audio.isEmpty
      || (audio.contains("Audio: aac") && (audio.contains("stereo") || audio.contains("mono")))
  }
}

// webOS also identifies itself as Web0S (zero) on LG's built-in player.
func isLGPlayer(_ agent: String) -> Bool {
  let text = agent.lowercased()
  return ["lge", "lg tv", "lg smart", "webos", "web0s", "netcast", "lg dlna"].contains {
    text.contains($0)
  }
}

extension MediaInfo {
  private func pair(_ pattern: String) -> (Int, Int)? {
    guard let regex = try? NSRegularExpression(pattern: pattern),
      let match = regex.firstMatch(in: video, range: NSRange(video.startIndex..., in: video)),
      let x = Range(match.range(at: 1), in: video), let y = Range(match.range(at: 2), in: video),
      let a = Int(video[x]), let b = Int(video[y]), a > 0, b > 0 else { return nil }
    return (a,b)
  }
  var dimensions: (Int,Int)? { pair(#"\b(\d{2,5})x(\d{2,5})\b"#) }
  var isWidescreen: Bool {
    guard let (w,h) = pair(#"DAR (\d{1,8}):(\d{1,8})"#) ?? dimensions else { return false }
    return w * 9 == h * 16
  }
}

func wideFilter(_ width:Int, _ height:Int) -> String {
  // Crop around the centre in display coordinates, accounting for anamorphic pixels.
  "crop=w='min(iw,ih*16/9/sar)':h='min(ih,iw*sar*9/16)',scale=\(width):\(height),setsar=1"
}
