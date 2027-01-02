import Foundation

public struct Point: Codable {
    public let time: Date
    public let rate: Double
    public let level: Int
}

public struct Transfer: Codable, Identifiable {
    public private(set) var id = UUID().uuidString
    public let host, agent, title: String
    public var route = ""
    public var state = "En curso"
    public var started = Date(), updated = Date()
    public var bytes = 0
    public var samples = [Point]()
    public var waits = 0
    public var error = false
    public var average: Double { Double(bytes)*8e-6/max(0.001,updated.timeIntervalSince(started)) }
}

public final class Journal {
    private static let queue = DispatchQueue(label:"Nautilus.history", qos:.utility)
    private static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Nautilus/History")
    }
    private static func files() -> [URL] {
        let fm = FileManager.default
        let paths = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys:[.contentModificationDateKey])) ?? []
        let cutoff = Date().addingTimeInterval(-30*86400)
        return paths.filter { url in
            guard url.pathExtension == "json", UUID(uuidString:url.deletingPathExtension().lastPathComponent) != nil,
                  let date = try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate else { return false }
            if date < cutoff { try? fm.removeItem(at:url); return false }
            return true
        }
    }
    public static func recent() -> [Transfer] {
        files().compactMap { url -> Transfer? in
            guard let data = try? Data(contentsOf:url) else { return nil }
            return try? JSONDecoder().decode(Transfer.self,from:data)
        }.sorted { $0.started > $1.started }
    }
    private static var cleanup = Date.distantPast
    private var item: Transfer
    private var sampled = Date()
    private var previous = 0
    private var stalled = false
    private var lastChange = Date()
    public init(host:String,agent:String,file:String) {
        item = Transfer(host:host,agent:agent,title:(file as NSString).lastPathComponent)
    }
    public func route(_ name:String) { item.route = name; save() }
    // Called only on the stream's serial meter queue, drained before finish.
    public func tick(_ bytes:Int, _ level:Int) {
        let now = Date()
        let elapsed = now.timeIntervalSince(sampled)
        guard elapsed >= 5 else { return }
        if bytes != previous { lastChange = now; stalled = false }
        else if !stalled && now.timeIntervalSince(lastChange) >= 10 {
            item.waits += 1
            stalled = true
        }
        item.samples.append(Point(time:now,rate:Double(bytes-previous)*8e-6/elapsed,level:level))
        if item.samples.count > 2400 { item.samples.removeFirst() }
        previous = bytes
        sampled = now
        item.bytes = bytes
        if now.timeIntervalSince(item.updated) >= 15 { save() }
    }
    public func finish(_ bytes:Int, _ state:String, error:Bool = false) {
        item.bytes = bytes
        item.state = state
        item.error = error
        save()
    }
    private func save() {
        item.updated = Date()
        Self.queue.async { [record = item] in
            do {
                if Date().timeIntervalSince(Self.cleanup) > 3600 {
                    try FileManager.default.createDirectory(at:Self.folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                    _ = Self.files()
                    Self.cleanup = Date()
                }
                try JSONEncoder().encode(record).write(to:Self.folder.appendingPathComponent(record.id+".json"),options:.atomic)
            } catch { NSLog("Nautilus: error de historial %ld", (error as NSError).code) }
        }
    }
}

// A small, transient sample for the local control channel. Never send the full path.
public struct LiveSample: Codable {
    public let id, host, title, route, agent, status: String
    public let bytes, level, queued, capacity, waits: Int
    public let rate: Double
    public let started: Date
}
extension Journal {
    public var transferID: String { item.id }
    public func liveData(bytes:Int,level:Int,queued:Int,capacity:Int,rate:Double,status:String) -> String? {
        let sample = LiveSample(id:item.id,host:item.host,title:item.title,route:item.route,
            agent:item.agent,status:status,bytes:bytes,level:level,queued:queued,capacity:capacity,
            waits:item.waits,rate:rate,started:item.started)
        guard let data = try? JSONEncoder().encode(sample) else { return nil }
        return String(decoding:data,as:UTF8.self)
    }
}
