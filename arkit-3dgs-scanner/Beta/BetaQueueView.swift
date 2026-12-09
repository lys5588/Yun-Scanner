// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026. See LICENSE and NOTICE.
import SwiftUI

struct BetaQueueButton: View {
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: { Image(systemName: "list.bullet.clipboard") }
            .accessibilityLabel(L10n.text("摄影测量队列"))
            .accessibilityIdentifier("betaEstimationQueue")
            .sheet(isPresented: $showing) { BetaQueueView() }
    }
}

struct BetaQueueView: View {
    @ObservedObject private var queue = BetaEstimationQueue.shared
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(queue.backgroundStatus).font(.caption)
                    Text(L10n.text("任务按顺序计算；暂停后重新启动会从头估计，原始数据保留。"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if queue.orderedDirectories.isEmpty { Text(L10n.text("暂无摄影测量任务")) }
                ForEach(queue.orderedDirectories, id: \.self) { directory in
                    if let job = queue.job(directory) {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(SceneInfo.read(in: directory)?.name ?? directory.lastPathComponent).font(.headline)
                                Text(BetaQueueView.status(job.state)).font(.caption)
                                ProgressView(value: job.progress)
                                if let error = job.error { Text(error).font(.caption).foregroundStyle(.orange) }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 0) {
                                Button {
                                    if queue.busy(directory) { queue.pause(directory) }
                                    else { queue.enqueue(directory) }
                                } label: {
                                    Image(systemName: queue.busy(directory) ? "pause.fill" : "play.fill")
                                        .frame(width: 44, height: 44)
                                }
                                .accessibilityLabel(queue.busy(directory) ? L10n.text("暂停测量") : L10n.text("启动测量"))
                                .accessibilityIdentifier("betaQueueToggle_" + directory.lastPathComponent)
                                .disabled(job.state == "stopping")
                                Button { queue.cancel(directory) } label: {
                                    Image(systemName: "xmark").frame(width: 44, height: 44)
                                }
                                .accessibilityLabel(L10n.text("取消摄影测量任务"))
                                .accessibilityIdentifier("betaQueueCancel_" + directory.lastPathComponent)
                                .disabled(job.removalRequested == true)
                            }.buttonStyle(.borderless)
                        }.padding(.vertical, 4)
                    }
                }
            }.navigationTitle(L10n.text("摄影测量队列"))
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("完成")) { dismiss() } } }
        }
    }
    static func status(_ state: String) -> String {
        switch state {
        case "queued": L10n.text("等待计算")
        case "running": L10n.text("正在计算")
        case "stopping": L10n.text("正在停止")
        case "paused": L10n.text("已暂停")
        case "complete": L10n.text("已完成")
        case "cancelled": L10n.text("已取消")
        default: L10n.text("计算失败")
        }
    }
}

struct BetaSceneResults: View {
    let entry: ScanEntry
    @ObservedObject private var queue = BetaEstimationQueue.shared
    @State private var hasARKit = false
    @State private var hasPhotogrammetry = false
    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            Label(hasARKit ? L10n.text("ARKit：有结果") : L10n.text("ARKit：无结果"),
                  systemImage: hasARKit ? "checkmark.circle.fill" : "minus.circle")
            if let job = queue.job(entry.directory), job.state != "complete" {
                Text(L10n.text("摄影测量") + "：" + BetaQueueView.status(job.state))
            } else {
                Label(hasPhotogrammetry ? L10n.text("摄影测量：有结果") : L10n.text("摄影测量：无结果"),
                      systemImage: hasPhotogrammetry ? "checkmark.circle.fill" : "minus.circle")
            }
        }.font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)
            .task { refresh() }
            .onChange(of: queue.job(entry.directory)?.state) { _, _ in refresh() }
    }
    private func refresh() {
        let url = entry.directory.appendingPathComponent("poses.jsonl")
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        hasARKit = !entry.isVideoImport && size > 0
        hasPhotogrammetry = entry.isVideoImport ? size > 0 : CapturePhotogrammetry.readReport(in: entry.directory)?.status == "estimated_aligned"
    }
}
