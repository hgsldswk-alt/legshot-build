@preconcurrency import AVFoundation
import SwiftUI
import UIKit

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "legshot.camera")
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private var input: AVCaptureDeviceInput?
    private var lens: Bool?
    private var lastAnalysis: CFAbsoluteTime = 0
    private var pendingPhoto: (id: Int64, handler: @MainActor (UIImage?) -> Void)?
    var onFrame: (@Sendable (CVPixelBuffer) -> Void)?
    var onFieldOfView: (@Sendable (Double) -> Void)?

    static let hasUltraWide = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) != nil

    static func allowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }

    func start(ultraWide: Bool, restart: Bool = false, completion: (@MainActor (Bool) -> Void)? = nil) {
        queue.async {
            if restart {
                self.pendingPhoto = nil
                if self.session.isRunning { self.session.stopRunning() }
            }
            if restart || self.lens != ultraWide { self.configure(ultraWide: ultraWide) }
            if !self.session.isRunning { self.session.startRunning() }
            if let completion {
                let ready = self.session.isRunning && !self.session.isInterrupted && self.input != nil
                DispatchQueue.main.async { completion(ready) }
            }
        }
    }

    func stop() {
        queue.async {
            self.pendingPhoto = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure(ultraWide: Bool) {
        session.beginConfiguration()
        session.sessionPreset = .photo
        let old = input
        if let old { session.removeInput(old) }
        let type: AVCaptureDevice.DeviceType = ultraWide ? .builtInUltraWideCamera : .builtInWideAngleCamera
        let device = AVCaptureDevice.default(type, for: .video, position: .back) ?? AVCaptureDevice.default(for: .video)
        if let device, let new = try? AVCaptureDeviceInput(device: device), session.canAddInput(new) {
            session.addInput(new)
            input = new
            lens = ultraWide
        } else if let old, session.canAddInput(old) {
            session.addInput(old)
        } else {
            input = nil
        }
        if !session.outputs.contains(photoOutput), session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        if !session.outputs.contains(videoOutput), session.canAddOutput(videoOutput) {
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            videoOutput.setSampleBufferDelegate(self, queue: queue)
            session.addOutput(videoOutput)
        }
        let outputs: [AVCaptureOutput] = [videoOutput, photoOutput]
        for output in outputs {
            if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
        session.commitConfiguration()
        if let device = input?.device {
            let format = device.activeFormat
            let degrees = device.isGeometricDistortionCorrectionEnabled
                ? format.geometricDistortionCorrectedVideoFieldOfView : format.videoFieldOfView
            if degrees > 0 { onFieldOfView?(Double(degrees)) }
        }
    }

    func capture(_ handler: @escaping @MainActor (UIImage?) -> Void) {
        queue.async {
            let link = self.photoOutput.connection(with: .video)
            guard self.session.isRunning, !self.session.isInterrupted, self.pendingPhoto == nil,
                  link?.isEnabled == true, link?.isActive == true else {
                DispatchQueue.main.async { handler(nil) }
                return
            }
            let settings = AVCapturePhotoSettings()
            self.pendingPhoto = (settings.uniqueID, handler)
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastAnalysis > 0.16, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = now
        onFrame?(buffer)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = error == nil ? photo.fileDataRepresentation().flatMap { UIImage(data: $0) } : nil
        finishCapture(id: photo.resolvedSettings.uniqueID, image: image)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        finishCapture(id: resolvedSettings.uniqueID, image: nil)
    }

    private func finishCapture(id: Int64, image: UIImage?) {
        queue.async {
            guard let pending = self.pendingPhoto, pending.id == id else { return }
            self.pendingPhoto = nil
            DispatchQueue.main.async { pending.handler(image) }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Layered: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> Layered {
        let view = Layered()
        view.preview.session = session
        view.preview.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: Layered, context: Context) {
        if let connection = view.preview.connection, connection.isVideoRotationAngleSupported(90) {
            connection.videoRotationAngle = 90
        }
    }
}
