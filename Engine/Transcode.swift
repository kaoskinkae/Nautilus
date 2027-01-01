import Foundation

func compatibleStream(_ file: String, _ mode: String) -> Bool {
  let ext = (file as NSString).pathExtension.lowercased()
  guard mime[ext]?.hasPrefix("video/") == true else { return false }
  return mode == "force" || (mode == "auto" && ["avi", "webm"].contains(ext))
}

private let encoders = DispatchSemaphore(value: 2)
private let liveHeader =
  "HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nConnection: close\r\nAccept-Ranges: none\r\ntransferMode.dlna.org: Streaming\r\ncontentFeatures.dlna.org: DLNA.ORG_OP=00;DLNA.ORG_CI=1;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n\r\n"

func live(_ fd: Int32, _ path: String, _ headOnly: Bool, _ activity: (String, String?) -> Void) {
  func respondError(_ status: String) {
    _ = sendAll(
      fd, Data("HTTP/1.1 \(status)\r\nConnection: close\r\nContent-Length: 0\r\n\r\n".utf8))
  }
  if headOnly {
    _ = sendAll(fd, Data(liveHeader.utf8))
    return
  }
  guard encoders.wait(timeout: .now()) == .success else { return respondError("503 Service Unavailable") }
  defer { encoders.signal() }
  for hardware in [true, false] {
    let child = Process()
    let pipe = Pipe()
    let input = pipe.fileHandleForReading
    child.executableURL = resources.appendingPathComponent("Runtime/ffmpeg")
    child.standardInput = FileHandle.nullDevice
    child.standardOutput = pipe
    child.standardError = FileHandle.nullDevice
    let codec =
      hardware
      ? ["-c:v", "h264_videotoolbox", "-allow_sw", "0", "-b:v", "5M"]
      : ["-c:v", "libx264", "-preset", "veryfast", "-threads", "4", "-crf", "22"]
    child.arguments =
      [
        "-nostdin", "-v", "error", "-protocol_whitelist", "file", "-format_whitelist",
        "avi,matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,mpeg,mpegts", "-i", path, "-map", "0:v:0",
        "-map", "0:a:0?", "-vf",
        "scale=w='min(1920,iw)':h='min(1080,ih)':force_original_aspect_ratio=decrease:force_divisible_by=2",
        "-pix_fmt", "yuv420p",
      ] + codec + ["-g", "48", "-c:a", "aac", "-ac", "2", "-b:a", "160k", "-f", "mpegts", "pipe:1"]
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
    var probe = pollfd(fd: input.fileDescriptor, events: Int16(POLLIN), revents: 0)
    guard poll(&probe, 1, 15000) > 0, let first = try? input.read(upToCount: 188),
      first.first == 0x47
    else { continue }
    guard sendAll(fd, Data(liveHeader.utf8)), sendAll(fd, first) else { return }
    activity("start", nil)
    defer { activity("end", nil) }
    Stream().run(fd, input, Int64.max, cancel: stop) { activity("buffer", String($0)) }
    return
  }
  respondError("422 Unprocessable Content")
}
