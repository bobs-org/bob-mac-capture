import CaptureCore
import Foundation

struct Options {
    var executable: String?
    var cycles = 60
    var projects: [String?] = [nil]

    init() {
        var args = CommandLine.arguments.dropFirst().makeIterator()
        while let option = args.next() {
            let value = args.next()
            switch (option, value) {
            case ("--sase", let path?):
                executable = path
            case ("--cycles", let count?) where (Int(count) ?? 0) > 0:
                cycles = Int(count)!
            case ("--project", let label?) where !label.isEmpty:
                projects.append(label)
            default:
                print(
                    "Usage: capture-sase-lsp-bench [--sase /path/to/sase] "
                        + "[--cycles N] [--project LABEL]...")
                exit(option == "--help" ? 0 : 2)
            }
        }
    }
}

func milliseconds(since start: ContinuousClock.Instant) -> Double {
    let parts = start.duration(to: .now).components
    return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
}

func rssKiB(_ pid: Int32) throws -> Int {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/ps")
    process.arguments = ["-o", "rss=", "-p", String(pid)]
    let pipe = Pipe()
    process.standardOutput = pipe
    try process.run()
    let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    guard
        let rss = Int(
            String(decoding: data, as: UTF8.self).trimmingCharacters(
                in: .whitespacesAndNewlines))
    else { throw SaseLspError.disconnected }
    return rss
}

func measure(_ session: SaseLspSession, options: Options) async throws {
    let start = ContinuousClock.now
    let capabilities = try await session.start()
    print(String(format: "cold initialize %.2f ms", milliseconds(since: start)))
    print("server \(capabilities.serverVersion ?? "unknown")")

    for (item, project) in options.projects.enumerated() {
        func cycle(_ index: Int) async throws -> (
            elapsed: Double, tokens: Double, completion: Double, rows: Int
        ) {
            let text = index.isMultiple(of: 2) ? "#plan #" : "#plan  #"
            let position = SaseLspPosition(line: 0, character: text.utf16.count)
            let before = ContinuousClock.now
            let doc = try await session.sync(item: item, text: text, project: project)
            guard doc.project == project else { throw SaseLspError.staleDocument }
            _ = try await session.semanticTokens(for: doc)
            let tokens = milliseconds(since: before)
            let completionStart = ContinuousClock.now
            let rows = try await session.completion(for: doc, at: position)
            return (
                milliseconds(since: before), tokens, milliseconds(since: completionStart),
                rows.count)
        }

        let first = try await cycle(0)
        print(
            "context \(project ?? "(default)")",
            String(format: "first tokens %.2f ms, first cycle %.2f ms", first.tokens, first.elapsed)
        )
        var samples: [Double] = []
        var completionSamples: [Double] = []
        for index in 1...options.cycles {
            let sample = try await cycle(index)
            samples.append(sample.elapsed)
            completionSamples.append(sample.completion)
        }
        samples.sort()
        completionSamples.sort()
        func percentile(_ values: [Double], _ fraction: Double) -> Double {
            values[Int(ceil(fraction * Double(values.count))) - 1]
        }
        print(
            "warm n=\(samples.count) rows=\(first.rows)",
            String(
                format: "p50 %.2f ms p95 %.2f ms max %.2f ms",
                percentile(samples, 0.50), percentile(samples, 0.95), percentile(samples, 1)))
        print(
            "warm completion n=\(completionSamples.count)",
            String(
                format: "p50 %.2f ms p95 %.2f ms max %.2f ms",
                percentile(completionSamples, 0.50), percentile(completionSamples, 0.95),
                percentile(completionSamples, 1)))
        await session.close(item: item)
    }
    guard let pid = await session.processIdentifier else { throw SaseLspError.disconnected }
    print("resident RSS \(try rssKiB(pid)) KiB")
}

let options = Options()
let session = SaseLspSession(configuredOverride: options.executable)
do {
    try await measure(session, options: options)
    await session.shutdown()
} catch {
    await session.shutdown()
    FileHandle.standardError.write(Data("Benchmark failed: \(error)\n".utf8))
    exit(1)
}
