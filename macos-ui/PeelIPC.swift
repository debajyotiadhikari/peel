import Foundation

// MARK: - Persistent NDJSON IPC Client for `peel serve` + `peel-native`

struct PeelReceiptItem: Decodable, Identifiable {
    struct ReceiptBody: Decodable {
        let source: String?
        let output: String
        let output_bytes: Int
        let engine: String
        let verified: Bool
    }
    var id: String { receipt.output }
    let receipt: ReceiptBody
    let savings_pct: Double
}

struct DoctorCheckItem: Decodable, Identifiable {
    var id: String { name }
    let name: String
    let ok: Bool
    let required: Bool
    let detail: String
}

final class PeelIPCClient: @unchecked Sendable {
    var onTargets: ((_ id: UInt64, _ sourceFormats: [String], _ formats: [String], _ totalBytes: Int) -> Void)?
    var onProgress: ((_ id: UInt64, _ pct: Double, _ speed: String?, _ eta: Double?) -> Void)?
    var onVerifying: ((_ id: UInt64, _ stage: String) -> Void)?
    var onCompleted: ((_ id: UInt64, _ items: [PeelReceiptItem]) -> Void)?
    var onFailed: ((_ id: UInt64, _ stage: String, _ detail: String) -> Void)?
    var onDoctor: ((_ checks: [DoctorCheckItem]) -> Void)?

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var lineBuffer = Data()
    private var nextID: UInt64 = 1
    private let lock = NSLock()

    static func resolveBinary(name: String) -> URL? {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/\(name)")
        if FileManager.default.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        let installed = URL(fileURLWithPath: "/Applications/Peel.app/Contents/MacOS/\(name)")
        if FileManager.default.isExecutableFile(atPath: installed.path) {
            return installed
        }
        let brew = URL(fileURLWithPath: "/opt/homebrew/bin/\(name)")
        if FileManager.default.isExecutableFile(atPath: brew.path) {
            return brew
        }
        return nil
    }

