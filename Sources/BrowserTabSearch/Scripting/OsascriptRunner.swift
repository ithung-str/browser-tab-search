import Foundation

struct OsascriptRunner: ScriptRunning {
    var timeout: TimeInterval

    /// Default is generous: the very first Apple Event to a browser triggers the
    /// macOS Automation consent prompt, which blocks osascript until the user
    /// answers. A short timeout would kill that prompt. Steady-state list/focus
    /// calls return in well under a second, so this ceiling is only ever reached
    /// on first-run consent or a genuinely hung browser.
    init(timeout: TimeInterval = 30) {
        self.timeout = timeout
    }

    /// osascript's message when Automation permission is missing. -1743 is
    /// errAEEventNotPermitted; -1744 is errAEEventWouldRequireUserConsent.
    private static func isPermissionError(_ stderr: String) -> Bool {
        stderr.contains("-1743")
            || stderr.contains("-1744")
            || stderr.lowercased().contains("not allowed to send apple events")
            || stderr.lowercased().contains("not authorized to send apple events")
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
                } else if Self.isPermissionError(err) {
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
