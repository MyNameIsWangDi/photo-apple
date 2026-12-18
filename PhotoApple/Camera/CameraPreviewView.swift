@preconcurrency import AVFoundation
import SwiftUI
import UIKit

/// 保存预览层引用，供 SwiftUI 手势把屏幕坐标换算为设备对焦坐标。
final class CameraPreviewStore {
    weak var layer: AVCaptureVideoPreviewLayer?
}

final class CameraPreviewUIView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    var store: CameraPreviewStore? = nil

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        store?.layer = view.previewLayer
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        store?.layer = uiView.previewLayer
    }
}