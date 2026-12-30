import Darwin
import Foundation

struct WorkerEnqueuePayload: Encodable {
    let cmd = "enqueue"
    let batch_id: String
    let paths: [String]
    let options: OptionsPayload

    struct OptionsPayload: Encodable {
        let quality_mode: String
        let preset: String
        let keep_metadata: Bool
        let strip_icc: Bool
        let output_dir: String?
        let output_suffix: String?
        let backup_mode: String
        let backup_dir: String?
    }
}

struct WorkerCancelPayload: Encodable {
    let cmd = "cancel"
    let id: String?
    let batch_id: String?
}

struct WorkerRestorePayload: Encodable {
    let cmd = "restore"
    let id: String
    let backup_path: String
    let target_path: String
}

struct WorkerShutdownPayload: Encodable {
    let cmd = "shutdown"
}

struct WorkerIncomingEvent: Decodable {
    let event: String
    let id: String?
    let batch_id: String?
    let path: String?
    let output_path: String?
    let format: String?
    let status: String?
    let original_size: UInt64?
    let new_size: UInt64?
    let saved_bytes: UInt64?
    let saved_percent: Double?
    let duration_ms: UInt64?
    let backup_path: String?
    let progress: Double?
    let error: String?
    let total: Int?
    let target_path: String?
    let ok: Bool?
}

/// Manages the persistent `pith --worker-json` child process and low-latency NDJSON pipe streaming.
final class WorkerProcess {
    private var process: Process?
    private var stdinPipe: Pipe?
    private var stdoutPipe: Pipe?
    private var stderrPipe: Pipe?
    private var stdinHandle: FileHandle?
    private let writeLock = NSLock()
    private let onEvent: @Sendable (WorkerIncomingEvent) -> Void
    private let onFatalError: @Sendable (String) -> Void

    init(
        onEvent: @escaping @Sendable (WorkerIncomingEvent) -> Void,
        onFatalError: @escaping @Sendable (String) -> Void
    ) {
        Darwin.signal(SIGPIPE, SIG_IGN)
        self.onEvent = onEvent
        self.onFatalError = onFatalError
    }

    static func locateWorkerBinary() -> URL? {
        let fm = FileManager.default

        if let overridePath = ProcessInfo.processInfo.environment["PITH_WORKER_BIN"],
           fm.isExecutableFile(atPath: overridePath) {
            return URL(fileURLWithPath: overridePath)
        }

        let bundleHelper = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/pith")
        if fm.isExecutableFile(atPath: bundleHelper.path) {
            return bundleHelper
        }

        if let execURL = Bundle.main.executableURL {
            let relHelper = execURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("Helpers/pith")
            if fm.isExecutableFile(atPath: relHelper.path) {
                return relHelper
            }
        }

        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        let devCandidates = [
            cwd.appendingPathComponent("target/release/pith"),
            cwd.appendingPathComponent("target/debug/pith"),
            cwd.appendingPathComponent("../../target/release/pith"),
            cwd.appendingPathComponent("../../target/debug/pith")
        ]
        for candidate in devCandidates where fm.isExecutableFile(atPath: candidate.standardizedFileURL.path) {
            return candidate.standardizedFileURL
        }

        return nil
    }

    func ensureRunning() -> Bool {
        if let proc = process, proc.isRunning {
            return true
        }

        guard let binURL = Self.locateWorkerBinary() else {
            onFatalError(L10n.tr("error.worker_not_found"))
            return false
        }

        let proc = Process()
        proc.executableURL = binURL
        proc.arguments = ["--worker-json"]

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        do {
            try proc.run()
        } catch {
            onFatalError(L10n.fmt("error.worker_launch_failed", error.localizedDescription))
            return false
        }

        self.process = proc
        self.stdinPipe = inPipe
        self.stdoutPipe = outPipe
        self.stderrPipe = errPipe
        self.stdinHandle = inPipe.fileHandleForWriting

        let readerHandle = outPipe.fileHandleForReading
        let fd = readerHandle.fileDescriptor
        let eventCallback = self.onEvent

        // Drain worker stderr asynchronously so a chatty codec warning stream can never block the 64 KB pipe buffer.
        let errReaderHandle = errPipe.fileHandleForReading
        let errFD = errReaderHandle.fileDescriptor
        DispatchQueue.global(qos: .utility).async {
            var discard = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = Darwin.read(errFD, &discard, discard.count)
                if n > 0 { continue }
                if n < 0 && errno == EINTR { continue }
                break
            }
            _ = errReaderHandle
        }

        // CRITICAL: Use raw POSIX `Darwin.read(fd, ...)` instead of `FileHandle.read(upToCount:)`.
        // `FileHandle.read(upToCount:)` loops until `count` bytes accumulate or EOF, which stalls
        // streaming IPC while the worker stays alive! `Darwin.read` returns immediately on every flush.
        DispatchQueue.global(qos: .userInteractive).async {
            var buffer = Data()
            let decoder = JSONDecoder()
            var chunk = [UInt8](repeating: 0, count: 8192)

            while true {
                let bytesRead = Darwin.read(fd, &chunk, chunk.count)
                if bytesRead > 0 {
                    buffer.append(&chunk, count: bytesRead)
                    while let nlIndex = buffer.firstIndex(of: 0x0A) {
                        let lineData = Data(buffer[buffer.startIndex..<nlIndex])
                        buffer.removeSubrange(buffer.startIndex...nlIndex)
                        if lineData.isEmpty { continue }
                        if let decoded = try? decoder.decode(WorkerIncomingEvent.self, from: lineData) {
                            eventCallback(decoded)
                        }
                    }
                } else if bytesRead == 0 {
                    break
                } else {
                    if errno == EINTR { continue }
                    break
                }
            }

            // Retain `readerHandle` until read loop exits so ARC never closes `fd` mid-read
            _ = readerHandle
        }

        return true
    }

    func send<T: Encodable>(_ command: T) {
        let encoder = JSONEncoder()
        guard var json = try? encoder.encode(command) else { return }
        json.append(0x0A)

        writeLock.lock()
        defer { writeLock.unlock() }

        for attempt in 0..<2 {
            guard ensureRunning(), let handle = stdinHandle else { return }
            let fd = handle.fileDescriptor
            let succeeded = json.withUnsafeBytes { rawBuf -> Bool in
                guard let base = rawBuf.baseAddress else { return false }
                var offset = 0
                while offset < rawBuf.count {
                    let written = Darwin.write(fd, base.advanced(by: offset), rawBuf.count - offset)
                    if written > 0 {
                        offset += written
                    } else if written < 0 && errno == EINTR {
                        continue
                    } else {
                        return false
                    }
                }
                return true
            }
            if succeeded {
                return
            }
            // Broken pipe: tear down stale handle and auto-respawn worker once
            if attempt == 0 {
                process = nil
                stdinHandle = nil
                stdinPipe = nil
                stdoutPipe = nil
                stderrPipe = nil
            }
        }
    }

    func shutdown() {
        writeLock.lock()
        if let proc = process, proc.isRunning, let handle = stdinHandle {
            if var data = try? JSONEncoder().encode(WorkerShutdownPayload()) {
                data.append(0x0A)
                try? handle.write(contentsOf: data)
            }
            try? handle.close()
        }
        stdinHandle = nil
        writeLock.unlock()

        if let proc = process, proc.isRunning {
            proc.waitUntilExit()
        }
        process = nil
        stdinPipe = nil
        stdoutPipe = nil
        stderrPipe = nil
    }
}
