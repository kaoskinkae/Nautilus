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
    private var timer: Timer?
    private var channel: FileHandle?
    private let writer = DispatchQueue(label:"Nautilus.catalog")
    @Published var nextScan: Date?
    @Published var minutes = UserDefaults.standard.object(forKey:"minutes") as? Int ?? 5 {
        didSet {
            UserDefaults.standard.set(minutes,forKey:"minutes")
            schedule()
        }
    }
    private func schedule() {
        timer?.invalidate()
        nextScan = nil
        guard !roots.isEmpty, !scanning else { return }
        let date = Date().addingTimeInterval(Double(minutes)*60)
        nextScan = date
        let task = Timer(fire:date,interval:0,repeats:false) { [weak self] _ in self?.scan() }
        timer = task
        RunLoop.main.add(task,forMode:.common)
    }
    private func send(_ data:Data, to handle:FileHandle) {
        writer.async {
            do { try handle.write(contentsOf:data + Data([10])) }
            catch {
                DispatchQueue.main.async {
                    guard self.channel === handle else { return }
                    self.stop()
                    self.status = "No se pudo actualizar la biblioteca."
                }
            }
        }
    }
    var revision = 0

    func scan() {
        timer?.invalidate()
        nextScan = nil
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
                guard self.revision == version else { return }
                self.files = sorted
                self.scanning = false
                self.schedule()
                if let handle = self.channel,
                   let data = try? JSONSerialization.data(withJSONObject:["files":sorted,"roots":folders]) {
                    self.send(data,to:handle)
                }
            }
        }
    }
    func stop() {
        if let p = process, p.isRunning { p.terminate() }
        channel = nil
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
                if self.process === child { self.channel = nil; self.devices.removeAll(); self.process = nil; self.status = "No se pudo mantener el servidor. Comprueba Python 3 y la red local." }
            }
        }
        do {
            let data = try JSONSerialization.data(withJSONObject:["name":name,"files":files,"roots":roots])
            try p.run()
            process = p
            status = "Iniciando…"
            channel = input.fileHandleForWriting
            send(data,to:input.fileHandleForWriting)
            DispatchQueue.global().async {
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
    @ObservedObject var library: Library
    @State var tab = 0
    @State private var optionsTab = 0
    @AppStorage("appearance") var mode = 0
    @AppStorage("glassTransparency") var transparency = 0.65
    @AppStorage("accent") var accent = 0
    @Environment(\.accessibilityReduceTransparency) var reduced
    @AppStorage("introLanguage") var language = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "es"
    private func applyAppearance() {
        (NSApp.delegate as? NautilusDelegate)?.applyAppearance(mode)
    }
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
                    .background(AppearanceSettings.colors[accent].opacity(tab == i ? 0.19 : 0),in:RoundedRectangle(cornerRadius:6))
                    .overlay(alignment:.leading) {
                        if tab == i { Capsule().fill(AppearanceSettings.colors[accent]).frame(width:3,height:18) }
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
         .background {
            if mode == 3 && !reduced {
                GlassBackground()
                Color(nsColor:.windowBackgroundColor).opacity(1 - transparency * 0.94)
                LinearGradient(colors:[AppearanceSettings.colors[accent].opacity(0.15),.clear,.indigo.opacity(0.09)],startPoint:.topLeading,endPoint:.bottomTrailing)
            } else {
                Color(nsColor:.windowBackgroundColor)
            }
        }
        .overlay(alignment:.topLeading) {
            HStack(spacing:12) {
                Button { sidebarVisible.toggle() } label: {
                    Image(systemName:"sidebar.leading").font(.system(size:16))
                        .frame(width:40,height:36).background(.thinMaterial,in:Capsule())
                }.buttonStyle(.plain).help("Mostrar u ocultar la barra lateral")
                Text("Nautilus").font(.headline).foregroundStyle(.secondary)
            }.padding(.leading,96).padding(.top,8)
        }
        .frame(width:680,height:472).ignoresSafeArea()
        .tint(AppearanceSettings.colors[accent])
        .onChange(of:mode) { _ in applyAppearance() }
    }
    private var content: some View {
            Group {
                switch tab {
                case 0:
                    Introduction()
                case 1:
                    Folders(library:library)
                case 2:
                    Devices(library:library)
                case 4:
                    VStack(alignment:.leading,spacing:14) {
                        formatGroup("Vídeo", "film", videoFormats, .blue)
                        formatGroup("Audio", "waveform", audioFormats, .teal)
                        Text("Reproducción directa. El televisor o el móvil debe admitir el formato y los códecs del archivo.").font(.callout).foregroundStyle(.secondary)
                    }
                default:
                    let labels = AppearanceSettings.labels(language)
                    VStack(spacing:20) {
                        Picker("",selection:$optionsTab) {
                            Text(labels[0]).tag(0)
                            Text(labels[1]).tag(1)
                        }.labelsHidden().pickerStyle(.segmented).frame(width:264)
                        if optionsTab == 0 {
                            AppearanceSettings()
                        } else {
                            serverControls
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var serverControls: some View {
                    VStack(alignment:.leading,spacing:14) {
                        HStack {
                            Circle().fill(library.process == nil ? Color.secondary : Color.green).frame(width:8,height:8)
                            Text(library.scanning ? "Buscando archivos…" : library.status)
                            Spacer()
                            Button(library.process == nil ? "Iniciar servidor" : "Detener servidor") {
                                if library.process == nil { library.start(name) } else { library.stop() }
                            }.disabled(library.scanning || name.isEmpty || library.files.isEmpty)
                        }
                        Text(library.files.isEmpty ? "Añade una carpeta con archivos para empezar." : "Acceso sin contraseña en tu red local.").font(.caption).foregroundStyle(.secondary)
                        Divider()
                        TextField("Nombre del servidor",text:$name).disabled(library.process != nil)
                        Toggle("Abrir Nautilus al iniciar sesión",isOn:$login).onChange(of:login) { value in
                            do {
                                if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                error = SMAppService.mainApp.status == .requiresApproval ? "Autoriza Nautilus en Ajustes del Sistema." : ""
                            } catch { self.error = error.localizedDescription }
                        }
                        Text(error).font(.caption)
                        Spacer()
                        Divider()
                        Text("Cerrar la ventana mantiene el servidor activo. Para volver, abre Nautilus desde Finder.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        HStack {
                            Button("Ocultar ventana") { NSApp.keyWindow?.performClose(nil) }
                            Spacer()
                            Button("Salir de Nautilus",role:.destructive) { NSApp.terminate(nil) }
                        }
                    }
    }
}
final class NautilusDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let library = Library()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:680,height:472),
                             styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],
                             backing:.buffered,defer:false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.title = "Nautilus"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let host = NSHostingView(rootView:Panel(library:library))
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(NSSize(width:680,height:472))
        panel.center()
        window = panel
        applyAppearance(UserDefaults.standard.integer(forKey:"appearance"))
        let menu = NSMenu()
        let appMenu = NSMenu()
        menu.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = appMenu
        appMenu.addItem(withTitle:"Cerrar ventana",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        appMenu.addItem(withTitle:"Salir de Nautilus",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let edit = NSMenu(title:"Editar")
        menu.addItem(withTitle:"",action:nil,keyEquivalent:"").submenu = edit
        for (title,action,key) in [("Cortar","cut:","x"),("Copiar","copy:","c"),("Pegar","paste:","v"),("Seleccionar todo","selectAll:","a")] {
            edit.addItem(withTitle:title,action:Selector(action),keyEquivalent:key)
        }
        NSApp.mainMenu = menu
        library.scan()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let loginLaunch = event?.paramDescriptor(forKeyword:keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if !loginLaunch { show() }
    }

    func applyAppearance(_ mode:Int) {
        window?.appearance = mode == 1 ? NSAppearance(named:.aqua) : mode == 2 ? NSAppearance(named:.darkAqua) : nil
    }
    private func show() {
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender:NSWindow) -> Bool {
        sender.orderOut(nil)
        NSApp.hide(nil)
        return false
    }

    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        show()
        return false
    }

    func applicationWillTerminate(_ notification:Notification) { library.stop() }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = NautilusDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
