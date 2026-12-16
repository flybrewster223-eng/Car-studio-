import AVFoundation
import SwiftUI

/// Full-resolution camera with a lock, so matched shots keep the same exposure and color.
final class Camera: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    @Published var denied = false
    @Published var locked = false
    @Published var wide = false
    @Published var taking = false
    @Published var errorText: String?

    private let output = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "camera.session")
    private var device: AVCaptureDevice?
    private var done: ((Data) -> Void)?
    var rotation: AVCaptureDevice.RotationCoordinator?

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            DispatchQueue.main.async { self.denied = !ok }
            guard ok else { return }
            self.queue.async {
                if self.session.outputs.isEmpty { self.configure(.builtInWideAngleCamera) }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() { queue.async { if self.session.isRunning { self.session.stopRunning() } } }

    private func configure(_ type: AVCaptureDevice.DeviceType) {
        guard let camera = AVCaptureDevice.default(type, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera) else {
            DispatchQueue.main.async { self.errorText = "This camera isn't available." }
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .photo
        session.inputs.forEach { session.removeInput($0) }
        if session.canAddInput(input) { session.addInput(input) }
        if session.outputs.isEmpty, session.canAddOutput(output) { session.addOutput(output) }
        output.maxPhotoQualityPrioritization = .quality
        if let largest = camera.activeFormat.supportedMaxPhotoDimensions.max(by: {
            Int($0.width) * Int($0.height) < Int($1.width) * Int($1.height)
        }) { output.maxPhotoDimensions = largest }
        session.commitConfiguration()
        device = camera
        DispatchQueue.main.async {
            self.locked = false
            self.rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        }
    }

    func toggleWide() {
        wide.toggle()
        let type: AVCaptureDevice.DeviceType = wide ? .builtInUltraWideCamera : .builtInWideAngleCamera
        queue.async { self.configure(type) }
    }

    func setLocked(_ on: Bool) {
        locked = on
        queue.async {
            guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }
            let focus: AVCaptureDevice.FocusMode = on ? .locked : .continuousAutoFocus
            let exposure: AVCaptureDevice.ExposureMode = on ? .locked : .continuousAutoExposure
            let balance: AVCaptureDevice.WhiteBalanceMode = on ? .locked : .continuousAutoWhiteBalance
            if d.isFocusModeSupported(focus) { d.focusMode = focus }
            if d.isExposureModeSupported(exposure) { d.exposureMode = exposure }
            if d.isWhiteBalanceModeSupported(balance) { d.whiteBalanceMode = balance }
            d.unlockForConfiguration()
        }
    }

    func take(_ completion: @escaping (Data) -> Void) {
        guard !taking else { return }
        taking = true
        done = completion
        let angle = rotation?.videoRotationAngleForHorizonLevelCapture
        queue.async {
            guard let connection = self.output.connection(with: .video), self.session.isRunning else {
                DispatchQueue.main.async { self.taking = false; self.errorText = "The camera isn't ready yet." }
                return
            }
            if let angle, connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
            let settings = self.output.availablePhotoCodecTypes.contains(.hevc)
                ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
                : AVCapturePhotoSettings()
            settings.maxPhotoDimensions = self.output.maxPhotoDimensions
            settings.photoQualityPrioritization = .quality
            self.output.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        DispatchQueue.main.async {
            self.taking = false
            if let data { self.done?(data) } else { self.errorText = error?.localizedDescription ?? "The photo didn't save." }
            self.done = nil
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let camera: Camera

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            let angle: CGFloat
            switch window?.windowScene?.interfaceOrientation {
            case .landscapeRight: angle = 0
            case .landscapeLeft: angle = 180
            case .portraitUpsideDown: angle = 270
            default: angle = 90
            }
            if let c = preview.connection, c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = camera.session
        view.preview.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) { view.setNeedsLayout() }
}
