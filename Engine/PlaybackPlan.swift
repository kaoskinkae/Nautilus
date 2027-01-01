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
      if info.audio.isEmpty, line.contains("Audio: ") { info.audio = line }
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
