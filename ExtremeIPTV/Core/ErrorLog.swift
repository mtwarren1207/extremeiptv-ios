import Foundation
import MetricKit
import Observation

/// Remembers the last error or crash so it can be read in Settings ("Last error / crash"),
/// like the crash note in the Android app.
@MainActor
@Observable
final class ErrorLog {
    static let shared = ErrorLog()

    private static let key = "lastError"
    private(set) var lastError: String? = UserDefaults.standard.string(forKey: ErrorLog.key)
    /// A crash from the last time the app ran, shown once when the app opens
    var crashToShow: String?

    func record(_ text: String) {
        let stamp = Date().formatted(date: .abbreviated, time: .standard)
        let entry = "\(stamp)\n\(text)"
        lastError = String(entry.prefix(4000))
        UserDefaults.standard.set(lastError, forKey: ErrorLog.key)
    }

    func recordCrash(_ text: String) {
        record(text)
        crashToShow = text
    }

    func clear() {
        lastError = nil
        UserDefaults.standard.removeObject(forKey: ErrorLog.key)
    }
}

/// Catches crashes two ways:
/// 1. Objective-C exceptions are written to a file the moment they happen and picked up on the next launch.
/// 2. Apple's MetricKit hands the app a crash report (for any kind of crash) on a later launch.
enum CrashCatcher {
    static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("crash.txt")
    }

    static func install() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        NSSetUncaughtExceptionHandler { e in
            let text = "\(Date())\n\(e.name.rawValue): \(e.reason ?? "")\n"
                + e.callStackSymbols.prefix(40).joined(separator: "\n")
            try? text.write(to: CrashCatcher.fileURL, atomically: true, encoding: .utf8)
        }
        MXMetricManager.shared.add(MetricKitReceiver.shared)
    }

    /// Moves a crash saved by the last run into the error log
    @MainActor
    static func collectPrevious() {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: fileURL)
        ErrorLog.shared.recordCrash("The app crashed:\n" + text)
    }
}

final class MetricKitReceiver: NSObject, MXMetricManagerSubscriber {
    static let shared = MetricKitReceiver()

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for p in payloads {
            guard let crash = p.crashDiagnostics?.last else { continue }
            var lines = ["The app crashed (\(p.timeStampEnd.formatted(date: .abbreviated, time: .shortened)))."]
            if let r = crash.terminationReason { lines.append("Reason: \(r)") }
            if let t = crash.exceptionType { lines.append("Exception type: \(t)") }
            if let s = crash.signal { lines.append("Signal: \(s)") }
            let stack = String(decoding: crash.callStackTree.jsonRepresentation(), as: UTF8.self)
            lines.append(String(stack.prefix(3000)))
            let text = lines.joined(separator: "\n")
            Task { @MainActor in ErrorLog.shared.recordCrash(text) }
        }
    }
}
