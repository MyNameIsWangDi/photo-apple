@preconcurrency import Photos
import CoreImage
import Foundation

nonisolated enum LivePhotoExporterError: LocalizedError {
    case missingResources
    case copyFailed
    case invalidEditingInput
    case renderFailed

    var errorDescription: String? {
        switch self {
        case .missingResources: return "找不到实况照片的图片或视频资源"
        case .copyFailed: return "无法创建实况照片副本"
        case .invalidEditingInput: return "无法读取实况照片编辑数据"
        case .renderFailed: return "实况照片渲染失败"
        }
    }
}

/// 跨并发边界传递 PhotoKit 对象的轻量包装。
nonisolated final class EditingInputBox: @unchecked Sendable {
    let input: PHContentEditingInput?
    init(_ input: PHContentEditingInput?) { self.input = input }
}

nonisolated final class EditingOutputBox: @unchecked Sendable {
    let output: PHContentEditingOutput
    init(_ output: PHContentEditingOutput) { self.output = output }
}

nonisolated final class CreatedAssetBox: @unchecked Sendable {
    var localIdentifier: String?
}

/// 实况照片导出：先复制一份原始实况资源，再用 PHLivePhotoEditingContext 把配方同步渲染到静帧与动态视频，
/// 最后以非破坏方式写回副本，原实况保持不变。
nonisolated enum LivePhotoExporter {
    static func exportCopy(of asset: PHAsset, recipe: EditRecipe, face: FaceGeometry?) async throws {
        let assetBox = PhotoAssetBox(asset: asset)
        let resources = PHAssetResource.assetResources(for: assetBox.asset)
        guard let photoResource = resources.first(where: { $0.type == .photo }),
              let videoResource = resources.first(where: { $0.type == .pairedVideo }) else {
            throw LivePhotoExporterError.missingResources
        }

        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("photoapple-live-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDirectory) }

        let photoURL = tempDirectory.appendingPathComponent("still-\(uniqueName(for: photoResource))")
        let videoURL = tempDirectory.appendingPathComponent("motion-\(uniqueName(for: videoResource))")
        try await write(resource: photoResource, to: photoURL)
        try await write(resource: videoResource, to: videoURL)

        let created = CreatedAssetBox()
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let photoOptions = PHAssetResourceCreationOptions()
            photoOptions.shouldMoveFile = true
            request.addResource(with: .photo, fileURL: photoURL, options: photoOptions)
            let videoOptions = PHAssetResourceCreationOptions()
            videoOptions.shouldMoveFile = true
            request.addResource(with: .pairedVideo, fileURL: videoURL, options: videoOptions)
            created.localIdentifier = request.placeholderForCreatedAsset?.localIdentifier
        }

        guard let identifier = created.localIdentifier,
              let copyAsset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            throw LivePhotoExporterError.copyFailed
        }

        do {
            guard let input = await editingInput(for: copyAsset),
                  input.mediaSubtypes.contains(.photoLive),
                  let context = PHLivePhotoEditingContext(livePhotoEditingInput: input) else {
                throw LivePhotoExporterError.invalidEditingInput
            }

            // 逐帧应用调色/滤镜/人像；关闭随机颗粒、裁剪与水印，确保动态画面稳定且画幅一致。
            context.frameProcessor = { frame, _ in
                recipe.applyingLiveFrame(to: frame.image, face: face)
            }

            let output = PHContentEditingOutput(contentEditingInput: input)
            try await context.saveLivePhoto(to: output)

            let outputBox = EditingOutputBox(output)
            let copyBox = PhotoAssetBox(asset: copyAsset)
            try await PHPhotoLibrary.shared().performChanges {
                let change = PHAssetChangeRequest(for: copyBox.asset)
                change.contentEditingOutput = outputBox.output
            }
        } catch {
            await deleteAsset(copyAsset)
            throw error
        }
    }

    private static func uniqueName(for resource: PHAssetResource) -> String {
        let raw = resource.originalFilename.isEmpty ? "resource" : resource.originalFilename
        let sanitized = raw.replacingOccurrences(of: "/", with: "-")
        return sanitized.isEmpty ? "resource" : sanitized
    }

    private static func write(resource: PHAssetResource, to url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: nil) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private static func editingInput(for asset: PHAsset) async -> PHContentEditingInput? {
        let box = PhotoAssetBox(asset: asset)
        let result: EditingInputBox = await withCheckedContinuation { continuation in
            let options = PHContentEditingInputRequestOptions()
            options.isNetworkAccessAllowed = true
            box.asset.requestContentEditingInput(with: options) { input, _ in
                continuation.resume(returning: EditingInputBox(input))
            }
        }
        return result.input
    }

    private static func deleteAsset(_ asset: PHAsset) async {
        let box = PhotoAssetBox(asset: asset)
        try? await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets([box.asset] as NSArray)
        }
    }
}