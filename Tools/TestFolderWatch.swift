import Foundation

@main
struct TestFolderWatch {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("Series")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let watch = FolderWatch()
        let queue = DispatchQueue(label: "watch.test")
        let signal = DispatchSemaphore(value: 0)
        queue.sync { watch.observe([root.path], queue: queue) { signal.signal() } }
        let file = nested.appendingPathComponent("Episode.mkv")
        try Data([1]).write(to: file)
        precondition(signal.wait(timeout: .now()+8) == .success)
        try FileManager.default.removeItem(at: file)
        precondition(signal.wait(timeout: .now()+8) == .success)
        queue.sync { watch.observe([], queue: queue) {} }
        print("OK: recursive addition and removal")
    }
}
