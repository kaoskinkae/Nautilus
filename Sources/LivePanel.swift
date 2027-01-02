import SwiftUI
import History

struct MeterTrace {
    var sample: LiveSample
    var speeds = [Double]()
    var levels = [Double]()
    var smoothed = 0.0
    mutating func add(_ value: LiveSample) {
        sample = value
        smoothed = speeds.isEmpty ? value.rate : 0.35 * value.rate + 0.65 * smoothed
        speeds.append(smoothed)
        levels.append(Double(value.level))
        if speeds.count > 48 { speeds.removeFirst(); levels.removeFirst() }
    }
}

final class LiveMeters: ObservableObject {
    @Published var streams = [String:MeterTrace]()
    func record(_ sample: LiveSample) {
        var trace = streams[sample.id] ?? MeterTrace(sample:sample)
        trace.add(sample)
        streams[sample.id] = trace
    }
}

struct LEDStrip: View {
    let values: [Double]
    let maximum: Double
    var height: CGFloat = 62
    var body: some View {
        Canvas { context,size in
            let dx = size.width / 48, dy = size.height / 12
            for i in 0..<48 {
                let index = i + values.count - 48
                let value = index < 0 ? 0 : values[index] / maximum
                for j in 0..<12 {
                    let rect = CGRect(x:CGFloat(i)*dx,y:size.height-CGFloat(j+1)*dy,width:max(1,dx-2),height:max(1,dy-1))
                    let color = Color(hue: Double(j)*0.031, saturation:0.80,brightness:0.98)
                    let lit = Double(j) < value * 12
                    context.fill(Path(roundedRect:rect,cornerRadius:1),with:.color(lit ? color : .white.opacity(0.08)))
                }
            }
        }.frame(height:height).accessibilityHidden(true)
    }
}

struct MeterFace: View {
    let trace: MeterTrace
    var body: some View {
        let s = trace.sample
        let peak = max(1,ceil(trace.speeds.max() ?? 1))
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text(s.title).font(.headline).lineLimit(1).truncationMode(.middle).help(s.title)
                Spacer()
                Text(s.started,style:.timer).monospacedDigit().help("Tiempo de esta transferencia")
            }
            HStack {
                Text(s.route.components(separatedBy:" · byte").first ?? s.route)
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount:Int64(s.bytes),countStyle:.file)+" enviados")
                Text("Esperas · "+String(s.waits))
            }.font(.caption).foregroundStyle(.secondary)
            VStack(spacing:8) {
                HStack {
                    Label("Envío al equipo",systemImage:"waveform")
                    Spacer()
                    Text(String(format:"%.2f Mbps",trace.smoothed)).foregroundStyle(.cyan)
                }
                LEDStrip(values:trace.speeds,maximum:peak)
                HStack {
                    Label("Búfer del Mac",systemImage:"internaldrive")
                    Spacer()
                    Text(String(format:"%.1f / %.0f MiB   %d %%",Double(s.queued)/1048576,Double(s.capacity)/1048576,s.level)).foregroundStyle(.mint)
                }
                LEDStrip(values:trace.levels,maximum:100)
                HStack {
                    Text("Últimos 12 s · escala de envío hasta "+String(Int(peak))+" Mbps")
                    Spacer()
                    Text(s.status).lineLimit(1).help(s.status)
                }.font(.caption2).foregroundStyle(.white.opacity(0.78))
            }.font(.callout.weight(.medium)).monospacedDigit().padding(13)
             .foregroundStyle(.white).background(Color(red:0.025,green:0.075,blue:0.105),in:RoundedRectangle(cornerRadius:13))
        }
    }
}

extension LiveMeters {
    var byHost: [String:[MeterTrace]] {
        Dictionary(grouping:streams.values,by:{ $0.sample.host })
            .mapValues { $0.sorted { $0.sample.started < $1.sample.started } }
    }
}

struct MeterSummary: View {
    let trace: MeterTrace
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(trace.sample.title).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(trace.sample.started,style:.timer).monospacedDigit()
            }.font(.caption)
            HStack(spacing:16) {
                VStack(alignment:.leading,spacing:5) {
                    Text(String(format:"Envío · %.2f Mbps",trace.smoothed))
                    LEDStrip(values:trace.speeds,maximum:max(1,ceil(trace.speeds.max() ?? 1)),height:44)
                }
                VStack(alignment:.leading,spacing:5) {
                    Text("Búfer del Mac · \(trace.sample.level) %")
                    LEDStrip(values:trace.levels,maximum:100,height:44)
                }
            }.font(.caption.monospacedDigit().weight(.medium))
        }.padding(9).foregroundStyle(.white)
            .background(Color(red:0.025,green:0.075,blue:0.105),in:RoundedRectangle(cornerRadius:10))
    }
}

