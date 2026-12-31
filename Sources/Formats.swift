import SwiftUI

struct Formats: View {
    @AppStorage("introLanguage") var language = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "es"
    private var words: [String] {
        switch language {
        case "en": return ["Video","Audio","Subtitles","Enjoy your videos and series!","There are other worlds, but they are in this one."]
        case "fr": return ["Vidéo","Audio","Sous-titres","Profitez de vos vidéos et séries !","Il y a d’autres mondes, mais ils sont dans celui-ci."]
        case "de": return ["Video","Audio","Untertitel","Viel Spaß mit deinen Videos und Serien!","Es gibt andere Welten, aber sie sind in dieser."]
        case "it": return ["Video","Audio","Sottotitoli","Goditi i tuoi video e le tue serie!","Ci sono altri mondi, ma sono in questo."]
        case "pt": return ["Vídeo","Áudio","Legendas","Desfruta dos teus vídeos e séries!","Há outros mundos, mas estão neste."]
        case "ru": return ["Видео","Аудио","Субтитры","Приятного просмотра видео и сериалов!","Есть другие миры, но они в этом."]
        case "zh": return ["视频","音频","字幕","尽情欣赏你的视频和剧集吧！","还有其他世界，但它们就在这个世界里。"]
        default: return ["Vídeo","Audio","Subtítulos","¡A disfrutar de tus vídeos y series!","Hay otros mundos, pero están en este."]
        }
    }
    private func group(_ index:Int, _ symbol:String, _ names:[String], _ colors:[Color]) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Label(words[index],systemImage:symbol).font(.headline)
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:6),count:index == 0 ? 5 : names.count),spacing:6) {
                ForEach(names.indices,id:\.self) { i in
                    let color = colors[i % colors.count]
                    HStack(spacing:4) {
                        Image(systemName:symbol).font(.system(size:12,weight:.semibold))
                        Text(names[i].uppercased()).font(.system(size:15,weight:.heavy,design:.rounded))
                    }.lineLimit(1).minimumScaleFactor(0.82)
                    .foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:37)
                    .background(LinearGradient(colors:[color,color.opacity(0.87),Color.black.opacity(0.32)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:9))
                    .background(color,in:RoundedRectangle(cornerRadius:9))
                    .overlay(RoundedRectangle(cornerRadius:9).stroke(.white.opacity(0.22),lineWidth:1))
                }
            }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            group(0,"play.rectangle.fill",videoFormats,[.blue,.indigo,Color(red:0.02,green:0.42,blue:0.76)])
            group(1,"waveform",audioFormats,[Color(red:0,green:0.49,blue:0.49),Color(red:0,green:0.45,blue:0.58)])
            group(2,"captions.bubble.fill",["srt","vtt","ass","ssa"],[Color(red:0.58,green:0.26,blue:0.79),.indigo])
            Spacer(minLength:0)
            Divider()
            HStack(spacing:9) {
                if let logo = NSImage(contentsOf:assets.appendingPathComponent("Nautilus.jpg")) {
                    Image(nsImage:logo).resizable().frame(width:68,height:68).frame(width:48,height:48).clipShape(RoundedRectangle(cornerRadius:11))
                }
                VStack(alignment:.leading,spacing:5) {
                    Text(words[3]).font(.system(size:15,weight:.bold,design:.rounded))
                    Text("«"+words[4]+"»").font(.system(size:12,design:.serif)).italic().foregroundStyle(.secondary)
                }
                Spacer(minLength:0)
                if let logo = NSImage(contentsOf:assets.appendingPathComponent("Codex.png")) {
                    Image(nsImage:logo).resizable().frame(width:54,height:54).accessibilityLabel("Codex").help("Codex")
                }
            }
        }
    }
}
