import SwiftUI

struct Release: Decodable, Identifiable {
    struct Asset: Decodable { let browser_download_url: URL; let name: String }
    let id: Int
    let tag_name: String
    let published_at: Date?
    let body: String?
    let assets: [Asset]
    var version: String { String(tag_name.drop(while: { $0 == "v" })) }
    var download: URL? {
        assets.first { $0.name.hasSuffix("-Intel.zip") && $0.browser_download_url.absoluteString.hasPrefix("https://github.com/kaoskinkae/Nautilus/releases/download/") }?.browser_download_url
    }
}

@MainActor final class Updates: ObservableObject {
    @Published var releases = [Release]()
    @Published var message = ""
    @Published var showing = false
    @Published var busy = false
    let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.1.2"
    var latest: Release? { releases.first { $0.download != nil && $0.version.compare(current,options:.numeric) == .orderedDescending } }
    func check(manual:Bool) async {
        let defaults = UserDefaults.standard
        if !manual {
            guard defaults.bool(forKey:"autoCheck") || defaults.bool(forKey:"remindOnce"), defaults.double(forKey:"nextCheck") < Date().timeIntervalSince1970 else { return }
        }
        if manual { showing = true }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        message = "Buscando actualizaciones…"
        do {
            var request = URLRequest(url:URL(string:"https://api.github.com/repos/kaoskinkae/Nautilus/releases")!,timeoutInterval:15)
            request.setValue("Nautilus/"+current,forHTTPHeaderField:"User-Agent")
            let (data,response) = try await URLSession.shared.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            releases = try decoder.decode([Release].self,from:data).filter {
                $0.version.range(of:"^[0-9]+([.][0-9]+)*$",options:.regularExpression) != nil
            }.sorted { $0.version.compare($1.version,options:.numeric) == .orderedDescending }
            defaults.set(Date().timeIntervalSince1970,forKey:"lastCheck")
            defaults.set(false,forKey:"remindOnce")
            defaults.set(Date().timeIntervalSince1970+86400,forKey:"nextCheck")
            message = latest.map { "Nautilus "+$0.version+" está disponible" } ?? "No hay una versión más reciente"
            if let latest, defaults.string(forKey:"ignoredVersion") != latest.version { showing = true }
        } catch { message = "No se pudo consultar GitHub. Vuelve a intentarlo." }
    }
}

struct UpdatePanel: View {
    @ObservedObject var model: Updates
    @AppStorage("autoCheck") var automatic = false
    @Environment(\.dismiss) var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(nsImage:NSApp.applicationIconImage).resizable().frame(width:58,height:58)
                VStack(alignment:.leading,spacing:5) {
                    Text(model.message).bold()
                    Text("Versión instalada · "+model.current+"   ·   Mac Intel").foregroundStyle(.secondary)
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
            }
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    ForEach(model.releases) { release in
                        Text("Novedades de Nautilus "+release.version).font(.headline)
                        if let date = release.published_at { Text(date,style:.date).foregroundStyle(.secondary) }
                        Text((release.body ?? "").replacingOccurrences(of:"**",with:"").replacingOccurrences(of:"`",with:"")).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                        Divider()
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
            }.background(.thinMaterial,in:RoundedRectangle(cornerRadius:8))
            Toggle("Buscar actualizaciones automáticamente al abrir Nautilus",isOn:$automatic)
            HStack {
                if let release = model.latest, let url = release.download {
                    Button("Omitir esta versión") {
                        UserDefaults.standard.set(release.version,forKey:"ignoredVersion")
                        dismiss()
                    }
                    Spacer()
                    Button("Recordármelo mañana") {
                        UserDefaults.standard.set(Date().timeIntervalSince1970+86400,forKey:"nextCheck")
                        UserDefaults.standard.set(true,forKey:"remindOnce")
                        dismiss()
                    }
                    Button("Descargar actualización") { NSWorkspace.shared.open(url) }.buttonStyle(.borderedProminent)
                } else {
                    Button("Buscar de nuevo") { Task { await model.check(manual:true) } }.disabled(model.busy)
                    Spacer()
                    Button("Cerrar") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
        }.padding(20).frame(width:565,height:470)
    }
}
