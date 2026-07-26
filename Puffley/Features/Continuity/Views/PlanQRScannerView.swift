import AVFoundation
import SwiftUI
import UIKit

/// The camera half of plan import: point it at the clinician's screen, read the QR,
/// hand the string to the same importer the paste path uses.
///
/// **This path cannot run on the simulator** — there is no camera — which is why the
/// paste path in `ImportPlanView` is the primary one and this is offered alongside
/// it. `PlanQRScannerView.isAvailable` is what the import screen asks before showing
/// the button, so the simulator gets an explanation rather than a black rectangle.
///
/// Nothing is decoded here. The scanner's only job is to turn a rectangle of pixels
/// into a string; every validation, and the decision to store anything at all, stays
/// in `ContinuityPlanImporter`.
struct PlanQRScannerView: UIViewControllerRepresentable {
    /// Called with the raw scanned string, on the main actor, once. The presenting
    /// view dismisses; the scanner never fires twice for one plan.
    let onScan: (String) -> Void

    static var isAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
    }

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.onScan = onScan
        return controller
    }

    func updateUIViewController(_ controller: ScannerViewController, context: Context) {
        controller.onScan = onScan
    }
}

/// Owns the capture session. A `UIViewController` rather than a `UIView` so the
/// preview layer can be resized in `viewDidLayoutSubviews` without a second
/// observer.
final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onScan: ((String) -> Void)?

    private let session = SessionBox()
    private var preview: AVCaptureVideoPreviewLayer?
    /// One scan per presentation. A QR in frame produces a callback every frame, and
    /// importing the same plan forty times a second is not what "replaces rather than
    /// duplicates" is for.
    private var hasScanned = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard granted else { return }
            Task { @MainActor in self?.configure() }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        session.stop()
    }

    private func configure() {
        guard preview == nil,
              let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return }

        let capture = session.session
        guard capture.canAddInput(input) else { return }
        capture.addInput(input)

        let output = AVCaptureMetadataOutput()
        guard capture.canAddOutput(output) else { return }
        capture.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: capture)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer

        session.start()
    }

    nonisolated func metadataOutput(_ output: AVCaptureMetadataOutput,
                                    didOutput metadataObjects: [AVMetadataObject],
                                    from connection: AVCaptureConnection) {
        guard let value = (metadataObjects.first as? AVMetadataMachineReadableCodeObject)?.stringValue
        else { return }
        Task { @MainActor [weak self] in
            guard let self, !hasScanned else { return }
            hasScanned = true
            session.stop()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onScan?(value)
        }
    }
}

/// `AVCaptureSession` is not `Sendable`, and `startRunning()` must not be called on
/// the main thread — it can block for a noticeable moment. The box confines the
/// session to one serial queue and is the only thing that crosses actors.
private final class SessionBox: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "app.puffley.plan-scanner")

    func start() {
        queue.async { [session] in
            guard !session.isRunning else { return }
            session.startRunning()
        }
    }

    func stop() {
        queue.async { [session] in
            guard session.isRunning else { return }
            session.stopRunning()
        }
    }
}
