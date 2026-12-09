// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026. See LICENSE and NOTICE.
import AVFoundation
import Foundation

nonisolated enum BetaVideoExport {
    private struct SegmentList: Decodable {
        struct Stream: Decodable { let videoSegments: [String]? }
        let streamCapture: Stream?
    }
    private struct ImportedSource: Decodable { let originalFile: String }

    static func stage(from directory: URL, to mirror: URL) async throws {
        let fm = FileManager.default
        let original = directory.appendingPathComponent("original-video.json")
        let extensions = ["mov", "mp4", "m4v"]
        let names: [String]
        if fm.fileExists(atPath: original.path) {
            names = [try JSONDecoder().decode(ImportedSource.self, from: Data(contentsOf: original)).originalFile]
        } else if let metadata = CaptureMetadata.data(in: directory),
                  let segments = try JSONDecoder().decode(SegmentList.self, from: metadata).streamCapture?.videoSegments,
                  !segments.isEmpty {
            names = segments
        } else {
            // Legacy scans without a segment manifest. Recorder names sort in recording order.
            let files = try fm.contentsOfDirectory(atPath: directory.path).filter {
                extensions.contains(($0 as NSString).pathExtension.lowercased())
            }
            let capture = files.filter { $0 == "color.mov" || $0.range(of: #"^color-[0-9]+\.mov$"#, options: .regularExpression) != nil }
            if !capture.isEmpty {
                names = capture.sorted {
                    if $0 == "color.mov" { return $1 != "color.mov" }
                    if $1 == "color.mov" { return false }
                    return $0.localizedStandardCompare($1) == .orderedAscending
                }
            } else {
                guard files.count == 1 else { throw invalidVideo }
                names = files
            }
        }
        guard Set(names).count == names.count else { throw invalidVideo }
        for (index, name) in names.enumerated() {
            try Task.checkCancellation()
            guard name == (name as NSString).lastPathComponent, extensions.contains((name as NSString).pathExtension.lowercased()) else { throw invalidVideo }
            let source = directory.appendingPathComponent(name)
            let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink != true else { throw invalidVideo }
            let stem = names.count == 1 ? "original-video" : String(format: "original-video-%04d", index + 1)
            var destination = mirror.appendingPathComponent(stem + ".mp4")
            // An original archive may already contain a user-named imported video.
            var suffix = 2
            while fm.fileExists(atPath: destination.path) {
                destination = mirror.appendingPathComponent("\(stem)-\(suffix).mp4")
                suffix += 1
            }
            let asset = AVURLAsset(url: source)
            guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else { throw invalidVideo }
            let preset = await AVAssetExportSession.compatibility(ofExportPreset: AVAssetExportPresetPassthrough,
                with: asset, outputFileType: .mp4) ? AVAssetExportPresetPassthrough : AVAssetExportPresetHighestQuality
            guard let session = AVAssetExportSession(asset: asset, presetName: preset),
                  session.supportedFileTypes.contains(.mp4) else { throw invalidVideo }
            try await session.export(to: destination, as: .mp4)
        }
    }

    private static var invalidVideo: NSError {
        NSError(domain: "BetaVideoExport", code: 1, userInfo: [NSLocalizedDescriptionKey: L10n.text("无法读取或转换场景原始视频。")])
    }
}
