// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026. See LICENSE and NOTICE.
// Host-only lifecycle harness: fake estimator, production queue implementation.
import Foundation
import Combine
class UIApplication {
 static let didEnterBackgroundNotification = Notification.Name("background")
 static let didBecomeActiveNotification = Notification.Name("foreground")
}
enum L10n { static func text(_ key: String) -> String { key } }
@MainActor final class ContinuedProcessingLease {
 static var grant = false
 var isGranted = false
 var status = "test"
 init(title: String, requiresGPU: Bool, onExpiration: @escaping () -> Void, onChange: @escaping () -> Void) {}
 func begin() { isGranted = Self.grant }
 func report(fraction: Double, subtitle: String) {}
 func finish(success: Bool) { isGranted = false }
}
extension Notification.Name { static let betaLibraryChanged = Notification.Name("library") }
enum CapturePhotogrammetry {
 struct Report { var status = "estimated_aligned"; var reason: String?; var seconds = 0.15 }
 static func run(directory: URL, progress: @Sendable @escaping (Double)->Void) async throws -> Report {
  for i in 0..<15 { try await Task.sleep(nanoseconds: 10_000_000); progress(Double(i)/15) }
  return Report()
 }
}
@main struct Test {
 @MainActor static func main() async throws {
  let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  let a=root.appendingPathComponent("a"),b=root.appendingPathComponent("b")
  for url in [a,b] { try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true); try Data().write(to:url.appendingPathComponent("poses.jsonl")) }
  let q=BetaEstimationQueue.shared
  q.enqueue(a);q.enqueue(a);q.enqueue(b)
  precondition(q.job(a)?.state == "running" && q.job(b)?.state == "queued")
  q.pause(a)
  try await Task.sleep(nanoseconds:60_000_000)
  precondition(q.job(a)?.state == "paused" && q.job(b)?.state == "running")
  try await Task.sleep(nanoseconds:220_000_000)
  precondition(q.job(b)?.state == "complete")
  precondition(q.job(b)?.estimationSeconds == 0.15)
  let saved = try JSONDecoder().decode(BetaEstimationQueue.Job.self, from: Data(contentsOf:b.appendingPathComponent("camera-job.json")))
  precondition(saved.estimationSeconds == 0.15)
  q.enqueue(a)
  precondition(q.job(a)?.estimationSeconds == nil)
  NotificationCenter.default.post(name:UIApplication.didEnterBackgroundNotification,object:nil)
  try await Task.sleep(nanoseconds:60_000_000)
  precondition(q.job(a)?.state == "paused")
  q.enqueue(b)
  precondition(q.job(b)?.state == "queued")
  NotificationCenter.default.post(name:UIApplication.didBecomeActiveNotification,object:nil)
  try await Task.sleep(nanoseconds:220_000_000)
  precondition(q.job(b)?.state == "complete")
  ContinuedProcessingLease.grant = true
  q.enqueue(a); q.enqueue(b)
  NotificationCenter.default.post(name:UIApplication.didEnterBackgroundNotification,object:nil)
  try await Task.sleep(nanoseconds:80_000_000)
  precondition(q.job(a)?.state == "running" && q.job(b)?.state == "queued")
  try await Task.sleep(nanoseconds:350_000_000)
  precondition(q.job(a)?.state == "complete" && q.job(b)?.state == "complete")
  let c=root.appendingPathComponent("c")
  try FileManager.default.createDirectory(at:c,withIntermediateDirectories:true)
  try Data().write(to:c.appendingPathComponent("poses.jsonl"))
  try JSONEncoder().encode(BetaEstimationQueue.Job(state: "running")).write(to:c.appendingPathComponent("camera-job.json"))
  q.restore([c])
  precondition(q.job(c)?.state == "paused")
  let d=root.appendingPathComponent("d")
  try FileManager.default.createDirectory(at:d,withIntermediateDirectories:true)
  let legacy: [String: Any] = ["schemaVersion":1,"status":"queued","progress":0.0]
  try JSONSerialization.data(withJSONObject:legacy).write(to:d.appendingPathComponent("camera-job.json"))
  try Data().write(to:d.appendingPathComponent("poses.jsonl"))
  q.restore([d])
  precondition(q.job(d)?.state == "queued")
  NotificationCenter.default.post(name:UIApplication.didBecomeActiveNotification,object:nil)
  try await Task.sleep(nanoseconds:220_000_000)
  precondition(q.job(d)?.state == "complete")
  precondition(!q.orderedDirectories.contains(d))
  q.cancel(c)
  precondition(q.job(c)?.state == "cancelled" && !q.orderedDirectories.contains(c))
  precondition(FileManager.default.fileExists(atPath:c.appendingPathComponent("poses.jsonl").path))
  q.enqueue(a); q.enqueue(b)
  q.cancel(a)
  precondition(q.job(a)?.state == "stopping" && q.job(b)?.state == "queued")
  try await Task.sleep(nanoseconds:60_000_000)
  precondition(q.job(a)?.state == "cancelled" && q.job(b)?.state == "running")
  q.enqueue(c); q.cancel(c)
  precondition(q.job(c)?.state == "cancelled")
  try await Task.sleep(nanoseconds:220_000_000)
  precondition(q.job(b)?.state == "complete" && !q.orderedDirectories.contains(b))
  let cancelled = try JSONDecoder().decode(BetaEstimationQueue.Job.self, from: Data(contentsOf:a.appendingPathComponent("camera-job.json")))
  precondition(cancelled.state == "cancelled" && cancelled.removalRequested == true)
  let e=root.appendingPathComponent("e")
  try FileManager.default.createDirectory(at:e,withIntermediateDirectories:true)
  try JSONEncoder().encode(BetaEstimationQueue.Job(state: "stopping", removalRequested: true)).write(to:e.appendingPathComponent("camera-job.json"))
  q.restore([e])
  precondition(q.job(e)?.state == "cancelled" && !q.orderedDirectories.contains(e))
  print("PASS: completed hidden, paused/queued/running cancellation and crash recovery; duration persistence and retry reset; legacy queued recovery; granted background drains queue, interrupted job restored paused; serial queue, duplicate rejection, pause/drain, restart, background stop, foreground queue continuation")
 }
}
