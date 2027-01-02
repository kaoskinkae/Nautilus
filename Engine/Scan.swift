import History
import Foundation

let scanSpeeds = [2, 4, 8, -2, -4, -8]
let speedFlags = "DLNA.ORG_PS=" + scanSpeeds.map(String.init).joined(separator: ",") + ";"
func scanRate(_ text: String?) -> Int? {
  guard let text else { return 1 }
  let raw = text.lowercased().replacingOccurrences(of: " ", with: "")
  guard raw.hasPrefix("speed=") else { return nil }
  let parts = raw.dropFirst(6).split(separator: "/", omittingEmptySubsequences: false)
  guard (1...2).contains(parts.count), let n = Int(parts[0]),
    let d = Int(parts.count == 2 ? parts[1] : "1"), d > 0, n % d == 0
  else { return nil }
  let rate = n / d
  return rate == 1 || scanSpeeds.contains(rate) ? rate : nil
}

// Reverse only short, downscaled windows. A single encoder keeps transport
// stream timestamps and continuity counters increasing across windows.
func scanVideo(
  _ fd: Int32, _ path: String, _ rate: Int, _ start: Double, _ end: Double, _ header: String,
  _ journal: Journal?,
  _ activity: @escaping (String, String?) -> Void, wide: Bool = false
) {
  let encoder = Process()
  let source = Pipe()
  let output = Pipe()
  let ff = resources.appendingPathComponent("Runtime/ffmpeg")
  encoder.executableURL = ff
  encoder.standardInput = source
  encoder.standardOutput = output
  encoder.standardError = FileHandle.nullDevice
  encoder.arguments = [
    "-v", "error", "-f", "rawvideo", "-pix_fmt", "yuv420p", "-s", "640x360", "-framerate", "12",
    "-i", "pipe:0", "-an", "-c:v", "libx264", "-threads", "2", "-preset", "ultrafast", "-tune",
    "zerolatency", "-g", "12", "-f", "mpegts", "-muxdelay", "0", "pipe:1",
  ]
  func fail() {
    journal?.finish(0,"503",error:true)
    _ = sendAll(
      fd,
      Data(
        "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
  }
  do { try encoder.run() } catch { return fail() }
  let workers = DispatchGroup()
  let writer = source.fileHandleForWriting
  DispatchQueue.global(qos: .userInitiated).async(group: workers) {
    defer { try? writer.close() }
    var cursor = start
    let step = Double(abs(rate)) * 2
    while encoder.isRunning && (rate < 0 ? cursor > end : cursor < end) {
      let lo = rate < 0 ? max(end, cursor - step) : cursor
      let hi = rate < 0 ? cursor : min(end, cursor + step)
      let reader = Process()
      let pipe = Pipe()
      reader.executableURL = ff
      reader.standardInput = FileHandle.nullDevice
      reader.standardOutput = pipe
      reader.standardError = FileHandle.nullDevice
      let sizing = wide ? wideFilter(640, 360) : "scale=640:360:force_original_aspect_ratio=decrease:force_divisible_by=2,pad=640:360:(ow-iw)/2:(oh-ih)/2,setsar=1"
      let filter =
        "trim=duration=\(hi-lo),setpts=PTS-STARTPTS,fps=12/\(abs(rate)),\(sizing),format=yuv420p"
        + (rate < 0 ? ",reverse" : "")
      reader.arguments =
        inputRestrictions + [
          "-v", "error", "-threads", "3", "-ss", String(lo), "-t", String(hi - lo), "-i", path,
          "-map", "0:v:0", "-vf", filter, "-frames:v", "24", "-threads", "1", "-f", "rawvideo",
          "pipe:1",
        ]
      do { try reader.run() } catch { return }
      DispatchQueue.global().asyncAfter(deadline: .now() + 12) {
        if reader.isRunning { kill(reader.processIdentifier, SIGKILL) }
      }
      let frames = pipe.fileHandleForReading.readDataToEndOfFile()
      reader.waitUntilExit()
      guard !frames.isEmpty, frames.count % (640 * 360 * 3 / 2) == 0 else { return }
      do { try writer.write(contentsOf: frames) } catch { return }
      cursor = rate < 0 ? lo : hi
    }
  }
  let input = output.fileHandleForReading
  defer {
    try? input.close()
    if encoder.isRunning { encoder.terminate() }
    encoder.waitUntilExit()
    workers.wait()
  }
  guard let first = try? input.read(upToCount: 188), first.first == 0x47 else { return fail() }
  guard sendAll(fd, Data(header.utf8)), sendAll(fd, first) else { journal?.finish(0,"Conexión cerrada"); return }
  activity("start", nil)
  defer { activity("end", nil) }
  activity("route", (rate < 0 ? "⏪ Retroceso" : "⏩ Avance") + " ×\(abs(rate))")
  var sent = first.count
  while let data = try? input.read(upToCount: 32768), !data.isEmpty {
    if !sendAll(fd, data) { journal?.finish(sent,"Conexión cerrada"); return }
    sent += data.count
  }
  journal?.finish(sent,"Fin de búsqueda")
}
