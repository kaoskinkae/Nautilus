import SwiftUI
import History
import Charts

struct TransferHistory: View {
    @Environment(\.dismiss) private var dismiss
    @State private var records = [Transfer]()
    @State private var selected: String?
    @State private var power = [(Date,String)]()
    @State private var failure = ""

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label("Historial DLNA",systemImage:"clock.arrow.circlepath").font(.headline)
                Spacer()
                Button("Exportar…") { export() }.disabled(records.isEmpty)
                Button("Cerrar") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Últimos 30 días · Cada fila es una petición. Una espera puede ser una pausa del reproductor.").font(.caption).foregroundStyle(.secondary)
            if records.isEmpty {
                Spacer()
                Text("Aún no hay transferencias registradas.").frame(maxWidth:.infinity)
                Spacer()
            } else {
                List(records, selection:$selected) { r in
                    HStack {
                        Circle().fill(color(r)).frame(width:9,height:9)
                        Text(r.title).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(r.host)
                        Text(r.started,style:.time).monospacedDigit()
                    }.tag(r.id)
                }.frame(minHeight:95)
                if let r = records.first(where: { $0.id == selected }) ?? records.first {
                    detail(r)
                }
            }
            if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
        }.padding(16).frame(width:550,height:450)
        .task {
            while !Task.isCancelled {
                records = await Task.detached { Journal.recent() }.value
                try? await Task.sleep(nanoseconds:15_000_000_000)
            }
        }
        .task { power = await Task.detached { Self.events() }.value }
    }

    private func color(_ r:Transfer) -> Color {
        if r.error { return .red }
        if r.waits > 0 || r.state == "Conexión cerrada" || stale(r) { return .orange }
        return r.state == "En curso" ? .blue : .green
    }
    private func stale(_ r:Transfer) -> Bool {
        r.state == "En curso" && Date().timeIntervalSince(r.updated) > 60
    }
    private func detail(_ r: Transfer) -> some View {
        let rates = r.samples.map(\.rate)
        let events = power.filter { $0.0 >= r.started && $0.0 <= r.updated }
        return VStack(alignment:.leading,spacing:5) {
            Text(r.title).bold().lineLimit(1).help(r.title)
            Text(r.agent + " · " + r.route).lineLimit(1)
            Text(r.started.formatted() + " – " + r.updated.formatted(date:.omitted,time:.standard) + " · " + (stale(r) ? "Sin cierre registrado" : r.state))
            Text(ByteCountFormatter.string(fromByteCount:Int64(r.bytes),countStyle:.file) + " · " + String(Int(r.updated.timeIntervalSince(r.started))) + " s · Esperas ≥ 10 s: " + String(r.waits))
            Text(String(format:"Media %.2f Mbps",r.average) + (rates.isEmpty ? "" : String(format:" · Mín. %.2f · Máx. %.2f",rates.min() ?? 0,rates.max() ?? 0)))
            if !rates.isEmpty {
                Text("Envío (Mbps)").foregroundStyle(.teal)
                Chart(r.samples,id:\.time) { p in
                    LineMark(x:.value("Hora",p.time),y:.value("Mbps",p.rate)).foregroundStyle(.teal)
                }.frame(height:50)
                Text("Búfer del servidor (%)")
                Chart(r.samples,id:\.time) { p in
                    BarMark(x:.value("Hora",p.time),y:.value("%",p.level)).foregroundStyle(p.level < 20 ? Color.red : p.level < 50 ? Color.yellow : Color.green)
                }.chartYScale(domain:0...100).chartXAxis(.hidden).frame(height:36)
            }
            ScrollView(.horizontal) {
                Text(events.map { $0.0.formatted(date:.omitted,time:.standard) + " " + $0.1 }.joined(separator:" · "))
            }.frame(height:18)
        }.font(.caption).textSelection(.enabled)
    }

    nonisolated private static func events() -> [(Date,String)] {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/pmset")
        task.arguments = ["-g","log"]
        task.standardOutput = pipe
        guard (try? task.run()) != nil else { return [] }
        let format = DateFormatter()
        format.locale = Locale(identifier:"en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        var result = [(Date,String)]()
        var pending = Data()
        while true {
            let data = pipe.fileHandleForReading.availableData
            if data.isEmpty { break }
            pending.append(data)
            while let end = pending.firstIndex(of:10) {
                let line = String(decoding:pending[..<end],as:UTF8.self)
                pending.removeSubrange(...end)
                let label:String
                if line.contains("Display is turned off") { label = "Pantalla apagada" }
                else if line.contains("Display is turned on") { label = "Pantalla encendida" }
                else if line.contains("Entering Sleep") { label = "Reposo" }
                else if line.contains("Wake from") { label = "Reactivación" }
                else { continue }
                if let date = format.date(from:String(line.prefix(25))) { result.append((date,label)) }
            }
        }
        return result
    }
    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Nautilus.json"
        panel.message = "Incluye nombres de archivo, direcciones IP y datos del reproductor."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        do { try encoder.encode(records).write(to:url,options:.atomic); failure = "" }
        catch { failure = error.localizedDescription }
    }
}
