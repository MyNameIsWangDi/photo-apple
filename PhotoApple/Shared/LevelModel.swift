@preconcurrency import CoreMotion
import Observation

/// 通过重力向量计算手机横滚角度，驱动相机水平仪。
@Observable
final class LevelModel {
    var rollAngle: Double?

    private let motionManager = CMMotionManager()

    func start() {
        guard motionManager.isDeviceMotionAvailable, !motionManager.isDeviceMotionActive else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let motion else { return }
            let gravity = motion.gravity
            let angle = atan2(gravity.x, -gravity.y)
            Task { @MainActor [weak self] in
                self?.rollAngle = angle
            }
        }
    }

    func stop() {
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        rollAngle = nil
    }
}