    static func makeEnv() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        return env
    }

    func start() {
        lock.lock()
        defer { lock.unlock() }
        if let p = process, p.isRunning { return }
        guard let binURL = Self.resolveBinary(name: "peel") else {
            DispatchQueue.main.async {
                self.onFailed?(0, "spawn", "peel binary not found inside Peel.app or /Applications/Peel.app")
            }
            return
        }

        lineBuffer.removeAll(keepingCapacity: false)

        let proc = Process()
        proc.executableURL = binURL
        proc.arguments = ["serve"]
        proc.environment = Self.makeEnv()

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            self?.consume(data: chunk)
        }

        // Drain stderr continuously so a noisy FFmpeg/Rust run can never deadlock pipe buffers
        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
            }
        }

        proc.terminationHandler = { [weak self] _ in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil
            guard let self else { return }
            self.lock.lock()
            self.process = nil
            self.stdinHandle = nil
            self.lineBuffer.removeAll(keepingCapacity: false)
            self.lock.unlock()
        }

        do {
            try proc.run()
            self.process = proc
            self.stdinHandle = inPipe.fileHandleForWriting
        } catch {
            DispatchQueue.main.async {
                self.onFailed?(0, "spawn", "Failed to start peel serve: \(error.localizedDescription)")
            }
        }
    }

    @discardableResult
    func send(_ payload: [String: Any]) -> UInt64 {
        start()
        lock.lock()
        let id = nextID
        nextID += 1
        var body = payload
        body["id"] = id
        let handle = stdinHandle
        lock.unlock()

        guard let handle,
              var data = try? JSONSerialization.data(withJSONObject: body)
        else { return id }
        data.append(0x0A) // newline
        try? handle.write(contentsOf: data)
        return id
    }

    func probeTargets(paths: [String]) -> UInt64 {
        send(["cmd": "probe_targets", "paths": paths])
    }

    func convert(paths: [String], to: String, preset: PeelPreset) -> UInt64 {
        send(["cmd": "convert", "paths": paths, "to": to, "preset": preset.rawValue])
    }

    func shrink(paths: [String], targetPct: Int, targetBytes: Int64?, codec: String?, maxHeight: Int?) -> UInt64 {
        var payload: [String: Any] = ["cmd": "shrink", "paths": paths, "target_pct": targetPct]
        if let targetBytes { payload["target_bytes"] = targetBytes }
        if let codec { payload["codec"] = codec }
        if let maxHeight { payload["max_height"] = maxHeight }
        return send(payload)
    }

    func mute(paths: [String]) -> UInt64 {
        send(["cmd": "mute", "paths": paths])
    }

    func extract(paths: [String]) -> UInt64 {
        send(["cmd": "extract", "paths": paths])
    }

    func subtitleTxt(paths: [String]) -> UInt64 {
        send(["cmd": "sub_txt", "paths": paths])
    }

    func trim(path: String, startSecs: Double, endSecs: Double?) -> UInt64 {
        var body: [String: Any] = ["cmd": "trim", "paths": [path], "start_secs": startSecs]
        if let endSecs { body["end_secs"] = endSecs }
        return send(body)
    }

    func speed(path: String, factor: Double) -> UInt64 {
        send(["cmd": "speed", "paths": [path], "factor": factor])
    }

    func snapshot(path: String, atSecs: Double) -> UInt64 {
        send(["cmd": "snapshot", "paths": [path], "start_secs": atSecs])
    }

    func normalize(path: String) -> UInt64 {
        send(["cmd": "normalize", "paths": [path]])
    }

    func visualize(path: String) -> UInt64 {
        send(["cmd": "visualize", "paths": [path]])
    }

    func compress(paths: [String], preset: PeelPreset) -> UInt64 {
        send(["cmd": "compress", "paths": paths, "preset": preset.rawValue])
    }

    func stripMetadata(paths: [String]) -> UInt64 {
        send(["cmd": "strip_metadata", "paths": paths])
    }

    func archiveCreate(paths: [String], to: String) -> UInt64 {
        send(["cmd": "archive_create", "paths": paths, "to": to])
    }

    func cancel() {
        send(["cmd": "cancel"])
    }

    func doctor() {
        send(["cmd": "doctor"])
    }

    func shutdownAndWait() {
        lock.lock()
        let running = process?.isRunning ?? false
        let proc = process
        let handle = stdinHandle
        lock.unlock()
        guard running, let proc else { return }

        if let handle, var data = try? JSONSerialization.data(withJSONObject: ["id": 999999, "cmd": "shutdown"]) {
            data.append(0x0A)
            try? handle.write(contentsOf: data)
            try? handle.close()
        }

        let deadline = Date().addingTimeInterval(1.8)
        while proc.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if proc.isRunning {
            proc.terminate()
        }
    }

    private func consume(data: Data) {
        lineBuffer.append(data)
        while let nl = lineBuffer.firstIndex(of: 0x0A) {
            let lineData = lineBuffer.subdata(in: lineBuffer.startIndex..<nl)
            lineBuffer.removeSubrange(lineBuffer.startIndex...nl)
            guard !lineData.isEmpty,
                  let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                  let event = obj["event"] as? String
            else { continue }
            let id = (obj["id"] as? NSNumber)?.uint64Value ?? 0

            DispatchQueue.main.async {
                switch event {
                case "targets":
                    let src = obj["source_formats"] as? [String] ?? []
                    let fmts = obj["formats"] as? [String] ?? []
                    let bytes = (obj["total_bytes"] as? NSNumber)?.intValue ?? 0
                    self.onTargets?(id, src, fmts, bytes)

                case "progress":
                    let pct = (obj["pct"] as? NSNumber)?.doubleValue ?? 0
                    let speed = obj["speed"] as? String
                    let eta = (obj["eta_secs"] as? NSNumber)?.doubleValue
                    self.onProgress?(id, pct, speed, eta)

                case "verifying":
                    self.onVerifying?(id, obj["stage"] as? String ?? "verify")

                case "completed":
                    if let rawItems = obj["items"],
                       let data = try? JSONSerialization.data(withJSONObject: rawItems),
                       let decoded = try? JSONDecoder().decode([PeelReceiptItem].self, from: data) {
                        self.onCompleted?(id, decoded)
                    }

                case "failed":
                    let stage = obj["stage"] as? String ?? "error"
                    let detail = obj["detail"] as? String ?? "Conversion failed"
                    self.onFailed?(id, stage, detail)

                case "doctor":
                    if let raw = obj["checks"],
                       let data = try? JSONSerialization.data(withJSONObject: raw),
                       let checks = try? JSONDecoder().decode([DoctorCheckItem].self, from: data) {
                        self.onDoctor?(checks)
                    }

                default:
                    break
                }
            }
        }
    }

    // Direct native helper calls for PDFKit merge/split & Vision QR read (async pipe drain prevents >64KB deadlock)
    static func runNativeHelper(args: [String]) -> (code: Int32, stdout: String, stderr: String) {
        guard let helperURL = resolveBinary(name: "peel-native") else {
            return (-1, "", "peel-native helper not found inside Peel.app")
        }
        let proc = Process()
        proc.executableURL = helperURL
        proc.arguments = args
        proc.environment = makeEnv()
        let outP = Pipe()
        let errP = Pipe()
        proc.standardOutput = outP
        proc.standardError = errP

        let group = DispatchGroup()
        var outData = Data()
        var errData = Data()

        do {
            try proc.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        group.enter()
        DispatchQueue.global(qos: .utility).async {
            outData = outP.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .utility).async {
            errData = errP.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        proc.waitUntilExit()
        group.wait()

        return (
            proc.terminationStatus,
            String(data: outData, encoding: .utf8) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
