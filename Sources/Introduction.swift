import SwiftUI

struct Introduction: View {
    @ObservedObject var library: Library
    let name: String
    @State private var diving = false
    @AppStorage("introLanguage") private var language = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "es"
    private let texts = [
        "es":["Español","Disfruta de tus películas y series en el televisor o el móvil desde tu Mac, a través de tu red doméstica DLNA.","Versión","Creado por","Todos los derechos reservados.","Iniciar servidor","Detener servidor","Elige una carpeta para empezar."],
        "en":["English","Stream movies and TV shows from your Mac to your TV or phone over your home network with DLNA.","Version","Created by","All rights reserved.","Start server","Stop server","Choose a folder to get started."],
        "fr":["Français","Regardez vos films et séries depuis votre Mac sur votre téléviseur ou téléphone via votre réseau domestique DLNA.","Version","Créé par","Tous droits réservés.","Démarrer","Arrêter","Choisissez un dossier."],
        "de":["Deutsch","Streame Filme und Serien vom Mac über DLNA im Heimnetz auf deinen Fernseher oder dein Smartphone.","Version","Entwickelt von","Alle Rechte vorbehalten.","Server starten","Server stoppen","Wähle einen Ordner aus."],
        "it":["Italiano","Guarda film e serie dal Mac sulla TV o sul telefono tramite la rete domestica DLNA.","Versione","Creato da","Tutti i diritti riservati.","Avvia server","Ferma server","Scegli una cartella."],
        "pt":["Português","Veja filmes e séries do Mac na televisão ou no telemóvel através da rede doméstica DLNA.","Versão","Criado por","Todos os direitos reservados.","Iniciar servidor","Parar servidor","Escolha uma pasta."],
        "ru":["Русский","Смотрите фильмы и сериалы с Mac на телевизоре или телефоне по домашней сети DLNA.","Версия","Автор","Все права защищены.","Запустить","Остановить","Выберите папку."],
        "zh":["简体中文","通过家庭 DLNA 网络，在电视或手机上观看 Mac 中的电影和电视剧。","版本","作者","保留所有权利。","启动服务器","停止服务器","请先选择文件夹。"]
    ]
    private var t:[String] { texts[language] ?? texts["es"]! }
    private var version:String { Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.1" }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:20) {
                Button { diving = true } label: {
                    if let image = NSImage(contentsOf:assets.appendingPathComponent("Nautilus.jpg")) {
                        Image(nsImage:image).resizable().frame(width:132,height:132)
                            .frame(width:94,height:94).clipShape(RoundedRectangle(cornerRadius:21))
                            .shadow(color:.cyan.opacity(0.23),radius:9,y:3)
                    }
                }.buttonStyle(.plain).accessibilityLabel("Nautilus")
                VStack(alignment:.leading,spacing:6) {
                    Text("Nautilus").font(.system(size:24,weight:.bold,design:.rounded))
                    Text(t[2]+" "+version).font(.headline).foregroundStyle(.secondary)
                    Menu {
                        ForEach(texts.keys.sorted(),id:\.self) { key in
                            Button(texts[key]![0]) { language = key }
                        }
                    } label: { Label(t[0],systemImage:"globe") }.fixedSize().controlSize(.small)
                }
            }
            Text(t[1]).font(.system(size:14)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
            Spacer()
            HStack {
                Circle().fill(library.process == nil ? Color.secondary : Color.green).frame(width:8,height:8)
                Text(library.scanning ? "…" : library.status).font(.callout)
            }
            Button(library.process == nil ? t[5] : t[6]) {
                if library.process == nil { library.start(name) } else { library.stop() }
            }.buttonStyle(.borderedProminent).tint(.teal).disabled(library.scanning || name.isEmpty || library.files.isEmpty)
            Text(library.files.isEmpty ? t[7] : "DLNA · LAN").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Divider()
            HStack {
                HStack(spacing:3) { Text(t[3]); Text("kaoskinkae").bold() }
                Spacer()
                Text("© 2026 "+t[4]).foregroundStyle(.secondary)
            }.font(.caption)
        }.sheet(isPresented:$diving) { DeepSea() }
    }
}
