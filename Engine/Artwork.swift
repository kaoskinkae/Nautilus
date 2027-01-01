import Foundation

private let covers: NSCache<NSString, NSData> = {
  let cache = NSCache<NSString, NSData>()
  cache.totalCostLimit = 24 * 1024 * 1024
  cache.countLimit = 300
  return cache
}()
private let artists = DispatchSemaphore(value: 2)

func localPoster(_ file: String) -> String? {
  guard safe(file), mime[(file as NSString).pathExtension.lowercased()]?.hasPrefix("video/") == true
  else { return nil }
  let stem = (file as NSString).deletingPathExtension
  let dir = (file as NSString).deletingLastPathComponent
  let candidates = [stem, stem + "-poster", dir + "/poster", dir + "/folder", dir + "/cover"]
    .flatMap { base in ["jpg", "jpeg", "png"].map { base + "." + $0 } }
  return candidates.first(where: safe)
}
func artwork(_ file: String, online: Bool) -> Data? {
  guard safe(file), mime[(file as NSString).pathExtension.lowercased()]?.hasPrefix("video/") == true
  else { return nil }
  let poster = localPoster(file)
  if online, poster == nil, let q = PosterQuery(file), safe(q.url.path),
    let jpeg = try? Data(contentsOf: q.url), jpeg.starts(with: [255, 216])
  {
    return jpeg
  }
  let source = poster ?? file
  guard let attrs = try? FileManager.default.attributesOfItem(atPath: source) else { return nil }
  let key =
    "\(source)|\(String(describing:attrs[.size]))|\(String(describing:attrs[.modificationDate]))"
    as NSString
  if let data = covers.object(forKey: key) { return data as Data }
  guard artists.wait(timeout: .now() + 4) == .success else { return nil }
  defer { artists.signal() }
  if let data = covers.object(forKey: key) { return data as Data }
  for seek in (poster == nil ? ["30", "0"] : ["0"]) {
    let child = Process()
    let pipe = Pipe()
    child.executableURL = resources.appendingPathComponent("Runtime/ffmpeg")
    child.standardInput = FileHandle.nullDevice
    child.standardOutput = pipe
    child.standardError = FileHandle.nullDevice
    child.qualityOfService = .utility
    let formats =
      poster == nil ? "avi,matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,mpeg,mpegts" : "jpeg_pipe,png_pipe"
    child.arguments =
      [
        "-nostdin", "-loglevel", "error", "-threads", "1", "-protocol_whitelist", "file",
        "-format_whitelist", formats,
      ] + (seek == "0" ? [] : ["-ss", seek]) + [
        "-i", source, "-map", "0:v:0", "-frames:v", "1", "-vf",
        "scale=480:480:force_original_aspect_ratio=decrease", "-threads", "1", "-c:v", "mjpeg",
        "-q:v", "3", "-f", "image2pipe", "pipe:1",
      ]
    do { try child.run() } catch { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
      if child.isRunning { kill(child.processIdentifier, SIGKILL) }
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    child.waitUntilExit()
    if child.terminationStatus == 0, data.starts(with: [0xff, 0xd8]) {
      covers.setObject(data as NSData, forKey: key, cost: data.count)
      return data
    }
  }
  return nil
}
