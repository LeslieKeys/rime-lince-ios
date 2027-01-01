import Foundation
import CDirectRime

public enum RimeWorkKind: Sendable {
    case input
    case candidateRead
    case correction
    case lifecycle
    case diagnostic

    var isHighPriority: Bool {
        switch self {
        case .input, .lifecycle: return true
        case .candidateRead, .correction, .diagnostic: return false
        }
    }
}

/// Dedicated single OS thread executor guaranteeing a fixed `std::thread::id` for
/// `direct_rime::Engine` ownership across all synchronous and async callers.
/// Uses two priority lanes (`inputQueue` vs `backgroundQueue`) so interactive keystrokes
/// always preempt candidate pagination, autocorrection probes, and diagnostics.
private final class RimeExecutorThread: @unchecked Sendable {
    private let condition = NSCondition()
    private var inputQueue: [(() -> Void)?] = []
    private var inputHead: Int = 0
    private var backgroundQueue: [(() -> Void)?] = []
    private var backgroundHead: Int = 0
    private var latestSeq: UInt64 = 0
    private var lastInputTime: CFTimeInterval = 0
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

    private func popLocked(queue: inout [(() -> Void)?], head: inout Int) -> (() -> Void)? {
        guard head < queue.count else { return nil }
        let work = queue[head]
        queue[head] = nil
        head += 1
        if head == queue.count {
            queue.removeAll(keepingCapacity: true)
            head = 0
        } else if head >= 64 {
            queue.removeFirst(head)
            head = 0
        }
        return work
    }

