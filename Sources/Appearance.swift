import SwiftUI

struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .underWindowBackground
        view.state = .active
        return view
    }
    func updateNSView(_ view:NSVisualEffectView, context:Context) {}
}

struct AppearanceSettings: View {
    @AppStorage("appearance") var mode = 0
    @AppStorage("glassTransparency") var transparency = 0.65
    @AppStorage("accent") var accent = 0
    @Environment(\.accessibilityReduceTransparency) var reduced
    @AppStorage("introLanguage") var language = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "es"
    static let colors:[Color] = [.teal,.blue,.indigo,.purple,.pink,.orange,.green]
    static func labels(_ lang:String) -> [String] {
        switch lang {
        case "en": return ["Appearance","Server","Automatic","Light","Dark","Transparency","Accent color","Reset","Follows macOS appearance.","Reduced transparency is enabled in macOS."]
        case "fr": return ["Apparence","Serveur","Auto","Clair","Sombre","Transparence","Couleur d’accent","Réinitialiser","Suit l’apparence de macOS.","Transparence réduite dans macOS."]
        case "de": return ["Darstellung","Server","Automatisch","Hell","Dunkel","Transparenz","Akzentfarbe","Zurücksetzen","Folgt der macOS-Darstellung.","Transparenz in macOS reduziert."]
        case "it": return ["Aspetto","Server","Automatico","Chiaro","Scuro","Trasparenza","Colore principale","Ripristina","Segue l’aspetto di macOS.","Trasparenza ridotta in macOS."]
        case "pt": return ["Aparência","Servidor","Automático","Claro","Escuro","Transparência","Cor de destaque","Repor","Segue a aparência do macOS.","Transparência reduzida no macOS."]
        case "ru": return ["Оформление","Сервер","Авто","Светлая","Тёмная","Прозрачность","Цвет акцента","Сбросить","Как в macOS.","Прозрачность снижена в macOS."]
        case "zh": return ["外观","服务器","自动","浅色","深色","透明度","强调色","重置","跟随 macOS 外观。","macOS 已降低透明度。"]
        default: return ["Apariencia","Servidor","Automático","Claro","Oscuro","Transparencia","Color de acento","Restablecer","Se adapta al modo claro u oscuro de macOS.","macOS tiene activada la reducción de transparencia."]
        }
    }
    private func sample(_ index:Int, _ title:String) -> some View {
        let dark = Color(red:0.10,green:0.12,blue:0.17)
        let light = Color(white:0.97)
        let shades = [[light,light,dark,dark],[light,light],[dark,dark],[.cyan,.indigo]]
        return Button { mode = index } label: {
            VStack(spacing:7) {
                ZStack {
                    LinearGradient(colors:shades[index],startPoint:.topLeading,endPoint:.bottomTrailing)
                    HStack(spacing:5) {
                        RoundedRectangle(cornerRadius:4).fill(.gray.opacity(0.35)).frame(width:20)
                        VStack(alignment:.leading,spacing:5) {
                            Capsule().fill(Self.colors[accent]).frame(width:30,height:6)
                            Capsule().fill(.gray.opacity(0.55)).frame(height:4)
                            Capsule().fill(.gray.opacity(0.55)).frame(width:24,height:4)
                        }
                    }.padding(6).background(.white.opacity(index == 3 ? 0.3 : 0),in:RoundedRectangle(cornerRadius:7)).padding(6)
                }.frame(height:62).clipShape(RoundedRectangle(cornerRadius:10))
                 .overlay(RoundedRectangle(cornerRadius:10).stroke(mode == index ? Self.colors[accent] : .gray.opacity(0.3),lineWidth:mode == index ? 2.5 : 1))
                Text(title).font(.callout).fontWeight(mode == index ? .semibold : .regular)
            }.frame(maxWidth:.infinity)
        }.buttonStyle(.plain).accessibilityAddTraits(mode == index ? .isSelected : [])
    }
    var body: some View {
        let t = Self.labels(language)
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                ForEach(0..<4) { i in sample(i,i == 3 ? "Glass" : t[i+2]) }
            }
            if mode == 3 && !reduced {
                HStack {
                    Text(t[5])
                    Slider(value:$transparency,in:0...1,step:0.05)
                    Text(transparency,format:.percent).monospacedDigit().frame(width:44)
                }
            } else if mode == 0 || mode == 3 {
                Text(mode == 0 ? t[8] : t[9]).font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            Text(t[6]).font(.headline)
            HStack(spacing:13) {
                ForEach(Self.colors.indices,id:\.self) { i in
                    Button { accent = i } label: {
                        Circle().fill(Self.colors[i]).frame(width:23,height:23)
                            .overlay { if i == accent { Image(systemName:"checkmark").bold().foregroundStyle(.white) } }
                    }.buttonStyle(.plain).accessibilityLabel(t[6]+" "+String(i+1))
                }
            }
            Spacer()
            HStack {
                Spacer()
                Button(t[7]) { mode = 0; accent = 0; transparency = 0.65 }
            }
        }
    }
}
