import Foundation
import CDirectRime

/// Dedicated single OS thread executor guaranteeing a fixed `std::thread::id` for
/// `direct_rime::Engine` ownership across all synchronous and async callers.
/// Unlike `DispatchQueue.sync` (which executes on the calling thread and violates
/// `Engine::owner()` when invoked from background Tasks), every closure runs on the
/// exact same OS thread `cn.llkeys.keys.rimelince.rime-main`.
private final class RimeExecutorThread: @unchecked Sendable {
    private let condition = NSCondition()
    private var pending: [() -> Void] = []
    private var isStopped = false
    private var thread: Thread!

    init(name: String) {
        let t = Thread { [weak self] in
            self?.runLoop()
        }
        t.name = name
        t.qualityOfService = .userInteractive
        self.thread = t
        t.start()
    }

    private func runLoop() {
        while true {
            var work: (() -> Void)?
            condition.lock()
            while pending.isEmpty && !isStopped {
                condition.wait()
            }
            if !pending.isEmpty {
                work = pending.removeFirst()
            } else if isStopped {
                condition.unlock()
                return
            }
            condition.unlock()

            if let work {
                autoreleasepool {
                    work()
                }
            }
        }
    }

    func sync<T>(_ block: @escaping () throws -> T) throws -> T {
        if Thread.current === thread {
            return try block()
        }
        let sem = DispatchSemaphore(value: 0)
        var result: Result<T, Error>?
        condition.lock()
        if isStopped {
            condition.unlock()
            throw NSError(
                domain: "DirectRimeBackend",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Rime executor thread already stopped"]
            )
        }
        pending.append {
            do {
                result = .success(try block())
            } catch {
                result = .failure(error)
            }
            sem.signal()
        }
        condition.signal()
        condition.unlock()
        sem.wait()
        guard let result else {
            throw NSError(
                domain: "DirectRimeBackend",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Rime executor thread already stopped"]
            )
        }
        return try result.get()
    }

    func sync<T>(_ block: @escaping () -> T) -> T {
        if Thread.current === thread {
            return block()
        }
        let sem = DispatchSemaphore(value: 0)
        var value: T!
        condition.lock()
        if isStopped {
            condition.unlock()
            return block()
        }
        pending.append {
            value = block()
            sem.signal()
        }
        condition.signal()
        condition.unlock()
        sem.wait()
        return value
    }

    func async(_ block: @escaping () -> Void) {
        condition.lock()
        if isStopped {
            condition.unlock()
            return
        }
        pending.append(block)
        condition.signal()
        condition.unlock()
    }

    func shutdown() {
        condition.lock()
        isStopped = true
        condition.broadcast()
        condition.unlock()
    }
}

/// Single-owner Rime backend executing all native calls serially on a dedicated
/// OS thread (`rime-main`), mirroring Android's `DirectRimeBackend` ownership and
/// generation/revision contract.
public final class DirectRimeBackend: @unchecked Sendable {
    public let store: AppGroupStore
    private let executor = RimeExecutorThread(name: "cn.llkeys.keys.rimelince.rime-main")
    private var engine: DirectRimeEngine?
    private var started = false
    private var currentGeneration: Int64 = 0
    private var currentRevision: Int64 = 0
    private var lastSnapshot: RimeSnapshot?

    public init(store: AppGroupStore = AppGroupStore()) {
        self.store = store
    }

    deinit {
        stop()
        executor.shutdown()
    }

    /// Executes `block` asynchronously in strict FIFO order on the dedicated `rime-main`
    /// thread without blocking the caller (e.g. `@MainActor` during rapid key bursts).
    public func enqueueAsync(_ block: @escaping () -> Void) {
        executor.async(block)
    }

    // MARK: - Lifecycle

    public func start(fullCheck: Bool = false, minLogLevel: Int32 = 2) throws {
        try executor.sync { [self] in
            if started { return }
            try store.ensureDirectories()
            let eng = DirectRimeEngine()
            try eng.start(
                withSharedDir: store.sharedDataURL.path,
                userDir: store.userDataURL.path,
                version: LinceConstants.distributionVersion,
                fullCheck: fullCheck,
                minLogLevel: minLogLevel
            )
            self.engine = eng
            self.started = true
        }
    }

    public func stop() {
        executor.sync { [self] in
            if started {
                engine?.stop()
                started = false
            }
            engine = nil
            lastSnapshot = nil
        }
    }

    @discardableResult
    public func deploy() -> Bool {
        executor.sync { [self] in
            guard let engine, started else { return false }
            return engine.deploy()
        }
    }

    public func isDeploymentSucceeded() -> Bool {
        executor.sync { [self] in
            engine?.deploymentSucceeded() ?? false
        }
    }

    // MARK: - Session Management

    @discardableResult
    public func beginInput(
        program: String = "ios-host",
        noLearning: Bool = false,
        reuseAcrossApps: Bool = true,
        resetAscii: Bool = false
    ) -> RimeSnapshot {
        executor.sync { [self] in
            guard let engine, started else {
                return RimeSnapshot(native: DRSnapshot())
            }
            currentGeneration += 1
            let snap = RimeSnapshot(
                native: engine.begin(
                    withGeneration: currentGeneration,
                    program: program,
                    noLearning: noLearning,
                    reuseAcrossApps: reuseAcrossApps,
                    resetAscii: resetAscii
                )
            )
            currentRevision = snap.revision
            lastSnapshot = snap
            return snap
        }
    }