struct LivePanel: View {
    @ObservedObject var meters: LiveMeters
    let devices: [String:MediaDevice]
    let aliases: [String:String]
    let clients: [String:Client]
    let labels: [String]
    @State private var expanded = Set<String>()
    @State private var selectedHost: String?
    @State private var overview = false

    private func arrow(_ delta:Int, _ hosts:[String], _ index:Int) -> some View {
        Button {
            selectedHost = hosts[(index + delta + hosts.count) % hosts.count]
        } label: {
            Image(systemName:delta < 0 ? "chevron.left" : "chevron.right")
                .font(.headline).frame(width:26,height:24).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.teal)
         .accessibilityLabel(delta < 0 ? "Equipo anterior" : "Equipo siguiente")
    }

    private func card(_ host:String,_ traces:[MeterTrace],compact:Bool, pages:[String] = []) -> some View {
        let device = devices[host] ?? MediaDevice(player:true,friendlyName:nil,manufacturer:nil,modelName:nil,modelDescription:nil,server:nil)
        let agent = traces.first?.sample.agent ?? clients[host]?.agent ?? ""
        let (icon,kind) = device.identity(agent,labels)
        let key = device.identifier?.lowercased() ?? ""
        let title = aliases[key] ?? aliases["ip:"+host] ?? device.friendlyName ?? device.modelName ?? kind
        let small = compact && !expanded.contains(host)
        return VStack(alignment:.leading,spacing:7) {
            HStack {
                if pages.count > 1, let index = pages.firstIndex(of:host) {
                    arrow(-1,pages,index)
                    Spacer(minLength:0)
                    Label(title,systemImage:icon).font(.headline).lineLimit(1).help(host)
                    Text("· \(index + 1) de \(pages.count)").monospacedDigit().fixedSize()
                    Spacer(minLength:0)
                    arrow(1,pages,index)
                    Button { overview = true } label: { Image(systemName:"square.grid.2x2") }
                        .help("Ver todos los equipos").accessibilityLabel("Ver todos los equipos")
                } else {
                    Label(title,systemImage:icon).font(.headline).lineLimit(1)
                    Text(host).foregroundStyle(.secondary).font(.caption)
                    Spacer()
                }
                if traces.isEmpty {
                    Text(devices[host] == nil ? "Sin envío activo" : "Sin reproducción").font(.caption).foregroundStyle(.secondary)
                } else if compact {
                    Button(small ? "Detalles" : "Resumir") {
                        if small { expanded.insert(host) } else { expanded.remove(host) }
                    }.controlSize(.small)
                }
            }
            ForEach(traces,id:\.sample.id) { trace in
                if small { MeterSummary(trace:trace) } else { MeterFace(trace:trace) }
            }
        }.padding(9).background(.thinMaterial,in:RoundedRectangle(cornerRadius:12))
    }

    var body: some View {
        let groups = meters.byHost
        let active = groups.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let idle = Set(devices.keys).union(clients.keys.filter {
            guard let c = clients[$0] else { return false }
            return c.transfers > 0 || Date().timeIntervalSince(c.last) < 120
        }).subtracting(active).sorted()
        if active.isEmpty && idle.isEmpty {
            VStack(spacing:12) {
                Image(systemName:"waveform").font(.largeTitle).foregroundStyle(.teal)
                Text("Esperando reproducción").font(.headline)
                Text("Abre un vídeo desde el televisor o el móvil.").foregroundStyle(.secondary)
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        } else {
            ScrollView {
                LazyVStack(spacing:10) {
                    if active.count > 1 && !overview {
                        let host = selectedHost.flatMap { active.contains($0) ? $0 : nil } ?? active[0]
                        card(host,groups[host] ?? [],compact:false,pages:active)
                            .id(host)
                    } else {
                        if active.count > 1 {
                            Button("Ver uno por uno") { overview = false }
                        }
                        ForEach(active+idle,id:\.self) { host in
                            card(host,groups[host] ?? [],compact:meters.streams.count > 1)
                        }
                    }
                }
            }.onChange(of:active) { hosts in
                if hosts.count < 2 { overview = false }
                if !hosts.contains(selectedHost ?? "") { selectedHost = hosts.first }
            }.onAppear {
                if !active.contains(selectedHost ?? "") { selectedHost = active.first }
            }
        }
    }
}
