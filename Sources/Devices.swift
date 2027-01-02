import SwiftUI

struct MediaDevice: Decodable {
    let player: Bool
    var identifier: String? = nil
    let friendlyName, manufacturer, modelName, modelDescription, server: String?
    func identity(_ agent: String, _ t: [String]) -> (String,String) {
        let info = [manufacturer,modelName,modelDescription,friendlyName,server,agent].compactMap{$0}.joined(separator:" ").lowercased()
        func has(_ tokens:[String]) -> Bool { tokens.contains { info.contains($0) } }
        if has(["appletv","apple tv","tvos"]) { return ("appletv","Apple TV") }
        if has(["webos","web0s","netcast","qned","lg oled","lg smart tv","lg tv"]) { return ("tv","LG TV") }
        if has(["bravia"]) { return ("tv","Sony BRAVIA") }
        if has(["tizen tv","samsung tv","samsung smart tv"]) { return ("tv","Samsung TV") }
        if has(["android tv","androidtv","google tv","googletv","bravia","webos","web0s","smarttv","smart-tv","smart tv","hbbtv","netcast","tizen tv","[tv]"]) || info.range(of:"\\btv\\b",options:.regularExpression) != nil {
            return ("tv",has(["android","google tv"]) ? "Android TV" : "TV")
        }
        if has(["ipad","ipados"]) { return ("ipad","iPad") }
        if has(["iphone"]) { return ("iphone","iPhone") }
        if has(["android"]) {
            return has(["mobile","phone","smartphone"]) ? ("smartphone","Android · "+t[9]) : ("apps.iphone","Android")
        }
        if has(["ios/"," ios ","cfnetwork"]) { return ("apple.logo",has(["ios/"," ios "]) ? "iOS" : "Apple") }
        return (player ? "play.rectangle" : "externaldrive.connected.to.line.below",player ? t[7] : t[8])
    }
}

