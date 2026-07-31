import Foundation
import MetricKit
import os

/// Receives Apple MetricKit diagnostic payloads (crashes, hangs) and stores a
/// short local summary in Diagnostics — never uploaded automatically.
final class MetricKitSubscriber: NSObject, MXMetricManagerSubscriber {

    static let shared = MetricKitSubscriber()

    private let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "Minamise",
        category: "MetricKit"
    )

    func start() {
        MXMetricManager.shared.add(self)
        Diagnostics.info("MetricKit subscriber started", category: .app)
    }

    func stop() {
        MXMetricManager.shared.remove(self)
    }

    // MARK: - MXMetricManagerSubscriber

    func didReceive(_ payloads: [MXMetricPayload]) {
        for _ in payloads {
            Diagnostics.info("MetricKit daily metrics received", category: .app)
            logger.info("MetricKit metrics received")
        }
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            if let crashes = payload.crashDiagnostics {
                for crash in crashes {
                    var meta: [String: String] = [:]
                    if let signal = crash.signal {
                        meta["signal"] = "\(signal)"
                    }
                    if let exceptionType = crash.exceptionType {
                        meta["exceptionType"] = "\(exceptionType)"
                    }
                    if let exceptionCode = crash.exceptionCode {
                        meta["exceptionCode"] = "\(exceptionCode)"
                    }
                    if let reason = crash.terminationReason, !reason.isEmpty {
                        meta["terminationReason"] = reason
                    }
                    Diagnostics.error("Crash diagnostic", category: .app, metadata: meta)
                }
            }

            if let hangs = payload.hangDiagnostics {
                for hang in hangs {
                    Diagnostics.warning(
                        "Hang diagnostic",
                        category: .app,
                        metadata: ["duration": "\(hang.hangDuration)"]
                    )
                }
            }

            if let disks = payload.diskWriteExceptionDiagnostics {
                for d in disks {
                    Diagnostics.warning(
                        "Disk write exception",
                        category: .app,
                        metadata: ["writesCaused": "\(d.totalWritesCaused)"]
                    )
                }
            }

            if let cpu = payload.cpuExceptionDiagnostics {
                for c in cpu {
                    Diagnostics.warning(
                        "CPU exception",
                        category: .app,
                        metadata: [
                            "totalCPUTime": "\(c.totalCPUTime)",
                            "totalSampledTime": "\(c.totalSampledTime)",
                        ]
                    )
                }
            }

            logger.error("MetricKit diagnostic payload received")
        }
    }
}
