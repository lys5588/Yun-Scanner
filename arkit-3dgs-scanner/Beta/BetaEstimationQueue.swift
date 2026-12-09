// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026. See LICENSE and NOTICE.
import SwiftUI
import Combine
import UIKit

/// App-owned serial jobs survive navigation. Cancellation drains RealityKit before the next job.
@MainActor
final class BetaEstimationQueue: ObservableObject {
    static let shared = BetaEstimationQueue()
    struct Job: Codable {
        var schemaVersion = 2
        var resumePolicy = "restart_estimation_preserve_original_capture"
        var enqueuedAt: Date = Date()
        enum CodingKeys: String, CodingKey { case schemaVersion, resumePolicy, enqueuedAt, state = "status", progress, error, estimationSeconds, removalRequested }
        var state: String = "queued"
        var progress: Double = 0
        var error: String?
        var estimationSeconds: Double?
        var removalRequested: Bool?
    }
    @Published private(set) var jobs: [URL: Job] = [:]
    private var pending: [URL] = []
    private var active: URL?
    private var task: Task<Void, Never>?
    private var backgroundObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var foreground = true
    @Published private(set) var backgroundStatus = L10n.text("尚未申请后台处理")
    private var lease: ContinuedProcessingLease?
    var orderedDirectories: [URL] {
        jobs.keys.filter { !["complete", "cancelled"].contains(jobs[$0]?.state ?? "") }.sorted {
            if $0 == $1 { return false }
            if $0 == active { return true }
            if $1 == active { return false }
            return (jobs[$0]?.enqueuedAt ?? .distantPast) < (jobs[$1]?.enqueuedAt ?? .distantPast)
        }
    }
    private func requestBackground() {
        guard lease == nil, foreground else { return }
        lease = ContinuedProcessingLease(title: L10n.text("摄影测量队列"), requiresGPU: true,
            onExpiration: { [weak self] in
                guard let self else { return }
                if let active = self.active { self.pause(active, reason: L10n.text("后台授权已结束，请返回 App 后重试。")) }
            }, onChange: { [weak self] in
                guard let self else { return }
                self.backgroundStatus = self.lease?.status ?? self.backgroundStatus
            })
        lease?.begin()
    }
    func restore(_ directories: [URL]) {
        for directory in directories {
            let url = directory.standardizedFileURL
            guard jobs[url] == nil,
                  let data = try? Data(contentsOf: url.appendingPathComponent("camera-job.json")),
                  var job = Self.decodeJob(data) else { continue }
            if job.removalRequested == true { job.state = "cancelled" }
            if ["running", "stopping"].contains(job.state) {
                job.state = "paused"
                job.error = L10n.text("上次计算已中断，重新启动将从头估计。")
            }
            jobs[url] = job
            if job.state == "queued" { pending.append(url) }
            persist(url)
        }
        pending.sort { (jobs[$0]?.enqueuedAt ?? .distantPast) < (jobs[$1]?.enqueuedAt ?? .distantPast) }
        startNext()
    }
    private static func decodeJob(_ data: Data) -> Job? {
        if let job = try? JSONDecoder().decode(Job.self, from: data) { return job }
        guard let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              value["schemaVersion"] as? Int == 1, let status = value["status"] as? String else { return nil }
        return Job(state: status, progress: value["progress"] as? Double ?? 0)
    }
    private init() {
        backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                self.foreground = false
                if self.lease?.isGranted != true, let active = self.active { self.pause(active, reason: L10n.text("未获后台 GPU 授权，任务已暂停；返回 App 后可重试。")) }
            }
        }
        foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in self.foreground = true; self.startNext() }
        }
    }
    func job(_ directory: URL) -> Job? { jobs[directory.standardizedFileURL] }
    func busy(_ directory: URL) -> Bool {
        guard let state = job(directory)?.state else { return false }
        return ["queued", "running", "stopping"].contains(state)
    }
    func enqueue(_ directory: URL) {
        let url = directory.standardizedFileURL
        guard !busy(url) else { return }
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent("poses.jsonl").path) else { return }
        jobs[url] = Job()
        pending.append(url)
        persist(url)
        startNext()
    }
    func pause(_ directory: URL, reason: String? = nil) {
        let url = directory.standardizedFileURL
        guard busy(url) else { return }
        pending.removeAll { $0 == url }
        jobs[url]?.error = reason
        jobs[url]?.state = active == url ? "stopping" : "paused"
        persist(url)
        if active == url { task?.cancel() }
    }
    /// Keep a durable cancellation record, but never delete the scene or its results.
    func cancel(_ directory: URL) {
        let url = directory.standardizedFileURL
        guard jobs[url] != nil else { return }
        jobs[url]?.removalRequested = true
        if active == url {
            pause(url)
        } else {
            pending.removeAll { $0 == url }
            jobs[url]?.state = "cancelled"
            persist(url)
            NotificationCenter.default.post(name: .betaLibraryChanged, object: nil)
        }
    }
    private func persist(_ url: URL) {
        guard let job = jobs[url] else { return }
        do { try JSONEncoder().encode(job).write(to: url.appendingPathComponent("camera-job.json"), options: .atomic) }
        catch { jobs[url]?.error = error.localizedDescription }
    }
    private func startNext() {
        guard foreground || lease?.isGranted == true, active == nil, !pending.isEmpty else { return }
        requestBackground()
        let url = pending.removeFirst()
        active = url; jobs[url]?.state = "running"; persist(url)
        task = Task {
            do {
                let report = try await CapturePhotogrammetry.run(directory: url) { value in
                    Task { @MainActor in
                        guard self.active == url, self.jobs[url]?.state == "running" else { return }
                        self.jobs[url]?.progress = value
                        self.lease?.report(fraction: value, subtitle: url.lastPathComponent)
                    }
                }
                jobs[url]?.state = Task.isCancelled ? "paused" : (report.status == "estimated_aligned" ? "complete" : "failed")
                if !Task.isCancelled {
                    jobs[url]?.error = report.reason
                    if report.seconds.isFinite && report.seconds >= 0 { jobs[url]?.estimationSeconds = report.seconds }
                }
            } catch is CancellationError {
                jobs[url]?.state = "paused"
                if jobs[url]?.error == nil && !Task.isCancelled {
                    jobs[url]?.error = L10n.text("估计被系统或资源保护中断，请稍后重新启动。")
                }
            }
            catch { jobs[url]?.state = Task.isCancelled ? "paused" : "failed"; jobs[url]?.error = error.localizedDescription }
            if jobs[url]?.removalRequested == true { jobs[url]?.state = "cancelled" }
            if jobs[url]?.state == "complete" { jobs[url]?.progress = 1 }
            persist(url)
            active = nil; task = nil
            // Each estimation owns its grant. A queued job starts in the foreground,
            // or under the existing grant while the app remains in the background.
            if pending.isEmpty || foreground || lease?.isGranted != true {
                lease?.finish(success: jobs[url]?.state == "complete")
                lease = nil
            }
            NotificationCenter.default.post(name: .betaLibraryChanged, object: nil)
            startNext()
        }
    }
}
