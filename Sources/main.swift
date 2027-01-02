import History
import Sparkle
import SwiftUI
import ServiceManagement

let usesService = FileManager.default.fileExists(atPath:"/Library/LaunchDaemons/com.kaoskinkae.Nautilus.\(getuid()).plist")
let assets = Bundle.main.bundleURL.pathExtension == "app" ? Bundle.main.resourceURL! : URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
let sections = ["Presentación","Carpetas","Equipos","Opciones","Formatos"]
let icons = ["info.circle","folder","desktopcomputer","gearshape","play.rectangle"]
let videoFormats = ["mp4","mkv","avi","m4v","mov","ts","webm","mpg","mpeg","m2ts"]
let audioFormats = ["mp3","aac","m4a","wav","flac","ogg"]
let categories = ["Películas"]
struct Client {
    var agent: String
    var last = Date()
    var buffer = 0
    var route = "", metric = "", interruption = ""
    var requests = 0
    var transfers = 0
}
class Library: ObservableObject {
    @Published var roots = (UserDefaults.standard.dictionary(forKey:"folders") as? [String:String] ?? [:]).mapValues { _ in "Películas" }
    @Published var files = [String:[String]]()
    @Published var status = "Servidor detenido"
    @Published var process: Process?
    @Published var converter: Process?
    @Published var conversionStatus = ""
    @Published var diagnostic = ""
    @Published var profiles = UserDefaults.standard.dictionary(forKey:"devicePlayback") as? [String:String] ?? [:]
    func setProfile(_ value:String,for ip:String) {
        profiles[ip] = value == "auto" ? nil : value
        UserDefaults.standard.set(profiles,forKey:"devicePlayback")
        refreshCatalog()
    }
    @Published var movieCount = 0
    @Published var hiddenVideos = Set(UserDefaults.standard.stringArray(forKey:"hiddenVideos") ?? [])
    @Published var checks = (try? JSONDecoder().decode([String:VideoCheck].self,from:UserDefaults.standard.data(forKey:"videoChecks") ?? Data())) ?? [:]
    @Published var checking = false
    var reviewAgain = false
    var durations:[String:String] {
        checks.compactMapValues { check in
            guard let duration = check.duration, !duration.isEmpty else {return nil}
            return duration
        }
    }
    private var catalogLanguage: String {
        UserDefaults.standard.string(forKey:"introLanguage") ?? String((Locale.preferredLanguages.first ?? "es").prefix(2))
    }
    func refreshCatalog() {
        movieCount = videos.filter{!hiddenVideos.contains($0)}.count
        if let handle = channel,let data = try? JSONSerialization.data(withJSONObject:["hidden":Array(self.hiddenVideos),"minutes":self.minutes,"durations":self.durations,"profiles":self.profiles,"online":UserDefaults.standard.bool(forKey:"onlinePosters"),"playback":playbackMode,"files":visibleFiles,"roots":roots,"language":self.catalogLanguage]) {send(data,to:handle)}
    }

