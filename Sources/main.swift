import SwiftUI
import ServiceManagement

let assets = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main.resourceURL! : URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
let sections = ["Presentación","Carpetas","Equipos","Opciones","Formatos"]
let icons = ["info.circle","folder","desktopcomputer","gearshape","play.rectangle"]
let videoFormats = ["mp4","mkv","avi","m4v","mov","ts","webm","mpg","mpeg","m2ts"]
let audioFormats = ["mp3","aac","m4a","wav","flac","ogg"]
let categories = ["Películas","Series"]
struct Client {
    var agent: String
    var last = Date()
    var transfers = 0
}
class Library: ObservableObject {
    @Published var roots = UserDefaults.standard.dictionary(forKey:"folders") as? [String:String] ?? [:]
    @Published var files = [String:[String]]()
    @Published var status = "Servidor detenido"
    @Published var process: Process?
    @Published var scanning = false
    @Published var devices = [String:Client]()
    func event(_ line: String) {
        let parts = line.components(separatedBy:"\t")
        guard parts.count == 3 else { status = line; return }
        var device = devices[parts[1]] ?? Client(agent:parts[2])
        device.last = Date()
        device.agent = parts[2]
        if parts[0] == "start" { device.transfers += 1 }
        if parts[0] == "end" { device.transfers = max(0,device.transfers-1) }
        devices[parts[1]] = device
    }
    var revision = 0

