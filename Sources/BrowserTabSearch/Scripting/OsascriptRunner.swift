import Foundation

struct OsascriptRunner: ScriptRunning {
    var timeout: TimeInterval

    init(timeout: TimeInterval = 5) {
        self.timeout = timeout
    }

    func run(script: URL, arguments: [String]) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [script.path] + arguments
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr

            // Thread-safe buffers: drain both pipes concurrently while the process runs
            // to avoid blocking on write when output exceeds the OS pipe buffer (~64KB).
            final class Buffer {
                private let lock = NSLock()
                private var _data = Data()
                func append(_ chunk: Data) {
                    lock.lock()
                    defer { lock.unlock() }
                    _data.append(chunk)
                }
                func take() -> Data {
                    lock.lock()
                    defer { lock.unlock() }
                    return _data
                }
            }
            let outBuf = Buffer()
            let errBuf = Buffer()

            stdout.fileHandleForReading.readabilityHandler = { fh in
                let chunk = fh.availableData
                if chunk.isEmpty { fh.readabilityHandler = nil } else { outBuf.append(chunk) }
            }
            stderr.fileHandleForReading.readabilityHandler = { fh in
                let chunk = fh.availableData
                if chunk.isEmpty { fh.readabilityHandler = nil } else { errBuf.append(chunk) }
            }

            process.terminationHandler = { proc in
                // Clear handlers, then read any data remaining in the pipe buffer after exit.
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                let finalOut = stdout.fileHandleForReading.readDataToEndOfFile()
                let finalErr = stderr.fileHandleForReading.readDataToEndOfFile()
                if !finalOut.isEmpty { outBuf.append(finalOut) }
                if !finalErr.isEmpty { errBuf.append(finalErr) }

                let out = String(data: outBuf.take(), encoding: .utf8) ?? ""
                let err = String(data: errBuf.take(), encoding: .utf8) ?? ""

                if proc.terminationReason == .uncaughtSignal {
                    continuation.resume(throwing: ScriptError.timedOut)
                } else if proc.terminationStatus == 0 {
                    continuation.resume(returning: out)
                } else if err.contains("-1743") {
                    continuation.resume(throwing: ScriptError.permissionDenied)
                } else {
                    continuation.resume(throwing: ScriptError.failed(err))
                }
            }

            do {
                try process.run()
            } catch {
                stdout.fileHandleForReading.readabilityHandler = nil
                stderr.fileHandleForReading.readabilityHandler = nil
                process.terminationHandler = nil
                continuation.resume(throwing: ScriptError.failed(error.localizedDescription))
                return
            }

            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if process.isRunning { process.terminate() }
            }
        }
    }
}
