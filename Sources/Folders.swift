import SwiftUI

struct Folders: View {
    @State private var showReview = false
    @ObservedObject var library: Library
    @AppStorage("introLanguage") var language = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "es"
    private var labels: [String] {
        switch language {
        case "en": return ["Shared folders","Choose ＋ and select one or more folders. Subfolders are included. New files are detected automatically. Removing a folder keeps your files.","Movies","TV Shows","Remove","Check every","Next check","Scanning…","Check now","No folders yet","Unavailable"]
        case "fr": return ["Dossiers partagés","Cliquez sur ＋ et choisissez un ou plusieurs dossiers. Les sous-dossiers sont inclus. La recherche est automatique. Retirer un dossier conserve ses fichiers.","Films","Séries","Retirer","Vérifier toutes les","Prochaine recherche","Recherche…","Actualiser","Aucun dossier","Indisponible"]
        case "de": return ["Freigegebene Ordner","Wähle ＋ und einen oder mehrere Ordner. Auch Unterordner werden automatisch nach neuen Dateien durchsucht. Beim Entfernen bleiben die Dateien erhalten.","Filme","Serien","Entfernen","Prüfen alle","Nächste Suche","Suche läuft…","Jetzt prüfen","Keine Ordner","Nicht verfügbar"]
        case "it": return ["Cartelle condivise","Scegli ＋ e seleziona una o più cartelle. La ricerca automatica include le sottocartelle. Rimuovere una cartella conserva i file.","Film","Serie","Rimuovi","Controlla ogni","Prossima ricerca","Ricerca…","Aggiorna","Nessuna cartella","Non disponibile"]
        case "pt": return ["Pastas partilhadas","Escolha ＋ e selecione uma ou mais pastas. A pesquisa automática inclui as subpastas. Remover uma pasta mantém os ficheiros.","Filmes","Séries","Remover","Verificar a cada","Próxima pesquisa","A pesquisar…","Atualizar","Sem pastas","Indisponível"]
        case "ru": return ["Общие папки","Выберите ＋ и добавьте одну или несколько папок. Поиск новых файлов во вложенных папках идёт автоматически. Удаление из списка сохраняет файлы.","Фильмы","Сериалы","Убрать","Интервал","Следующий поиск","Поиск…","Обновить","Нет папок","Недоступно"]
        case "zh": return ["共享文件夹","点按＋，选择一个或多个文件夹。系统会自动扫描这些文件夹及其子文件夹中的新文件。从列表移除文件夹不会删除文件。","电影","电视剧","移除","扫描间隔","下次扫描","扫描中…","立即扫描","暂无文件夹","不可用"]
        default: return ["Carpetas compartidas","Pulsa ＋ y elige una o varias carpetas. Nautilus busca archivos nuevos también en las subcarpetas. Quitar una carpeta de la lista conserva tus archivos.","Películas","Series","Quitar","Revisar cada","Próxima revisión","Buscando…","Revisar ahora","Sin carpetas compartidas","No disponible"]
        }
    }
    private func add(_ i:Int) {
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.allowsMultipleSelection = true
        picker.title = labels[i+2]
        guard picker.runModal() == .OK else { return }
        for url in picker.urls { library.roots[url.resolvingSymlinksInPath().path] = categories[i] }
        library.scan()
    }
    var body: some View {
        let t = labels
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(t[0]).font(.title3.bold())
                Spacer()
                if library.checking { ProgressView().controlSize(.small) }
                Button("Vídeos · \(library.checks.values.filter{$0.warning}.count) avisos"){ showReview = true }
            }.sheet(isPresented:$showReview){ReviewSheet(library:library)}
            Text(t[1]).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            let paths = library.roots.keys.sorted()
            ScrollView {
                LazyVStack(spacing:0) {
                    ForEach(0..<max(4,paths.count+1),id:\.self) { i in
                        HStack(spacing:8) {
                            Text(String(format:"%02d", i+1)).monospacedDigit().foregroundStyle(.secondary)
                            if i < paths.count {
                                let path = paths[i]
                                Image(systemName:"folder.fill").foregroundStyle(.teal)
                                Text(path).lineLimit(1).truncationMode(.middle).help(path)
                                Spacer(minLength:0)
                                if !FileManager.default.fileExists(atPath:path) {
                                    Image(systemName:"exclamationmark.triangle").foregroundStyle(.orange).help(t[10])
                                }
                                Button(t[4]) { library.roots[path] = nil; library.scan() }.controlSize(.small)
                            } else {
                                Image(systemName:"folder").foregroundStyle(.tertiary)
                                Spacer()
                            }
                            Button { add(0) } label: { Image(systemName:"plus.circle.fill").font(.title3).foregroundStyle(.teal) }.buttonStyle(.plain).help(t[0])
                        }.padding(.horizontal,9).frame(height:34)
                        Divider()
                    }
                }
            }.frame(minHeight:140).background(.thinMaterial,in:RoundedRectangle(cornerRadius:9))
            HStack {
                Text(t[5])
                TextField(t[5],value:$library.minutes,format:.number.grouping(.never))
                    .textFieldStyle(.roundedBorder).frame(width:64)
                Stepper("",value:$library.minutes,in:1...525600).labelsHidden()
                Text(language == "zh" ? "分钟" : language == "ru" ? "мин" : "min")
                Spacer()
                Button(t[8]) { library.scan() }.disabled(library.roots.isEmpty || library.scanning)
            }.font(.callout)
            if let date = library.lastScan {
                HStack {
                    Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)
                    Text(date,style:.time)
                    Spacer()
                    ForEach(0..<1) { i in
                        Text(t[i+2]+" · "+String(library.movieCount)).bold()
                        if library.additions[i] > 0 { Text("+"+String(library.additions[i])).foregroundStyle(.green) }
                    }
                }.font(.caption)
            }
            HStack {
                if library.scanning {
                    ProgressView().controlSize(.small)
                    Text(t[7])
                } else {
                    Image(systemName:"clock").foregroundStyle(.teal)
                    Text(t[6])
                    if let date = library.nextScan {
                        Text(timerInterval:Date.distantPast...date,countsDown:true).monospacedDigit().frame(width:58,alignment:.leading)
                    } else { Text("—") }
                }
            }.font(.callout)
        }
    }
}