    func scan() {
        stop()
        revision += 1
        let version = revision, folders = roots
        UserDefaults.standard.set(folders,forKey:"folders")
        scanning = true
        DispatchQueue.global(qos:.utility).async {
            var result = [String:[String]]()
            for (path,kind) in folders {
                guard let items = FileManager.default.enumerator(at:URL(fileURLWithPath:path),includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) else { continue }
                for case let file as URL in items where (videoFormats + audioFormats).contains(file.pathExtension.lowercased()) {
                    if let info = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]), info.isRegularFile == true, info.isSymbolicLink != true {
                        result[kind,default:[]].append(file.path)
                    }
                }
            }
            let sorted = result.mapValues { Set($0).sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
            DispatchQueue.main.async {
                if self.revision == version { self.files = sorted; self.scanning = false }
            }
        }
    }
    func stop() {
        if let p = process, p.isRunning { p.terminate() }
        devices.removeAll()
        process = nil
        status = "Servidor detenido"
    }
    func start(_ name:String) {
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/env")
        p.arguments = ["python3","-I",assets.appendingPathComponent("server.py").path]
        p.environment = ["PATH":"/Library/Frameworks/Python.framework/Versions/Current/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
        p.standardInput = input
        p.standardOutput = output
        p.terminationHandler = { child in
            DispatchQueue.main.async {
                if self.process === child { self.devices.removeAll(); self.process = nil; self.status = "No se pudo mantener el servidor. Comprueba Python 3 y la red local." }
            }
        }
        do {
            let data = try JSONSerialization.data(withJSONObject:["name":name,"files":files,"roots":roots])
            try p.run()
            process = p
            status = "Iniciando…"
            DispatchQueue.global().async {
                try? input.fileHandleForWriting.write(contentsOf:data)
                try? input.fileHandleForWriting.close()
                var buffer = Data()
                while true {
                    let chunk = output.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while let newline = buffer.firstIndex(of:10) {
                        let line = String(decoding:buffer[..<newline],as:UTF8.self)
                        buffer.removeSubrange(...newline)
                        DispatchQueue.main.async { if self.process === p { self.event(line) } }
                    }
                }
            }
        } catch { status = error.localizedDescription }
    }
}
struct Panel: View {
    @StateObject var library = Library()
    @State var tab = 0
    @AppStorage("serverName") var name = "Nautilus"
    @State var login = SMAppService.mainApp.status == .enabled
    @State var error = ""
    func formatGroup(_ title:String, _ symbol:String, _ formats:[String], _ color:Color) -> some View {
        VStack(alignment:.leading) {
            Label(title,systemImage:symbol).font(.headline)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5)) {
                ForEach(formats,id:\.self) { format in
                    HStack(spacing:5) {
                        Image(systemName:symbol).foregroundStyle(color)
                        Text(format.uppercased()).font(.system(.callout,design:.rounded).bold())
                    }.frame(maxWidth:.infinity,minHeight:42)
                     .background(color.opacity(0.13),in:RoundedRectangle(cornerRadius:9))
                }
            }
        }
    }
    @State private var sidebarVisible = true
    private var sidebar: some View {
        VStack(spacing:2.4) {
            ForEach(sections.indices, id: \.self) { i in
                Button { tab = i } label: {
                    HStack(spacing:8) {
                        Image(systemName:icons[i]).frame(width:16)
                        Text(sections[i]).fontWeight(tab == i ? .semibold : .regular)
                        Spacer()
                    }
                    .font(.system(size:13))
                    .padding(.horizontal,7).frame(height:26)
                    .background(Color.accentColor.opacity(tab == i ? 0.19 : 0),in:RoundedRectangle(cornerRadius:6))
                    .overlay(alignment:.leading) {
                        if tab == i { Capsule().fill(Color.accentColor).frame(width:3,height:18) }
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(tab == i ? .isSelected : [])
            }
            Spacer()
        }.padding(.horizontal,9).padding(.top,60).frame(width:185)
         .background(.ultraThinMaterial)
    }
    var body: some View {
        HStack(spacing:0) {
            if sidebarVisible { sidebar }
            content.padding(.horizontal,24).padding(.top,60).padding(.bottom,24)
        }
        .background(.regularMaterial)
        .overlay(alignment:.topLeading) {
            HStack(spacing:12) {
                Button { sidebarVisible.toggle() } label: {
                    Image(systemName:"sidebar.leading").font(.system(size:16))
                        .frame(width:40,height:36).background(.thinMaterial,in:Capsule())
                }.buttonStyle(.plain).help("Mostrar u ocultar la barra lateral")
                Text("Nautilus").font(.headline).foregroundStyle(.secondary)
            }.padding(.leading,96).padding(.top,8)
        }
        .ignoresSafeArea().frame(width:680,height:472 - 32) // macOS adds a 32-point title bar
        .onAppear { library.scan() }
        .onDisappear { library.stop() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in library.stop() }
    }
    private var content: some View {
            Group {
                switch tab {
                case 0:
                    Introduction(library:library, name:name)
                case 1:
                    VStack {
                        List(library.roots.keys.sorted(),id:\.self) { path in
                            HStack {
                                VStack(alignment:.leading) {
                                    Text(library.roots[path] ?? "").bold()
                                    Text(path).font(.caption).lineLimit(1).truncationMode(.middle).help(path)
                                    if !FileManager.default.fileExists(atPath:path) { Text("Disco no disponible").foregroundColor(.orange) }
                                }
                                Spacer()
                                Button("Quitar") { library.roots[path] = nil; library.scan() }
                            }
                        }
                        HStack {
                            ForEach(0...1,id:\.self) { i in
                                Button("+ " + categories[i]) {
                                    let panel = NSOpenPanel()
                                    panel.canChooseDirectories = true
                                    panel.canChooseFiles = false
                                    if panel.runModal() == .OK, let url = panel.url { library.roots[url.path] = categories[i]; library.scan() }
                                }
                            }
                            Spacer()
                            Button("Actualizar") { library.scan() }
                        }
                        Text("Actualizar o cambiar las carpetas detiene el servidor. Quitar conserva los archivos.").font(.caption)
                    }
                case 2:
                    VStack(alignment:.leading,spacing:12) {
                        Text("Equipos conectados").font(.title2.bold())
                        Text("Actividad desde el inicio del servidor").foregroundStyle(.secondary)
                        List(library.devices.keys.sorted(),id:\.self) { ip in
                            if let client = library.devices[ip] {
                                HStack {
                                    Image(systemName: "network").foregroundStyle(.teal)
                                    VStack(alignment:.leading) {
                                        Text(ip).bold()
                                        Text(client.agent).font(.caption).lineLimit(1)
                                    }
                                    Spacer()
                                    if client.transfers > 0 { Text("Enviando datos").foregroundColor(.green) }
                                    else { Text(client.last,style:.relative).foregroundStyle(.secondary) }
                                }
                            }
                        }.overlay {
                            if library.devices.isEmpty { Text("Ningún equipo ha accedido todavía.").foregroundStyle(.secondary) }
                        }
                        Text("La hora indica el último acceso. El equipo puede haberse desconectado.").font(.caption)
                    }
                case 4:
                    VStack(alignment:.leading,spacing:14) {
                        formatGroup("Vídeo", "film", videoFormats, .blue)
                        formatGroup("Audio", "waveform", audioFormats, .teal)
                        Text("Reproducción directa. El televisor o el móvil debe admitir el formato y los códecs del archivo.").font(.callout).foregroundStyle(.secondary)
                    }
                default:
                    Form {
                        TextField("Nombre del servidor",text:$name).disabled(library.process != nil)
                        Toggle("Abrir Nautilus al iniciar sesión",isOn:$login).onChange(of:login) { value in
                            do {
                                if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                error = SMAppService.mainApp.status == .requiresApproval ? "Autoriza Nautilus en Ajustes del Sistema." : ""
                            } catch { self.error = error.localizedDescription }
                        }
                        Text(error).font(.caption)
                        Text("Nautilus 0.1 · Reproducción directa por DLNA").foregroundStyle(.secondary)
                    }.padding()
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
struct NautilusApp: App {
    var body: some Scene {
        Window("Nautilus",id:"main") { Panel() }.windowStyle(.hiddenTitleBar).windowResizability(.contentSize)
    }
}
NautilusApp.main()