@MainActor final class Discovery: ObservableObject {
    @Published var devices = [String:MediaDevice]()
    @Published var busy = false
    @Published var failed = false
    func search() {
        guard !busy else { return }
        busy = true
        failed = false
        Task {
            let result = await Task.detached(priority:.utility) { () -> [String:MediaDevice]? in
                let child = Process(), pipe = Pipe()
                configureEngine(child,["--devices"])
                child.standardOutput = pipe
                do { try child.run() } catch { return nil }
                DispatchQueue.global().asyncAfter(deadline:.now()+10) {
                    if child.isRunning { child.terminate() }
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                child.waitUntilExit()
                return try? JSONDecoder().decode([String:MediaDevice].self,from:data)
            }.value
            devices = result ?? [:]
            failed = result == nil
            busy = false
        }
    }
}

struct Devices: View {
    @State private var dataTab = false
    @State private var history = false
    @ObservedObject var library: Library
    @StateObject private var discovery = Discovery()
    @AppStorage("introLanguage") var language = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "es"
    private var t:[String] {
        switch language {
        case "en": return ["DLNA devices","Lists devices advertising media services on your network. Some phones appear only when their DLNA app opens Nautilus. A recent request does not mean playback.","Search","Searching…","No devices found","Detected","Sending data","Player","Server","Phone","Last access","Check local network access."]
        case "fr": return ["Appareils DLNA","Appareils qui annoncent leurs services multimédias sur le réseau. Certains téléphones apparaissent uniquement quand leur application DLNA ouvre Nautilus. Un accès ne garantit pas la lecture.","Rechercher","Recherche…","Aucun appareil détecté","Détecté","Envoi","Lecteur","Serveur","Mobile","Dernier accès","Vérifiez l’accès au réseau local."]
        case "de": return ["DLNA-Geräte","Hier erscheinen Geräte mit Mediendiensten im Netzwerk. Einige Handys erscheinen erst beim Zugriff auf Nautilus über eine DLNA-App. Ein Zugriff bedeutet nicht unbedingt Wiedergabe.","Suchen","Suche…","Keine Geräte gefunden","Erkannt","Übertragung","Player","Server","Handy","Letzter Zugriff","Lokalen Netzwerkzugriff prüfen."]
        case "it": return ["Dispositivi DLNA","Elenca i dispositivi che offrono servizi multimediali in rete. Alcuni telefoni appaiono solo quando la loro app DLNA apre Nautilus. Un accesso non indica sempre la riproduzione.","Cerca","Ricerca…","Nessun dispositivo","Rilevato","Invio in corso","Lettore","Server","Cellulare","Ultimo accesso","Verifica l’accesso alla rete locale."]
        case "pt": return ["Equipamentos DLNA","Mostra equipamentos que anunciam serviços multimédia na rede. Certos telemóveis só aparecem ao abrir o Nautilus numa aplicação DLNA. Um acesso não garante reprodução.","Procurar","A procurar…","Nenhum equipamento","Detetado","A enviar","Leitor","Servidor","Telemóvel","Último acesso","Verifique o acesso à rede local."]
        case "ru": return ["Устройства DLNA","Здесь видны устройства с медиасервисами в сети. Некоторые телефоны появятся только после открытия Nautilus через приложение DLNA. Обращение не означает воспроизведение.","Поиск","Поиск…","Нет устройств","Обнаружено","Передача","Плеер","Сервер","Телефон","Последний доступ","Проверьте доступ к локальной сети."]
        case "zh": return ["DLNA 设备","显示在局域网中广播媒体服务的设备。部分手机只有在使用 DLNA 应用访问 Nautilus 时才会显示。最近访问并不代表正在播放。","搜索","搜索中…","未发现设备","已发现","传输中","播放器","服务器","手机","上次访问","请检查本地网络权限。"]
        default: return ["Equipos DLNA","Aquí aparecen los equipos que anuncian servicios multimedia en tu red. Algunos móviles solo aparecen al abrir Nautilus desde una app DLNA. Un acceso reciente no implica que estén reproduciendo.","Buscar","Buscando…","No se han detectado equipos","Detectado","Enviando datos","Reproductor","Servidor","Móvil","Último acceso","Comprueba el permiso de red local."]
        }
    }
    @State private var aliases = UserDefaults.standard.dictionary(forKey:"deviceNames") as? [String:String] ?? [:]
    @State private var editing: String?
    @State private var details: String?
    @State private var draft = ""
    private var editLabels:[String] {
        switch language {
        case "en": return ["Device name","Save","Cancel","Reset"]
        case "fr": return ["Nom de l’appareil","Enregistrer","Annuler","Réinitialiser"]
        case "de": return ["Gerätename","Speichern","Abbrechen","Zurücksetzen"]
        case "it": return ["Nome dispositivo","Salva","Annulla","Ripristina"]
        case "pt": return ["Nome do equipamento","Guardar","Cancelar","Repor"]
        case "ru": return ["Имя устройства","Сохранить","Отмена","Сбросить"]
        case "zh": return ["设备名称","保存","取消","重置"]
        default: return ["Nombre del equipo","Guardar","Cancelar","Restablecer"]
        }
    }
    private func save(_ value:String?) {
        guard let key = editing else { return }
        aliases[key] = value
        UserDefaults.standard.set(aliases,forKey:"deviceNames")
        editing = nil
    }
    private var editor: some View {
        let clean = draft.trimmingCharacters(in:.whitespacesAndNewlines)
        return VStack(alignment:.leading,spacing:16) {
            Text(editLabels[0]).font(.headline)
            TextField(editLabels[0],text:$draft).textFieldStyle(.roundedBorder)
            HStack {
                Button(editLabels[3]) { save(nil) }
                Spacer()
                Button(editLabels[2]) { editing = nil }.keyboardShortcut(.cancelAction)
                Button(editLabels[1]) { save(clean) }.keyboardShortcut(.defaultAction)
                    .disabled(clean.isEmpty || clean.count > 50)
            }
        }.padding(22).frame(width:420)
    }
    private var addresses:[String] { Set(discovery.devices.keys).union(library.devices.keys).sorted() }
    private func row(_ ip:String) -> some View {
        let client = library.devices[ip]
        let device = discovery.devices[ip] ?? MediaDevice(player:true,friendlyName:nil,manufacturer:nil,modelName:nil,modelDescription:nil,server:nil)
        let (icon,kind) = device.identity(client?.agent ?? "",t)
        let key = device.identifier.flatMap { $0.lowercased().hasPrefix("uuid:") ? $0.lowercased() : nil } ?? "ip:"+ip
        let title = aliases[key] ?? [device.friendlyName,device.modelName].compactMap{$0}.first { !$0.isEmpty } ?? kind
        return HStack(spacing:10) {
            Circle().fill((client?.transfers ?? 0) > 0 ? Color.green : discovery.devices[ip] != nil ? Color.teal : Color.gray).frame(width:8,height:8)
            Image(systemName:icon).font(.system(size:24)).foregroundStyle(.teal).frame(width:34)
            VStack(alignment:.leading,spacing:3) {
                Text(title).bold().lineLimit(1).help(title)
                if let profile = device.modelName, !profile.isEmpty, profile != title { Text(profile).font(.caption2).lineLimit(1) }
                Text((title == kind ? "" : kind+" · ")+ip).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment:.trailing,spacing:3) {
                if (client?.transfers ?? 0) > 0 { Text(t[6]).foregroundStyle(.green) }
                else if discovery.devices[ip] != nil { Text(t[5]).foregroundStyle(.teal) }
                if let client {
                    HStack(spacing:4) { Text(t[10]); Text(client.last,style:.time) }
                        .font(.caption).foregroundStyle(.secondary)
                }
            }.fixedSize()
            Button { details = ip } label: { Image(systemName:"info.circle") }
                .buttonStyle(.borderless)
                .popover(isPresented:Binding(get:{ details == ip },set:{ if !$0 { details = nil } })) {
                    VStack(alignment:.leading,spacing:6) {
                        Text(title).bold()
                        Text(kind+" · "+ip)
                        Picker("Perfil",selection:Binding(get:{library.profiles[ip] ?? "auto"},set:{library.setProfile($0,for:ip)})) {
                            Text("Según servidor").tag("auto")
                            Text("LG · Original").tag("original")
                            Text("LG · Compatible / VHS").tag("compatible")
                            Text("LG · 720p").tag("720")
                        }
                        Text("VHS requiere un mando y reproductor compatibles con velocidad DLNA. Perfil por IP. Vuelve a abrir la carpeta.").font(.caption).foregroundStyle(.secondary)
                        Text([device.manufacturer,device.modelName,device.modelDescription,device.server,device.identifier].compactMap{$0}.filter{!$0.isEmpty}.joined(separator:"\n"))
                        if let client {
                            if !client.route.isEmpty {
                                Text(client.route).bold()
                                if client.transfers > 0 {Text(client.metric);Text("Búfer del Mac · \(client.buffer)%")}
                                if !client.interruption.isEmpty {Text("Última espera · "+client.interruption).font(.caption).foregroundStyle(.orange)}
                            }
                            Text(client.agent)
                            Text(t[10]+" · "+client.last.formatted())
                            Text("HTTP · "+String(client.requests)+"     ↑ "+String(client.transfers))
                        }
                    }.frame(width:290,alignment:.leading).padding().textSelection(.enabled)
                }
            Button {
                draft = title
                editing = key
            } label: {
                Image(systemName:"pencil.circle").font(.title3).foregroundStyle(.teal)
            }.buttonStyle(.borderless).help(editLabels[0]).accessibilityLabel(editLabels[0])
        }.padding(.horizontal,8)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Picker("Vista",selection:$dataTab) {
                    Text(t[0]).tag(false)
                    Text(["en":"Data","fr":"Données","de":"Daten","it":"Dati","pt":"Dados","ru":"Данные","zh":"数据"][language] ?? "Datos").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:232)
                Spacer()
                Button { history = true } label: { Label("Historial",systemImage:"clock.arrow.circlepath") }.sheet(isPresented:$history) { TransferHistory() }
                if discovery.busy { ProgressView().controlSize(.small) }
                Button { discovery.search() } label: { Label(t[2],systemImage:"arrow.clockwise") }.disabled(discovery.busy)
            }
            if dataTab {
                LivePanel(meters:library.meters,devices:discovery.devices,aliases:aliases,clients:library.devices,labels:t)
            } else {
            Text(t[1]).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            HStack { Text("Equipo · IP"); Spacer(); Text("Estado · Acceso") }.font(.caption.bold()).foregroundStyle(.secondary)
            let ips = addresses
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(0..<max(6,ips.count),id:\.self) { index in
                        Group {
                            if index < ips.count { row(ips[index]) }
                            else {
                                HStack {
                                    Text(String(format:"%02d",index+1)).monospacedDigit()
                                    Image(systemName:"network")
                                    Spacer()
                                }.padding(.horizontal,10).foregroundStyle(.secondary)
                            }
                        }.frame(minHeight:37)
                        Divider()
                    }
                }
            }.background(.thinMaterial,in:RoundedRectangle(cornerRadius:9))
            if discovery.failed { Text(t[11]).font(.caption).foregroundStyle(.orange) }
            HStack {
                Label(t[5]+" · "+String(discovery.devices.count),systemImage:"antenna.radiowaves.left.and.right")
                Spacer()
                Label(t[6]+" · "+String(library.devices.values.filter{$0.transfers > 0}.count),systemImage:"arrow.up.circle")
            }.font(.caption).foregroundStyle(.secondary)
            }
        }.sheet(isPresented:Binding(get:{ editing != nil },set:{ if !$0 { editing = nil } })) { editor }
        .onAppear { discovery.search() }
        .onReceive(Timer.publish(every:30,on:.main,in:.common).autoconnect()) { _ in
            if NSApp.keyWindow != nil { discovery.search() }
        }
    }
}