    private func runLoop() {
        while true {
            var work: (() -> Void)?
            condition.lock()
            while inputHead >= inputQueue.count && backgroundHead >= backgroundQueue.count && !isStopped {
                condition.wait()
            }
            // Always prioritize interactive input/lifecycle work over background candidate/correction reads
            if inputHead < inputQueue.count {
                work = popLocked(queue: &inputQueue, head: &inputHead)
            } else if backgroundHead < backgroundQueue.count {
                work = popLocked(queue: &backgroundQueue, head: &backgroundHead)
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

    var pendingInputCount: Int {
        condition.lock()
        let count = inputQueue.count - inputHead
        condition.unlock()
        return count
    }

    var pendingBackgroundCount: Int {
        condition.lock()
        let count = backgroundQueue.count - backgroundHead
        condition.unlock()
        return count
    }

    var pendingCount: Int {
        condition.lock()
        let count = (inputQueue.count - inputHead) + (backgroundQueue.count - backgroundHead)
        condition.unlock()
        return count
    }

    func bumpInputSeq(now: CFTimeInterval) -> UInt64 {
        condition.lock()
        latestSeq &+= 1
        lastInputTime = now
        let seq = latestSeq
        condition.unlock()
        return seq
    }

    func isInputStable(expectedSeq: UInt64, minIdleSeconds: CFTimeInterval, now: CFTimeInterval) -> Bool {
        condition.lock()
        let ok = (latestSeq == expectedSeq)
            && (inputQueue.count == inputHead)
            && ((now - lastInputTime) >= minIdleSeconds)
        condition.unlock()
        return ok
    }

    func isSeqCurrent(_ expectedSeq: UInt64) -> Bool {
        condition.lock()
        let ok = (latestSeq == expectedSeq)
        condition.unlock()
        return ok
    }

    func sync<T>(kind: RimeWorkKind = .input, _ block: @escaping () throws -> T) throws -> T {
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
        let wrapped: () -> Void = {
            do {
                result = .success(try block())
            } catch {
                result = .failure(error)
            }
            sem.signal()
        }
        if kind.isHighPriority {
            inputQueue.append(wrapped)
        } else {
            backgroundQueue.append(wrapped)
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

    func sync<T>(kind: RimeWorkKind = .input, _ block: @escaping () -> T) -> T {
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
        let wrapped: () -> Void = {
            value = block()
            sem.signal()
        }
        if kind.isHighPriority {
            inputQueue.append(wrapped)
        } else {
            backgroundQueue.append(wrapped)
        }
        condition.signal()
        condition.unlock()
        sem.wait()
        return value
    }

    func async(kind: RimeWorkKind = .input, _ block: @escaping () -> Void) {
        condition.lock()
        if isStopped {
            condition.unlock()
            return
        }
        if kind.isHighPriority {
            inputQueue.append(block)
        } else {
            backgroundQueue.append(block)
        }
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

public struct RimePerformanceSnapshot: Sendable {
    public let sampleCount: Int
    public let avgKeyMs: Double
    public let p95KeyMs: Double
    public let maxKeyMs: Double
    public let avgEndToEndMs: Double
    public let p95EndToEndMs: Double
    public let maxQueueDepth: Int
    public let coalescedStaleCount: Int
}

/// Fixed-capacity ring buffer for O(1) latency recording without array shifting.
private struct LatencyRingBuffer {
    private var buffer: [Double]
    private var writeIndex: Int = 0
    private var count: Int = 0
    let capacity: Int

    init(capacity: Int = 256) {
        self.capacity = max(1, capacity)
        self.buffer = Array(repeating: 0, count: max(1, capacity))
    }

    mutating func append(_ value: Double) {
        buffer[writeIndex] = value
        writeIndex = (writeIndex + 1) % capacity
        if count < capacity { count += 1 }
    }

    mutating func reset() {
        writeIndex = 0
        count = 0
    }

    func values() -> [Double] {
        guard count > 0 else { return [] }
        if count < capacity {
            return Array(buffer[0..<count])
        }
        return Array(buffer[writeIndex..<capacity]) + Array(buffer[0..<writeIndex])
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
    private let metricsLock = NSLock()
    private var keyLatencies = LatencyRingBuffer(capacity: 256)
    private var endToEndLatencies = LatencyRingBuffer(capacity: 256)
    private var maxQueueDepth: Int = 0
    private var coalescedStaleCount: Int = 0

    public init(store: AppGroupStore = AppGroupStore()) {
        self.store = store
    }

    deinit {
        stop()
        executor.shutdown()
    }

    /// Executes `block` asynchronously in strict FIFO order on the dedicated `rime-main`
    /// thread without blocking the caller (e.g. `@MainActor` during rapid key bursts).
    public func enqueueAsync(kind: RimeWorkKind = .input, _ block: @escaping () -> Void) {
        executor.async(kind: kind, block)
    }

    /// Number of interactive input/lifecycle tasks currently waiting on `rime-main`.
    public var pendingInputCount: Int {
        executor.pendingInputCount
    }

    /// Number of background candidate/correction/diagnostic tasks currently waiting on `rime-main`.
    public var pendingBackgroundCount: Int {
        executor.pendingBackgroundCount
    }

    /// Total queued tasks currently waiting on `rime-main`.
    public var pendingWorkCount: Int {
        executor.pendingCount
    }

    /// Advances the input sequence counter and records the timestamp of the latest user input.
    @discardableResult
    public func markNewInputEvent(now: CFTimeInterval = CFAbsoluteTimeGetCurrent()) -> UInt64 {
        executor.bumpInputSeq(now: now)
    }

    /// Returns true only if `expectedSeq` is still the latest input event, no interactive
    /// input work is pending on `rime-main`, and at least `minIdleSeconds` have elapsed.
    public func isInputStable(
        expectedSeq: UInt64,
        minIdleSeconds: CFTimeInterval = 0.0,
        now: CFTimeInterval = CFAbsoluteTimeGetCurrent()
    ) -> Bool {
        executor.isInputStable(expectedSeq: expectedSeq, minIdleSeconds: minIdleSeconds, now: now)
    }

    public func isInputSeqCurrent(_ expectedSeq: UInt64) -> Bool {
        executor.isSeqCurrent(expectedSeq)
    }

    public func recordKeyMetrics(latencyMs: Double, queueDepth: Int, coalesced: Bool) {
        metricsLock.lock()
        keyLatencies.append(latencyMs)
        if queueDepth > maxQueueDepth { maxQueueDepth = queueDepth }
        if coalesced { coalescedStaleCount += 1 }
        metricsLock.unlock()
    }

    public func recordEndToEndLatency(ms: Double) {
        guard ms >= 0, ms < 10_000 else { return }
        metricsLock.lock()
        endToEndLatencies.append(ms)
        metricsLock.unlock()
    }

    public func resetPerformanceMetrics() {
        metricsLock.lock()
        keyLatencies.reset()
        endToEndLatencies.reset()
        maxQueueDepth = 0
        coalescedStaleCount = 0
        metricsLock.unlock()
    }

    public func performanceSnapshot() -> RimePerformanceSnapshot {
        metricsLock.lock()
        let samples = keyLatencies.values()
        let e2eSamples = endToEndLatencies.values()
        let maxQ = maxQueueDepth
        let dropped = coalescedStaleCount
        metricsLock.unlock()

        let (avgE2E, p95E2E): (Double, Double) = {
            guard !e2eSamples.isEmpty else { return (0, 0) }
            let sorted = e2eSamples.sorted()
            let avg = e2eSamples.reduce(0, +) / Double(e2eSamples.count)
            let p95Idx = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))
            return (avg, sorted[p95Idx])
        }()

        guard !samples.isEmpty else {
            return RimePerformanceSnapshot(
                sampleCount: 0, avgKeyMs: 0, p95KeyMs: 0, maxKeyMs: 0,
                avgEndToEndMs: avgE2E, p95EndToEndMs: p95E2E,
                maxQueueDepth: maxQ, coalescedStaleCount: dropped
            )
        }
        let sorted = samples.sorted()
        let avg = samples.reduce(0, +) / Double(samples.count)
        let p95Idx = min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))
        return RimePerformanceSnapshot(
            sampleCount: samples.count,
            avgKeyMs: avg,
            p95KeyMs: sorted[p95Idx],
            maxKeyMs: sorted.last ?? 0,
            avgEndToEndMs: avgE2E,
            p95EndToEndMs: p95E2E,
            maxQueueDepth: maxQ,
            coalescedStaleCount: dropped
        )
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
        executor.sync(kind: .lifecycle) { [self] in
            if started {
                engine?.stop()
                started = false
            }
            engine = nil
            lastSnapshot = nil
        }
    }

    /// Non-blocking engine stop on `rime-main` so UI lifecycle callbacks (`viewWillDisappear`)
    /// never block `@MainActor`.
    public func stopAsync() {
        executor.async(kind: .lifecycle) { [self] in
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

    public func performAction(
        _ action: DRAction,
        index: Int32 = 0,
        value: String = "",
        kind: RimeWorkKind = .input
    ) -> RimeSnapshot {
        executor.sync(kind: kind) { [self] in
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
        performAction(.buildCorrection, value: variantsPayload, kind: .correction)
    }

    /// Atomically verifies input stability, generation, and revision directly on `rime-main`
    /// immediately before invoking native `buildCorrection`. Prevents TOCTOU races where a
    /// new keystroke arrives between the stability check and native mutation.
    public func buildCorrectionIfStable(
        variantsPayload: String,
        expectedGeneration: Int64,
        expectedRevision: Int64,
        expectedSeq: UInt64? = nil,
        minIdleSeconds: CFTimeInterval = 0.0
    ) -> RimeSnapshot? {
        executor.sync(kind: .correction) { [self] in
            guard let engine, started,
                  currentGeneration == expectedGeneration,
                  currentRevision == expectedRevision else {
                return nil
            }
            if let expectedSeq,
               !executor.isInputStable(expectedSeq: expectedSeq, minIdleSeconds: minIdleSeconds, now: CFAbsoluteTimeGetCurrent()) {
                return nil
            }
            let snap = RimeSnapshot(
                native: engine.action(
                    withGeneration: currentGeneration,
                    revision: currentRevision,
                    action: .buildCorrection,
                    index: 0,
                    value: variantsPayload,
                    statistics: false
                )
            )
            currentRevision = snap.revision
            lastSnapshot = snap
            return snap
        }
    }

    public func clearCorrection() -> RimeSnapshot {
        performAction(.clearCorrection)
    }

    public func rawInput(kind: RimeWorkKind = .correction) -> (text: String, caret: Int)? {
        executor.sync(kind: kind) { [self] in
            guard let engine, started, currentGeneration > 0 else { return nil }
            guard let raw = engine.rawInput(withGeneration: currentGeneration, revision: currentRevision) else {
                return nil
            }
            return (raw.text, Int(raw.caret))
        }
    }

    public func loadCandidates(offset: Int, limit: Int) -> [String] {
        executor.sync(kind: .candidateRead) { [self] in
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
