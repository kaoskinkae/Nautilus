import History
import Foundation

func compatibleStream(_ file: String, _ mode: String) -> Bool {
  let ext = (file as NSString).pathExtension.lowercased()
  guard mime[ext]?.hasPrefix("video/") == true else { return false }
  return ["force", "compatible", "720"].contains(mode)
    || (mode == "auto" && ["avi", "webm"].contains(ext))
}

private let encoders = DispatchSemaphore(value: 2)
private let baseHeader =
  "HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nConnection: close\r\nAccept-Ranges: none\r\ntransferMode.dlna.org: Streaming\r\ncontentFeatures.dlna.org: DLNA.ORG_OP=10;\(speedFlags)DLNA.ORG_CI=1;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n"

func live(
  _ fd: Int32, _ path: String, _ headOnly: Bool, _ headers: [String: String], _ mode: String,
  _ journal: Journal?,
  _ activity: @escaping (String, String?) -> Void, tv: String?, wide: Bool = false
) {
  func respondError(_ status: String) {
    journal?.finish(0,status,error:true)
    _ = sendAll(
      fd, Data("HTTP/1.1 \(status)\r\nConnection: close\r\nContent-Length: 0\r\n\r\n".utf8))
  }
  guard let rate = scanRate(headers["playspeed.dlna.org"]) else {
    return respondError("406 Not Acceptable")
  }
  let request = headers["timeseekrange.dlna.org"]
  let seek = request.flatMap { TimeRange($0, reverse: rate < 0) }
  if request != nil && seek == nil { return respondError("400 Bad Request") }
  if seek == nil, let range = headers["range"], !range.lowercased().hasPrefix("bytes=0-") {
    return respondError("416 Range Not Satisfiable")
  }
  guard encoders.wait(timeout: .now()) == .success else {
    return respondError("503 Service Unavailable")
  }
  defer { encoders.signal() }
  let info = MediaInfo.read(path)
  let start = seek?.start ?? (rate < 0 ? (info.duration ?? 0) : 0)
  if rate != 1 && info.duration == nil { return respondError("406 Not Acceptable") }
  if rate < 0 && start <= 0 { return respondError("416 Range Not Satisfiable") }
  if let total = info.duration, start > total || (start == total && rate > 0) {
    return respondError("416 Range Not Satisfiable")
  }
  let end = rate < 0 ? (seek?.end ?? 0) : min(seek?.end ?? .infinity, info.duration ?? .infinity)
  let totalText = info.duration.map { String(format: "%.3f", $0) } ?? "*"
  let endText = end.isFinite ? String(format: "%.3f", end) : ""
  let timeHeader =
    "TimeSeekRange.dlna.org: npt=\(String(format:"%.3f",start))-\(endText)/\(totalText)\r\n"
  let speedHeader = rate == 1 ? "" : "PlaySpeed.dlna.org: speed=\(rate)\r\n"
  let liveHeader =
    baseHeader + speedHeader + (seek == nil && info.duration == nil ? "" : timeHeader) + "\r\n"
  if headOnly {

    _ = sendAll(fd, Data(liveHeader.utf8))
    return
  }
  if rate != 1 { return scanVideo(fd, path, rate, start, end, liveHeader, journal, activity, wide: wide) }
  let limited = mode == "720"
  let copy = mode != "force" && !limited && info.canCopyVideo && seek == nil && (!wide || info.isWidescreen)
  let plans = copy ? ["copy", "hardware", "software"] : ["hardware", "software"]
  for plan in plans {
    let hardware = plan == "hardware"
    let child = Process()
    let pipe = Pipe()
    let input = pipe.fileHandleForReading
    child.executableURL = resources.appendingPathComponent("Runtime/ffmpeg")
    child.standardInput = FileHandle.nullDevice
    child.standardOutput = pipe
    child.standardError = FileHandle.nullDevice
    let copyAudio = (!wide || start == 0) && info.canCopyAudio && mode != "force" && plan != "software"
    let dimensions = limited || (wide && (info.dimensions?.1 ?? 1080) <= 720) ? (1280, 720) : (1920, 1080)
    var args = inputRestrictions + ["-v", "error"]
    if start > 0 { args += ["-ss", String(start)] }
    args += ["-i", path, "-map", "0:v:0", "-map", "0:a:\(info.audioIndex)?"]
    if seek?.end != nil { args += ["-t", String(end - start)] }
    if plan == "copy" {
      args += ["-c:v", "copy", "-bsf:v", "h264_mp4toannexb"]
    } else {
      args += [
        "-vf",
        wide ? wideFilter(dimensions.0, dimensions.1) : "scale=w='min(\(dimensions.0),iw)':h='min(\(dimensions.1),ih)':force_original_aspect_ratio=decrease:force_divisible_by=2",
        "-pix_fmt", "yuv420p",
      ]
      args +=
        hardware
        ? ["-c:v", "h264_videotoolbox", "-allow_sw", "0", "-b:v", limited ? "2800k" : "5M"]
        : ["-c:v", "libx264", "-preset", "superfast", "-threads", "4", "-crf", "22"]
      args += [
        "-maxrate", limited ? "3500k" : "6M", "-bufsize", limited ? "7M" : "12M", "-g", "48",
      ]
    }
    args += copyAudio ? ["-c:a", "copy"] : ["-c:a", "aac", "-ac", "2", "-b:a", "160k"]
    if info.spanish { args += ["-metadata:s:a:0", "language=spa"] }
    child.arguments = args + ["-f", "mpegts", "pipe:1"]
    do { try child.run() } catch { return respondError("503 Service Unavailable") }
    func stop() {
      if child.isRunning {
        child.terminate()
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
          if child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
      }
    }
    defer {
      try? input.close()
      stop()
      child.waitUntilExit()
    }
    // Do not commit the HTTP response until the encoder produced usable bytes.
    // Hardware must deliver real output quickly, not only the first TS packet.
    var first = Data()
    var chunk = [UInt8](repeating: 0, count: 32768)
    var ended = false
    let deadline = ProcessInfo.processInfo.systemUptime + (hardware ? 5 : 15)
    while first.count < 32768 && !ended {
      let left = deadline - ProcessInfo.processInfo.systemUptime
      var probe = pollfd(fd: input.fileDescriptor, events: Int16(POLLIN), revents: 0)
      guard left > 0, poll(&probe, 1, Int32(left * 1000)) > 0 else { break }
      let n = read(input.fileDescriptor, &chunk, chunk.count)
      if n > 0 { first.append(contentsOf: chunk.prefix(n)) } else { ended = true }
    }
    if ended { child.waitUntilExit() }
    let usable =
      ended ? child.terminationStatus == 0 : (first.count >= 32768 || !hardware)
    guard first.first == 0x47, usable else { continue }
    guard sendAll(fd, Data(liveHeader.utf8)), sendAll(fd, first) else { journal?.finish(0,"Conexión cerrada"); return }
    activity("start", nil)
    defer { activity("end", nil) }
    let route =
      plan == "copy"
      ? (copyAudio ? "Sin recodificar" : "Vídeo original · audio AAC")
      : (hardware ? "VideoToolbox" : "CPU") + (limited ? " · hasta 720p" : " · H.264")
    activity("route", route + (wide ? " · 16:9" : "") + (seek == nil ? "" : " · salto a \(Int(start)) s"))
    let transfer = Stream()
    if plan == "copy" {
      let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber
      transfer.window.configure(size: size?.int64Value ?? 0, duration: info.duration)
    } else {
      // Encoder ceiling plus audio and MPEG-TS overhead.
      transfer.window.configure(bytesPerSecond: (limited ? 3_500_000 : 6_000_000) * 1.15 / 8)
    }
    transfer.tvProfile = tv
    transfer.journal = journal
    transfer.run(fd, input, Int64.max, cancel: stop) { level, rate, status in
      activity("buffer", String(level))
      activity("metric", String(format: "%.1f Mbps · ", rate) + status)
    }
    if !transfer.disconnected { child.waitUntilExit() }
    let failed = !transfer.disconnected && child.terminationStatus != 0
    journal?.finish(first.count + transfer.sent,transfer.disconnected ? "Conexión cerrada" : (failed ? "Error FFmpeg" : "Fin de flujo"),error:failed)
    return
  }
  respondError("422 Unprocessable Content")
}
