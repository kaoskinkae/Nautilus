import SwiftUI

struct VideoCheck: Codable {
  let modified: Date
  let size: Int64
  var duration: String? = nil
  var analysisVersion: Int? = nil
  let result: String
  let details: String
  var warning: Bool { result != "Sin errores de lectura" }
  static func inspect(_ path: String, previous: VideoCheck?, full: Bool) -> VideoCheck? {
    let url = URL(fileURLWithPath: path)
    guard
      let info = try? url.resourceValues(forKeys: [
        .contentModificationDateKey, .fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey,
      ]), info.isRegularFile == true, info.isSymbolicLink == false,
      let date = info.contentModificationDate, let size = info.fileSize
    else { return nil }
    if !full, let previous, previous.analysisVersion == 2, previous.duration != nil, previous.modified == date,
      previous.size == size
    {
      return previous
    }
    let task = Process()
    let log = Pipe()
    task.executableURL = assets.appendingPathComponent("Runtime/ffmpeg")
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = FileHandle.nullDevice
    task.standardError = log
    task.qualityOfService = .background
    task.arguments = [
      "-nostdin", "-hide_banner", "-nostats", "-v", "info", "-protocol_whitelist", "file",
      "-format_whitelist", "avi,matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,mpeg,mpegts", "-i", path,
      "-map", "0:v:0", "-map", "0:a:0?", "-c", "copy", "-f", "null", "-",
    ]
    do { try task.run() } catch { return nil }
    DispatchQueue.global().asyncAfter(deadline: .now() + 600) {
      if task.isRunning { task.terminate() }
    }
    var duration = ""

    var pending = ""
    var video: String?
    var audio: String?
    var errors = false
    while true {
      let data = log.fileHandleForReading.availableData
      if data.isEmpty { break }
      let text = pending + String(decoding: data, as: UTF8.self)
      var lines = text.components(separatedBy: "\n")
      pending = String((lines.popLast() ?? "").suffix(1024))
      for line in lines {
        if let marker = line.range(of: "Duration: ") {
          let value = String(line[marker.upperBound...].prefix { $0 != "," })
          if value.range(of: #"^\d+:\d\d:\d\d[.]\d+$"#, options: .regularExpression) != nil {
            duration = value
          }
        }
        if line.contains("Stream #0:") {
          for kind in ["Video: ", "Audio: "] {
            guard let start = line.range(of:kind) else { continue }
            let codec = String(line[start.upperBound...].prefix { $0 != " " && $0 != "," })
            if kind == "Video: " && video == nil { video = codec }
            if kind == "Audio: " && audio == nil { audio = codec }
          }
        }
        if line.hasPrefix("[")
          && ["invalid", "corrupt", "error", "truncat", "premature", "failed"].contains(
            where: line.lowercased().contains)
        {
          errors = true
        }

      }
    }
    task.waitUntilExit()
    let ext = url.pathExtension.lowercased()
    let label: String
    if task.terminationReason == .uncaughtSignal { return nil }
    if task.terminationStatus != 0 || video == nil {
      label = "No se pudo leer el vídeo"
    } else if errors {
      label = "Errores de lectura · posibles cortes"
    } else if ["avi", "webm"].contains(ext)
      || !["h264", "hevc", "mpeg2video"].contains(video ?? "")
    {
      label = "LG · Revisar contenedor o convertir vídeo"
    } else if let audio, !["aac","ac3","mp3"].contains(audio) {
      label = "LG · Comprobar audio o convertir a AAC"
    } else {
      label = "Sin errores de lectura"
    }
    return VideoCheck(
      modified: date, size: Int64(size), duration: duration, analysisVersion: 2, result: label,
      details: [ext.uppercased(),video,audio].compactMap { $0 }.joined(separator: " · "))
  }
}

extension Library {
  var visibleFiles: [String: [String]] {
    files.mapValues { $0.filter { !hiddenVideos.contains($0) } }
  }
  var videos: [String] {
    files.values.flatMap { $0 }.filter {
      videoFormats.contains(($0 as NSString).pathExtension.lowercased())
    }.sorted()
  }
  func review(_ force: Bool = false) {
    let list = videos
    guard !checking else {
      reviewAgain = true
      return
    }
    checking = true
    let previous = checks
    checks = checks.filter { list.contains($0.key) }
    DispatchQueue.global(qos: .background).async {
      for path in list {
        let result = VideoCheck.inspect(path, previous: previous[path], full: force)
        DispatchQueue.main.async {
          if self.files.values.contains(where: { $0.contains(path) }) { self.checks[path] = result }
        }
      }
      DispatchQueue.main.async {
        self.checking = false
        self.refreshCatalog()
        if let data = try? JSONEncoder().encode(self.checks) {
          UserDefaults.standard.set(data, forKey: "videoChecks")
        }
        if self.reviewAgain {
          self.reviewAgain = false
          self.review()
        }
      }
    }
  }
  func toggleVideo(_ path: String) {
    if hiddenVideos.contains(path) { hiddenVideos.remove(path) } else { hiddenVideos.insert(path) }
    UserDefaults.standard.set(Array(hiddenVideos), forKey: "hiddenVideos")
    refreshCatalog()
  }
}
struct ReviewSheet: View {
  @ObservedObject var library: Library
  @Environment(\.dismiss) var dismiss
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Revisión de vídeos").font(.headline)
        Spacer()
        if library.checking { ProgressView().controlSize(.small) }
        Button("Analizar de nuevo") { library.review(true) }.disabled(library.checking)
      }
      Text(
        "Se revisan el contenedor y las pistas. La compatibilidad depende del televisor. Ocultar quita el vídeo de DLNA sin borrar el archivo."
      ).font(.callout).foregroundStyle(.secondary)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 8) {
          ForEach(library.videos, id: \.self) { path in
            let hidden = library.hiddenVideos.contains(path)
            let check = library.checks[path]
            HStack {
              Image(
                systemName: hidden
                  ? "eye.slash"
                  : check == nil
                    ? "clock"
                    : check!.warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
              )
              .foregroundStyle(
                hidden || check == nil
                  ? Color.secondary : check!.result.contains("lectura ·") || check!.result.hasPrefix("No se") ? Color.red : check!.warning ? Color.orange : Color.green)
              VStack(alignment: .leading) {
                Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
                  .help(path)
                Text(
                  check?.result
                    ?? (library.checking ? "Pendiente de análisis" : "No se pudo comprobar")
                ).font(.caption)
                Text(check?.details ?? "").font(.caption2).foregroundStyle(.secondary)
              }
              Spacer()
              Button(hidden ? "Restaurar" : "Ocultar") { library.toggleVideo(path) }.controlSize(
                .small)
            }
            Divider()
          }
        }
      }
      HStack {
        Text("\(library.movieCount) visibles · \(library.videos.count-library.movieCount) ocultos")
          .font(.caption)
        Spacer()
        Button("Cerrar") { dismiss() }.keyboardShortcut(.defaultAction)
      }
    }.padding(18).frame(width: 576, height: 368)
  }
}
