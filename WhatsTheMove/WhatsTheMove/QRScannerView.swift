//
//  QRScannerView.swift
//  WhatsTheMove
//

import AVFoundation
import SwiftUI

struct QRScannerView: UIViewRepresentable {
    let onScan: (String) -> Void
    let onPermissionDenied: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            context.coordinator.setup(in: view)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { context.coordinator.setup(in: view) }
                    else { onPermissionDenied() }
                }
            }
        default:
            DispatchQueue.main.async { onPermissionDenied() }
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let onScan: (String) -> Void
        private var session: AVCaptureSession?

        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func setup(in view: UIView) {
            let session = AVCaptureSession()
            self.session = session
            guard let device = AVCaptureDevice.default(for: .video),
                  let input = try? AVCaptureDeviceInput(device: device),
                  session.canAddInput(input) else { return }
            session.addInput(input)
            let output = AVCaptureMetadataOutput()
            guard session.canAddOutput(output) else { return }
            session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
            let preview = AVCaptureVideoPreviewLayer(session: session)
            preview.videoGravity = .resizeAspectFill
            DispatchQueue.main.async {
                preview.frame = view.bounds
                view.layer.addSublayer(preview)
            }
            DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        }

        func metadataOutput(_ output: AVCaptureMetadataOutput,
                            didOutput objects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            guard let obj = objects.first as? AVMetadataMachineReadableCodeObject,
                  let str = obj.stringValue else { return }
            session?.stopRunning()
            onScan(str)
        }
    }
}
