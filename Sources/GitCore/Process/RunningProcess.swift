import Foundation

/// One child process, from its start to its end: its output gathered, its time limit kept, and a way to end it when
/// the call that started it is cancelled.
final class RunningProcess: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var stopped = false

    /// Ends the child, when the call was cancelled.
    func stop() {
        lock.lock()
        stopped = true
        let running = process
        lock.unlock()
        if let running, running.isRunning { running.terminate() }
    }

    func run(path: String, command: Command, environment: [String: String]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = command.arguments
        process.environment = environment
        if let directory = command.directory { process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true) }
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }

        lock.lock()
        if stopped {
            lock.unlock()
            return CommandResult(status: 130, err: "stopped before it started", ending: .timedOut)
        }
        self.process = process
        lock.unlock()

        do {
            try process.run()
        } catch {
            return CommandResult(status: 126, err: "\(command.tool) could not be started: \(error.localizedDescription)")
        }

        // Both pipes are read as the child writes, so a child that prints more than a pipe holds never waits on us.
        let printed = Gathered(), complained = Gathered()
        let reading = DispatchGroup()
        for (handle, into) in [(out.fileHandleForReading, printed), (err.fileHandleForReading, complained)] {
            reading.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                into.set(handle.readDataToEndOfFile())
                reading.leave()
            }
        }

        var timedOut = false
        if ended.wait(timeout: .now() + command.seconds) == .timedOut {
            timedOut = true
            process.terminate()
            if ended.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                _ = ended.wait(timeout: .now() + 2)
            }
        }
        // A child of the child may still hold the pipes: what was gathered by then is what is answered.
        _ = reading.wait(timeout: .now() + (timedOut ? 1 : 10))
        return CommandResult(status: timedOut ? 124 : process.terminationStatus, out: printed.text, err: complained.text,
                             ending: timedOut ? .timedOut : .exited)
    }
}

/// What one pipe gave, set from the thread that read it.
private final class Gathered: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func set(_ data: Data) {
        lock.lock()
        self.data = data
        lock.unlock()
    }

    var text: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: data, as: UTF8.self)
    }
}
