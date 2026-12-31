import SwiftUI
import UniformTypeIdentifiers

func configureEngine(_ p: Process, _ arguments:[String] = []) {
    let binary = assets.appendingPathComponent("Runtime/NautilusEngine/NautilusEngine")
    if FileManager.default.isExecutableFile(atPath:binary.path) {
        p.executableURL = binary
        p.arguments = arguments
    } else {
        p.executableURL = URL(fileURLWithPath:"/usr/bin/env")
        p.arguments = ["python3","-I",assets.appendingPathComponent("server.py").path]+arguments
    }
}

struct BufferGauge: View {
    @ObservedObject var library: Library
    var body: some View {
        let active = library.devices.values.filter { $0.transfers > 0 }
        let level = active.map(\.buffer).min() ?? 0
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Image(systemName:"waveform.path.ecg")
                Text("Búfer").bold()
                Spacer()
                Text(active.isEmpty ? "—" : "\(level)%").monospacedDigit()
            }.font(.caption)
            GeometryReader { geo in
                let bar = LinearGradient(colors:[.red,.yellow,.green],startPoint:.leading,endPoint:.trailing)
                ZStack(alignment:.leading) {
                    Capsule().fill(bar).opacity(0.25)
                    Capsule().fill(bar).mask(alignment:.leading) {
                        Rectangle().frame(width:geo.size.width*CGFloat(level)/100)
                    }
                    if !active.isEmpty {
                        Circle().fill(.white).shadow(radius:2).frame(width:9,height:9)
                            .offset(x:(geo.size.width-9)*CGFloat(level)/100)
                    }
                }.animation(.easeInOut(duration:0.23),value:level)
            }.frame(height:7)
        }.help("Lectura anticipada en el Mac · 16 MiB por flujo. Se muestra la cola menos llena.")
    }
}

struct PlaybackSettings: View {
    @ObservedObject var library:Library
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Label("Reproducción",systemImage:"play.circle").font(.headline)
            Text("El Mac prepara hasta 16 MiB por transmisión y evita el reposo mientras envía vídeo. La pantalla puede apagarse.").font(.callout).foregroundStyle(.secondary)
            Divider()
            Label("Compatibilidad con AVI y otros formatos",systemImage:"film").font(.headline)
            Text("Crea una copia MP4 con vídeo H.264 y audio AAC junto al original. Espera a que termine antes de abrirla en el televisor.").font(.callout).fixedSize(horizontal:false,vertical:true)
            HStack {
                if library.converter != nil {
                    ProgressView().controlSize(.small)
                    Button("Cancelar") { library.converter?.terminate() }
                } else {
                    Button("Crear copia compatible…") { library.convert() }
                }
            }
            Text(library.conversionStatus).font(.caption).lineLimit(3)
            Spacer()
        }
    }
}

extension Library {
    func convert() {
        let dialog = NSOpenPanel()
        dialog.allowedContentTypes = videoFormats.compactMap { UTType(filenameExtension:$0) }
        dialog.allowsMultipleSelection = false
        guard dialog.runModal() == .OK, let file = dialog.url else { return }
        let dest = file.deletingPathExtension().appendingPathExtension("compatible.mp4")
        let part = file.deletingLastPathComponent().appendingPathComponent(".nautilus-"+UUID().uuidString+".mp4")
        guard !FileManager.default.fileExists(atPath:dest.path) else {
            conversionStatus = "Ya existe "+dest.lastPathComponent
            return
        }
        let p = Process()
        p.executableURL = assets.appendingPathComponent("Runtime/ffmpeg")
        p.arguments = ["-nostdin","-v","error","-n","-protocol_whitelist","file","-i",file.path,"-map","0:v:0","-map","0:a:0?","-vf","scale=trunc(iw/2)*2:trunc(ih/2)*2","-c:v","libx264","-preset","veryfast","-crf","20","-pix_fmt","yuv420p","-c:a","aac","-ac","2","-b:a","192k","-movflags","+faststart",part.path]
        p.terminationHandler = { child in
            DispatchQueue.main.async {
                defer { self.converter = nil }
                do {
                    if child.terminationStatus == 0 {
                        try FileManager.default.moveItem(at:part,to:dest)
                        self.conversionStatus = "Lista · "+dest.lastPathComponent
                        self.scan()
                    } else {
                        self.conversionStatus = "Conversión cancelada o fallida. Comprueba el archivo y el espacio disponible."
                    }
                } catch { self.conversionStatus = error.localizedDescription }
                if FileManager.default.fileExists(atPath:part.path) { try? FileManager.default.removeItem(at:part) }
            }
        }
        do {
            try p.run()
            converter = p
            conversionStatus = "Convirtiendo "+file.lastPathComponent
        } catch { conversionStatus = error.localizedDescription }
    }
}
