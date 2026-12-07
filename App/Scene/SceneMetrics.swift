import Darwin
import Foundation
import os

@MainActor final class SceneMetrics {
    private struct Row: Encodable {
        let schema: Int
        let runID: UUID
        let timestamp: String
        let elapsedSeconds: Double
        let appVersion: String
        let buildNumber: String
        let scene: String
        let cameraMode: String
        let timing: String
        let os: String
        let event: String
        let phase: String
        let cycle: Int?
        let thermalState: Int
        let physicalFootprintBytes: UInt64?
        let sampledPeakBytes: UInt64?
        let footprintReadError: Int32?
        let detail: String?
    }

    private let handle: FileHandle
    private let runID = UUID()
    private let startedAt = ProcessInfo.processInfo.systemUptime
    private let formatter = ISO8601DateFormatter()
    private let encoder = JSONEncoder()
    private let source: SceneSource
    private let automaticCamera: Bool
    private let smoke: Bool
    private let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    private let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
    private let osVersion = ProcessInfo.processInfo.operatingSystemVersionString

    private(set) var phase = "startup"
    private var cycle: Int?
    private var peak: UInt64?
    private var finished = false
    private var writeFailed = false
    private let logger = Logger(subsystem: "by.dima.vieza", category: "QAMetrics")

    init(source: SceneSource, automaticCamera: Bool, smoke: Bool) throws {
        self.source = source
        self.automaticCamera = automaticCamera
        self.smoke = smoke
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let directory = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
        let url = directory.appendingPathComponent("vieza-metrics-\(source.rawValue).jsonl")
        try Data().write(to: url, options: .atomic)
        handle = try FileHandle(forWritingTo: url)
        record("run_started")
    }

    func begin(_ phase: String, cycle: Int? = nil) {
        self.phase = phase
        self.cycle = cycle
        record("phase_started")
    }

    func record(_ event: String, detail: String? = nil) {
        guard !finished else { return }
        let reading = Self.footprint()
        if let bytes = reading.bytes { peak = max(peak ?? 0, bytes) }
        let row = Row(
            schema: 1, runID: runID, timestamp: formatter.string(from: Date()),
            elapsedSeconds: ProcessInfo.processInfo.systemUptime - startedAt,
            appVersion: appVersion, buildNumber: buildNumber, scene: source.rawValue,
            cameraMode: automaticCamera ? "automatic" : "manual", timing: smoke ? "smoke" : "full",
            os: osVersion, event: event, phase: phase, cycle: cycle,
            thermalState: ProcessInfo.processInfo.thermalState.rawValue,
            physicalFootprintBytes: reading.bytes, sampledPeakBytes: peak,
            footprintReadError: reading.error, detail: detail
        )
        do {
            var bytes = try encoder.encode(row)
            bytes.append(0x0a)
            try handle.write(contentsOf: bytes)
        } catch {
            writeFailed = true
            logger.error("Could not write QA metrics: \(error.localizedDescription, privacy: .public)")
        }
    }

    @discardableResult
    func finish(error: String? = nil) -> Bool {
        guard !finished else { return !writeFailed }
        let failure = error ?? (writeFailed ? "REPORT_WRITE_FAILED" : nil)
        record(failure == nil ? "run_completed" : "run_aborted", detail: failure)
        finished = true
        do {
            try handle.synchronize()
            try handle.close()
        } catch {
            writeFailed = true
            logger.error("Could not close QA metrics: \(error.localizedDescription, privacy: .public)")
        }
        return !writeFailed
    }

    private static func footprint() -> (bytes: UInt64?, error: Int32?) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let capacity = Int(count)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (nil, result) }
        return (info.phys_footprint, nil)
    }
}