    private var awake: NSObjectProtocol?
    private var releaseSleep: DispatchWorkItem?
    private func sleepPolicy() {
        releaseSleep?.cancel()
        if devices.values.contains(where:{ $0.transfers > 0 }) {
            if awake == nil {
                awake = ProcessInfo.processInfo.beginActivity(options:[.idleSystemSleepDisabled,.background],reason:"Nautilus · reproducción DLNA")
            }
        } else {
            let item = DispatchWorkItem { [weak self] in self?.allowSleep() }
            releaseSleep = item
            DispatchQueue.main.asyncAfter(deadline:.now()+20,execute:item)
        }
    }
    private func allowSleep() {
        if let token = awake { ProcessInfo.processInfo.endActivity(token); awake = nil }
    }
    func diagnose() {
        guard let channel else { diagnostic = "Inicia el servidor para comprobar la red."; return }
        diagnostic = "Comprobando SSDP, HTTP y catálogo…"
        send(Data(#"{"diagnose":true}"#.utf8),to:channel)
    }
    @Published var scanning = false
    let meters = LiveMeters()
    @Published var devices = [String:Client]()
    func event(_ line: String) {
        let parts = line.components(separatedBy:"\t")
        guard parts.count == 3 else { status = line; failures = 0; return }
        if parts[0] == "meter" {
            if let sample = try? JSONDecoder().decode(LiveSample.self,from:Data(parts[2].utf8)) {
                meters.record(sample)
            }
            return
        }
        if parts[0] == "meterEnd" { meters.streams.removeValue(forKey:parts[2]); return }
        if parts[0] == "diagnostic" { diagnostic = parts[2]; return }
        if parts[0] == "metric" || parts[0] == "route" {
            guard var device = devices[parts[1]],device.transfers > 0 else {return}
            if parts[0] == "route" {device.route = parts[2];device.metric = ""}
            else {device.metric = parts[2]
                if parts[2].contains("Esperando") {device.interruption = Date().formatted(date:.omitted,time:.standard)+" · "+parts[2]}
            }
            devices[parts[1]] = device
            return
        }
        if parts[0] == "buffer" { devices[parts[1]]?.buffer = Int(parts[2]) ?? 0; return }
        var device = devices[parts[1]] ?? Client(agent:parts[2])
        if parts[0] != "end" { device.requests += 1 }
        device.last = Date()
        device.agent = parts[2]
        if parts[0] == "start" { device.transfers += 1 }
        if parts[0] == "end" { device.transfers = max(0,device.transfers-1) }
        if device.transfers == 0 { device.buffer = 0 }
        devices[parts[1]] = device
        if parts[0] == "start" || parts[0] == "end" { sleepPolicy() }
    }
    private var timer: Timer?
    private var channel: FileHandle?
    private let writer = DispatchQueue(label:"Nautilus.catalog")
    @Published var lastScan: Date?
    @Published var additions = [0]
    @Published var nextScan: Date?
    @Published var minutes = UserDefaults.standard.object(forKey:"minutes") as? Int ?? 5 {
        didSet {
            minutes = min(525600,max(1,minutes))
            UserDefaults.standard.set(minutes,forKey:"minutes")
            schedule()
        }
    }
    private func schedule() {
        timer?.invalidate()
        nextScan = nil
        guard !roots.isEmpty, !scanning else { return }
        let date = Date().addingTimeInterval(Double(min(525600,max(1,minutes)))*60)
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
                    self.retryAfterFailure()
                }
            }
        }
    }
    var startAfterScan = false
    var revision = 0

    private let folderWatch = FolderWatch()
    private var scanAgain = false

    func scan() {
        scanAgain = false
        folderWatch.observe(Set(roots.keys), queue: .main) { [weak self] in
            guard let self else { return }
            if self.scanning { self.scanAgain = true } else { self.scan() }
        }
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
                self.additions = categories.map { category in
                    Set(sorted[category] ?? []).subtracting(self.files[category] ?? []).filter {
                        videoFormats.contains(URL(fileURLWithPath:$0).pathExtension.lowercased())
                    }.count
                }
                self.lastScan = folders.isEmpty ? nil : Date()

                self.files = sorted
                self.refreshCatalog()
                self.review()
                self.scanning = false
                if self.scanAgain { self.scan(); return }
                self.schedule()
                if self.startAfterScan {
                    self.startAfterScan = false
                    self.start(UserDefaults.standard.string(forKey:"serverName") ?? "Nautilus")
                    return
                }

            }
        }
    }
    @Published private var retry: DispatchWorkItem?
    var runningOrRetrying: Bool { process != nil || retry != nil }
    private var failures = 0
    private func retryAfterFailure() {
        stop()
        failures += 1
        let delay = min(60, failures*5)
        status = "Sin conexión · reintento en "+String(delay)+" s"
        let task = DispatchWorkItem { [weak self] in
            self?.start(UserDefaults.standard.string(forKey:"serverName") ?? "Nautilus")
        }
        retry = task
        DispatchQueue.main.asyncAfter(deadline:.now()+Double(delay),execute:task)
    }
    func stop(_ pause:Bool=false) {
        startAfterScan = false
        retry?.cancel()
        retry = nil
        if pause && usesService,let channel {
            writer.sync {try? channel.write(contentsOf:Data("{\"pause\":true}\n".utf8));try? channel.close()}
        } else if let p = process, p.isRunning { p.terminate() }
        allowSleep()
        diagnostic = ""
        channel = nil
        meters.streams.removeAll()
        devices.removeAll()
        process = nil
        status = "Servidor detenido"
    }
    func start(_ name:String) {
        guard process == nil else { return }
        retry?.cancel()
        retry = nil
        let p = Process(), input = Pipe(), output = Pipe()
        configureEngine(p,usesService ? ["--bridge"]:[])
        p.standardInput = input
        p.standardOutput = output
        p.terminationHandler = { child in
            DispatchQueue.main.async {
                if self.process === child { self.retryAfterFailure() }
            }
        }
        do {
            let data = try JSONSerialization.data(withJSONObject:["name":name,"hidden":Array(self.hiddenVideos),"minutes":self.minutes,"durations":self.durations,"profiles":self.profiles,"online":UserDefaults.standard.bool(forKey:"onlinePosters"),"playback":self.playbackMode,"files":visibleFiles,"roots":roots,"language":self.catalogLanguage])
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
    @AppStorage("onlinePosters") var onlinePosters = false
    @AppStorage("serverName") var name = "Nautilus"
    @AppStorage("autoServer") var autoServer = true
    @State var login = SMAppService.mainApp.status == .enabled
    @State var error = ""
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
            BufferGauge(library:library).padding(10).padding(.bottom,12)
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
        .frame(width:740,height:472).ignoresSafeArea()
        .tint(AppearanceSettings.colors[accent])
        .onChange(of:language) { _ in library.refreshCatalog() }
        .onChange(of:mode) { _ in applyAppearance() }
    }
    private var content: some View {
            Group {
                switch tab {
                case 0:
                    Introduction(library:library)
                case 1:
                    Folders(library:library)
                case 2:
                    Devices(library:library)
                case 4:
                    Formats()
                default:
                    let labels = AppearanceSettings.labels(language)
                    VStack(spacing:20) {
                        Picker("",selection:$optionsTab) {
                            Text(labels[0]).tag(0)
                            Text(labels[1]).tag(1)
                            Text("Reproducción").tag(2)
                        }.labelsHidden().pickerStyle(.segmented).frame(width:410)
                        if optionsTab == 0 {
                            AppearanceSettings()
                        } else {
                            if optionsTab == 1 { serverControls } else { PlaybackSettings(library:library) }
                        }
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var serverControls: some View {
                    VStack(alignment:.leading,spacing:9) {
                        HStack {
                            Circle().fill(library.process == nil ? Color.secondary : Color.green).frame(width:8,height:8)
                            Text(library.scanning ? "Buscando archivos…" : library.status)
                            Spacer()
                            Button(library.runningOrRetrying ? "Detener servidor" : "Iniciar servidor") {
                                if library.runningOrRetrying { library.stop(true) } else { library.start(name) }
                            }.disabled(library.process == nil && (library.scanning || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
                        }
                        Text("DLNA · Acceso sin contraseña en tu red local.").font(.caption).foregroundStyle(.secondary)
                        Divider()
                        TextField("Nombre del servidor",text:$name).disabled(library.process != nil)
                        Toggle("Carátulas de películas y series en Internet",isOn:$onlinePosters).onChange(of:onlinePosters){ _ in library.refreshCatalog() }.help("Envía títulos a Cinemeta y descarga portadas de MetaHub. Las imágenes locales tienen prioridad.")
                        Toggle("Abrir Nautilus al iniciar sesión",isOn:$login).onChange(of:login) { value in
                            do {
                                if value { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                                error = SMAppService.mainApp.status == .requiresApproval ? "Autoriza Nautilus en Ajustes del Sistema." : ""
                            } catch { self.error = error.localizedDescription }
                        }
                        if usesService {Label("Servidor activo antes de iniciar sesión",systemImage:"power").font(.caption)} else {Toggle("Iniciar el servidor DLNA al abrir Nautilus",isOn:$autoServer)}
                        if !error.isEmpty { Text(error).font(.caption) }
                        HStack {
                            Toggle("Actualización automática",isOn:Binding(get:{ Updates.shared.updater.automaticallyChecksForUpdates && Updates.shared.updater.automaticallyDownloadsUpdates },set:{ enabled in
                                let updater = Updates.shared.updater
                                updater.automaticallyChecksForUpdates = enabled
                                updater.automaticallyDownloadsUpdates = enabled
                            })).help("Busca, descarga e instala actualizaciones firmadas cuando Nautilus está abierto.")
                            Button("Diagnóstico DLNA") { library.diagnose() }
                            Text(library.diagnostic).font(.caption).lineLimit(2)
                        }
                        Spacer()
                        Divider()
                        Text(usesService ? "Salir cierra la ventana de control. Detener servidor pausa DLNA hasta que lo inicies o reinicies el Mac." : "Cerrar la ventana mantiene el servidor activo. Para volver, abre Nautilus desde Finder.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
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
        let panel = NSWindow(contentRect:NSRect(x:0,y:0,width:740,height:472),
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
        panel.setContentSize(NSSize(width:740,height:472))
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
        Updates.shared.start(library)
        if usesService || (UserDefaults.standard.object(forKey:"autoServer") as? Bool ?? true) {
            library.startAfterScan = true
        }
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

    func applicationWillTerminate(_ notification:Notification) { library.converter?.terminate(); library.stop() }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = NautilusDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
