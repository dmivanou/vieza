import Foundation
import UIKit

extension ExploreState {
    func runWithOptionalMetrics() async {
        guard metricsEnabled else { await load(); return }
        let previousIdleTimer = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = previousIdleTimer }
        let automatic = arguments.contains("-qa-camera-run")
        let smoke = arguments.contains("-qa-metrics-smoke")
        do {
            let recorder = try SceneMetrics(source: sceneSource, automaticCamera: automatic, smoke: smoke)
            metrics = recorder
            let frequency = smoke ? 0.2 : 1.0
            let sampling = Task { @MainActor in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(frequency))
                    if !Task.isCancelled { recorder.record("sample") }
                }
            }
            defer { sampling.cancel() }

            await load()
            do {
                guard catalogue != nil else { throw ContentFailure(code: "QA_CATALOGUE") }
                try await runMetricsProtocol(recorder, automatic: automatic, smoke: smoke)
                let reportSaved = recorder.finish()
                metricsStatus = reportSaved ? "Отчёт готов" : "Ошибка записи отчёта"
            } catch {
                if metrics != nil {
                    recorder.finish(error: error.localizedDescription)
                    metricsStatus = "Замер прерван"
                }
            }
            metrics = nil
        } catch {
            metricsStatus = "Отчёт недоступен"
        }
    }

    func abortMetrics(reason: String) {
        guard let recorder = metrics else { return }
        recorder.finish(error: reason)
        metrics = nil
        metricsStatus = "Замер прерван"
    }

    private func runMetricsProtocol(_ recorder: SceneMetrics, automatic: Bool, smoke: Bool) async throws {
        try await waitForMount(true)
        recorder.begin("warmup")
        metricsStatus = "Стабилизация"
        try await pause(smoke ? 0.4 : 30)

        recorder.begin("idle")
        metricsStatus = "Карта в покое"
        try await pause(smoke ? 0.6 : 60)

        recorder.begin("active")
        metricsStatus = automatic ? "Автоповорот" : "Вращайте карту и открывайте карточки"
        if automatic {
            try await playCamera(seconds: smoke ? 1.2 : 900)
        } else {
            try await pause(smoke ? 1.2 : 900)
        }

        for cycle in 1...(smoke ? 2 : 10) {
            recorder.begin("closing", cycle: cycle)
            metricsStatus = "Цикл \(cycle)"
            panel = nil
            closeScene()
            try await waitForMount(false)
            recorder.begin("closed", cycle: cycle)
            try await pause(smoke ? 0.4 : 15)
            recorder.record("closed_residual")
            recorder.begin("reopening", cycle: cycle)
            openScene()
            try await waitForMount(true)
            recorder.begin("reopened", cycle: cycle)
            try await pause(smoke ? 0.4 : 5)
        }
    }

    private func waitForMount(_ mounted: Bool) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 35
        while sceneMounted != mounted {
            try ensureMetricsAvailable()
            guard ProcessInfo.processInfo.systemUptime < deadline else {
                throw ContentFailure(code: "QA_SCENE_TIMEOUT")
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        try ensureMetricsAvailable()
    }

    private func pause(_ seconds: Double) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while true {
            try ensureMetricsAvailable()
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            if remaining <= 0 { return }
            try await Task.sleep(for: .seconds(min(remaining, 0.5)))
        }
    }

    private func ensureMetricsAvailable() throws {
        try Task.checkCancellation()
        guard metrics != nil else { throw CancellationError() }
        if let sceneError { throw ContentFailure(code: sceneError) }
    }

    private func playCamera(seconds: Double) async throws {
        let started = ProcessInfo.processInfo.systemUptime
        while true {
            try ensureMetricsAvailable()
            let elapsed = ProcessInfo.processInfo.systemUptime - started
            if elapsed >= seconds { break }
            let pass = elapsed / 60
            let position = pass.truncatingRemainder(dividingBy: 1) * 60
            // Rotate once per minute, approach on the second half-turn, then pause for 10 s.
            let angle = Float(min(position / 50, 1)) * 2 * .pi
            let proximity = max(0, 1 - abs(position - 30) / 20)
            let zoom = 550 - 200 * Float(proximity)
            if azimuth != angle { azimuth = angle }
            if distance != zoom { distance = zoom }
            try await Task.sleep(for: .milliseconds(33))
        }
        azimuth = 0
        distance = 550
    }
}