    @discardableResult
    public func endInput() -> RimeSnapshot {
        executor.sync { [self] in
            guard let engine, started, currentGeneration > 0 else {
                return RimeSnapshot(native: DRSnapshot())
            }
            let snap = RimeSnapshot(native: engine.end(withGeneration: currentGeneration))
            currentRevision = snap.revision
            lastSnapshot = snap
            return snap
        }
    }

    // MARK: - Key & Action Processing

    public func processKey(sym: Int32, mask: Int32 = 0, isRelease: Bool = false) -> RimeSnapshot {
        executor.sync { [self] in
            guard let engine, started, currentGeneration > 0 else {
                return RimeSnapshot(native: DRSnapshot())
            }
            let snap = RimeSnapshot(
                native: engine.key(
                    withGeneration: currentGeneration,
                    sym: sym,
                    mask: mask,
                    release: isRelease,
                    statistics: false
                )
            )
            currentRevision = snap.revision
            lastSnapshot = snap
            return snap
        }
    }

    public func performAction(_ action: DRAction, index: Int32 = 0, value: String = "") -> RimeSnapshot {
        executor.sync { [self] in
            guard let engine, started, currentGeneration > 0 else {
                return RimeSnapshot(native: DRSnapshot())
            }
            let snap = RimeSnapshot(
                native: engine.action(
                    withGeneration: currentGeneration,
                    revision: currentRevision,
                    action: action,
                    index: index,
                    value: value,
                    statistics: false
                )
            )
            currentRevision = snap.revision
            lastSnapshot = snap
            return snap
        }
    }

    public func selectCandidate(pageLocalIndex: Int) -> RimeSnapshot {
        performAction(.selectCandidateOnCurrentPage, index: Int32(pageLocalIndex))
    }

    public func selectCandidate(globalIndex: Int) -> RimeSnapshot {
        performAction(.selectCandidateGlobal, index: Int32(globalIndex))
    }

    public func deleteCandidate(globalIndex: Int) -> RimeSnapshot {
        performAction(.deleteCandidateGlobal, index: Int32(globalIndex))
    }

    public func changePage(backward: Bool) -> RimeSnapshot {
        performAction(.changePage, index: backward ? -1 : 1)
    }

    public func selectSchema(_ schemaId: String) -> RimeSnapshot {
        performAction(.selectSchema, value: schemaId)
    }

    public func setOption(_ option: String, enabled: Bool) -> RimeSnapshot {
        performAction(.setOption, index: enabled ? 1 : 0, value: option)
    }

    public func toggleAscii() -> RimeSnapshot {
        performAction(.toggleAscii)
    }

    public func setCaretPosition(_ byteOffset: Int) -> RimeSnapshot {
        performAction(.setCaretPos, index: Int32(byteOffset))
    }

    public func clearComposition() -> RimeSnapshot {
        performAction(.clearComposition)
    }

    public func commitComposition() -> RimeSnapshot {
        performAction(.commitComposition)
    }

    public func setPrivateInput(_ isPrivate: Bool) -> RimeSnapshot {
        performAction(.setPrivateInput, index: isPrivate ? 1 : 0)
    }

    public func buildCorrection(variantsPayload: String) -> RimeSnapshot {
        performAction(.buildCorrection, value: variantsPayload)
    }

    public func clearCorrection() -> RimeSnapshot {
        performAction(.clearCorrection)
    }

    public func rawInput() -> (text: String, caret: Int)? {
        executor.sync { [self] in
            guard let engine, started, currentGeneration > 0 else { return nil }
            guard let raw = engine.rawInput(withGeneration: currentGeneration, revision: currentRevision) else {
                return nil
            }
            return (raw.text, Int(raw.caret))
        }
    }

    public func loadCandidates(offset: Int, limit: Int) -> [String] {
        executor.sync { [self] in
            guard let engine, started, currentGeneration > 0 else { return [] }
            return engine.candidates(withGeneration: currentGeneration, offset: Int32(offset), limit: Int32(limit))
        }
    }

    // MARK: - Inspection & Sync

    public func currentSchema() -> String {
        executor.sync { [self] in
            guard let engine, started else { return LinceSchemaId.fullPinyin.rawValue }
            return engine.currentSchema()
        }
    }

    public func availableSchemas() -> [String] {
        executor.sync { [self] in
            guard let engine, started else { return [] }
            return engine.schemas()
        }
    }

    public func enabledOptions() -> Set<String> {
        executor.sync { [self] in
            guard let engine, started else { return [] }
            return Set(engine.options())
        }
    }

    @discardableResult
    public func syncUserData() -> Bool {
        executor.sync { [self] in
            guard let engine, started else { return false }
            return engine.sync()
        }
    }

    @discardableResult
    public func restoreUserDictionary(from path: String) -> Bool {
        executor.sync { [self] in
            guard let engine, started else { return false }
            return engine.restoreUserDictionary(path)
        }
    }

    /// Restores multiple `.userdb.txt` snapshots in a single native batch (one finalize +
    /// one re-deploy) and returns the list of snapshot paths that failed to restore.
    public func restoreUserDictionaries(from paths: [String]) -> [String] {
        guard !paths.isEmpty else { return [] }
        return executor.sync { [self] in
            guard let engine, started else { return paths }
            return engine.restoreUserDictionaries(paths)
        }
    }

    public func syncDirectory() -> String {
        executor.sync { [self] in
            guard let engine, started else { return store.syncURL.path }
            let dir = engine.syncDir()
            return dir.isEmpty ? store.syncURL.path : dir
        }
    }
}
