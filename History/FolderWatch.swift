import Foundation
import CoreServices

// All mutations and callbacks run on the owner's serial queue.
public final class FolderWatch {
    private var roots = Set<String>()
    private var stream: FSEventStreamRef?
    private var pending = false

    public init() {}

    private func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    deinit { stop() }

    private final class Handler {
        let run: () -> Void
        init(_ run: @escaping () -> Void) { self.run = run }
    }

    public func observe(_ paths: Set<String>, queue: DispatchQueue, changed: @escaping () -> Void) {
        guard paths != roots || stream == nil else { return }
        stop()
        roots = paths
        guard !paths.isEmpty else { return }
        let handler = Handler { [weak self] in
            guard let self, !self.pending else { return }
            self.pending = true
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self else { return }
                self.pending = false
                if !self.roots.isEmpty { changed() }
            }
        }
        var context = FSEventStreamContext(version: 0,
            info: Unmanaged.passUnretained(handler).toOpaque(),
            retain: { UnsafeRawPointer(Unmanaged<Handler>.fromOpaque($0!).retain().toOpaque()) },
            release: { Unmanaged<Handler>.fromOpaque($0!).release() }, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer
        let source = withExtendedLifetime(handler) {
            FSEventStreamCreate(nil, { _, pointer, count, _, events, _ in
                let mask = FSEventStreamEventFlags(kFSEventStreamEventFlagItemCreated |
                    kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemRenamed |
                    kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged)
                guard let pointer, (0..<count).contains(where: { events[$0] & mask != 0 }) else { return }
                Unmanaged<Handler>.fromOpaque(pointer).takeUnretainedValue().run()
            }, &context, Array(paths) as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.6, FSEventStreamCreateFlags(flags))
        }
        guard let source else { return }
        FSEventStreamSetDispatchQueue(source, queue)
        if FSEventStreamStart(source) { stream = source }
        else { FSEventStreamInvalidate(source); FSEventStreamRelease(source) }
    }
}
