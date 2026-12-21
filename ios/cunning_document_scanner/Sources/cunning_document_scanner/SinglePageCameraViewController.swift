// Single-page camera, used instead of VNDocumentCameraViewController when
// `IosScannerOptions.singlePageCamera` is set and `noOfPages` is 1.
//
// Flow: live document outline -> automatic (or manual) capture -> the plugin's own
// cropper with the detected corners -> regular output pipeline. Cancelling the cropper
// returns to the camera for a retake, as in VisionKit.

import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Flutter
import UIKit
import Vision

extension CunningDocumentScannerPlugin {
    func openSinglePageCamera(from presentedVC: UIViewController) {
        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil else {
            finish(FlutterError(code: "UNAVAILABLE", message: "Camera is not available on this device", details: nil))
            return
        }
        let camera = SinglePageCameraViewController(strings: SinglePageCameraStrings { [weak self] key, dValue in
            self?.getLocalizedOption(key, defaultValue: dValue) ?? dValue
        })
        camera.onCapture = { [weak self, weak camera] image in
            guard let self = self, let camera = camera else { return }
            self.presentSinglePageCropper(for: image, over: camera)
        }
        camera.onCancel = { [weak self, weak camera] in
            camera?.dismiss(animated: true) { self?.finish(nil) }
        }
        camera.onFailure = { [weak self, weak camera] message in
            camera?.dismiss(animated: true) {
                self?.finish(FlutterError(code: "ERROR", message: message, details: nil))
            }
        }
        camera.modalPresentationStyle = .fullScreen
        presentedVC.present(camera, animated: true)
    }

    private func presentSinglePageCropper(for image: UIImage, over camera: SinglePageCameraViewController) {
        let cropper = CunningDocumentCropperViewController(
            images: [image],
            defaultFilter: scannerOptions.defaultFilter,
            showFilterBar: scannerOptions.showFilterBar
        ) { [weak self] key, dValue in
            return self?.getLocalizedOption(key, defaultValue: dValue) ?? dValue
        }
        let relay = SinglePageCropperRelay(
            onDone: { [weak self, weak camera] images in
                camera?.presentingViewController?.dismiss(animated: true) {
                    self?.processSelectedImages(images)
                }
            },
            onCancel: { [weak camera] in
                camera?.dismiss(animated: true) { camera?.resumeScanning() }
            }
        )
        camera.cropperRelay = relay
        cropper.delegate = relay
        cropper.modalPresentationStyle = .fullScreen
        camera.present(cropper, animated: true)
    }
}

/// Routes the cropper's callbacks: done finishes the scan, cancel goes back to the camera.
final class SinglePageCropperRelay: CunningDocumentCropperDelegate {
    private let onDone: ([UIImage]) -> Void
    private let onCancel: () -> Void

    init(onDone: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
        self.onDone = onDone
        self.onCancel = onCancel
    }

    func didFinishCropping(croppedImages: [UIImage]) { onDone(croppedImages) }
    func didCancelCropping() { onCancel() }
}

enum SinglePagePhotoProcessor {
    /// Long, narrow documents such as receipts still need enough pixels for OCR after cropping.
    static let maxDimension: CGFloat = 3072
    private static let context = CIContext()

    /// Upright photo scaled down to `maxDimension`.
    static func uprightImage(fromPhotoData data: Data) -> UIImage? {
        guard let loaded = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        var image = loaded.transformed(by: CGAffineTransform(translationX: -loaded.extent.minX, y: -loaded.extent.minY))
        let longest = max(image.extent.width, image.extent.height)
        if longest > maxDimension {
            let filter = CIFilter.lanczosScaleTransform()
            filter.inputImage = image
            filter.scale = Float(maxDimension / longest)
            filter.aspectRatio = 1
            image = filter.outputImage ?? image
        }
        guard let cgImage = context.createCGImage(image, from: image.extent.integral) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// Texts of the single-page camera, resolved through the plugin's localization.
struct SinglePageCameraStrings {
    let searching: String
    let moveCloser: String
    let holdSteady: String
    let capturing: String
    let processing: String
    let automatic: String
    let manual: String
    let cancel: String
    let capture: String
    let flashAuto: String
    let flashOn: String
    let flashOff: String

    init(localize: (String, String) -> String) {
        searching = localize("cunning_document_scanner_camera_searching", "Position the document in view")
        moveCloser = localize("cunning_document_scanner_camera_move_closer", "Move closer")
        holdSteady = localize("cunning_document_scanner_camera_hold_steady", "Hold steady")
        capturing = localize("cunning_document_scanner_camera_capturing", "Capturing…")
        processing = localize("cunning_document_scanner_camera_processing", "Preparing document…")
        automatic = localize("cunning_document_scanner_camera_auto", "Auto")
        manual = localize("cunning_document_scanner_camera_manual", "Manual")
        cancel = localize("cunning_document_scanner_cancel", "Cancel")
        capture = localize("cunning_document_scanner_camera_capture", "Capture")
        flashAuto = localize("cunning_document_scanner_camera_flash_auto", "Flash: Auto")
        flashOn = localize("cunning_document_scanner_camera_flash_on", "Flash: On")
        flashOff = localize("cunning_document_scanner_camera_flash_off", "Flash: Off")
    }
}

/// Full-screen camera that outlines the detected document live and captures it
/// automatically once it has been held steady, or with the shutter in manual mode.
final class SinglePageCameraViewController: UIViewController {
    private static let detectionInterval: TimeInterval = 0.1
    private static let steadyDuration: TimeInterval = 1.0
    /// Largest corner movement, as a fraction of the frame, still counted as steady.
    private static let steadyTolerance: CGFloat = 0.025
    /// Documents covering less of the frame than this are too far for a readable capture.
    private static let minimumArea: CGFloat = 0.12

    var onCapture: ((UIImage) -> Void)?
    var onCancel: (() -> Void)?
    var onFailure: ((String) -> Void)?
    /// Retained here because the cropper holds its delegate weakly.
    var cropperRelay: SinglePageCropperRelay?

    private let strings: SinglePageCameraStrings

    init(strings: SinglePageCameraStrings) {
        self.strings = strings
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "cunning_document_scanner.single_page_camera.session")
    private let visionQueue = DispatchQueue(label: "cunning_document_scanner.single_page_camera.vision")
    private lazy var previewLayer = AVCaptureVideoPreviewLayer(session: session)

    private let outlineLayer = CAShapeLayer()
    private let hintLabel = PaddedHintLabel()
    private let cancelButton = UIButton(type: .system)
    private let flashButton = UIButton(type: .system)
    private let modeButton = UIButton(type: .system)
    private let shutterButton = UIButton(type: .custom)
    private let processingView = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))

    private enum FlashMode: CaseIterable { case auto, on, off }
    private var flashMode = FlashMode.auto
    private var isAutomatic = true

    private var lastDetection = Date.distantPast
    private var anchorCorners: [CGPoint]?
    private var steadySince: Date?
    private var isCapturing = false
    private var isClosing = false

    override var prefersStatusBarHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        previewLayer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(previewLayer)

        outlineLayer.fillColor = UIColor.systemBlue.withAlphaComponent(0.2).cgColor
        outlineLayer.strokeColor = UIColor.systemBlue.cgColor
        outlineLayer.lineWidth = 3
        outlineLayer.lineJoin = .round
        outlineLayer.opacity = 0
        view.layer.addSublayer(outlineLayer)

        setUpControls()
        setUpProcessingView()
        sessionQueue.async { [weak self] in self?.configureSession() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer.frame = view.bounds
        outlineLayer.frame = view.bounds
    }

    /// Back from the cropper: start over with a live preview.
    func resumeScanning() {
        cropperRelay = nil
        isCapturing = false
        anchorCorners = nil
        steadySince = nil
        shutterButton.isEnabled = true
        cancelButton.isEnabled = true
        modeButton.isEnabled = true
        flashButton.isEnabled = true
        processingView.alpha = 0
        setHint(strings.searching)
        videoOutput.setSampleBufferDelegate(self, queue: visionQueue)
        sessionQueue.async { self.session.startRunning() }
    }

    // MARK: - Setup

    private func setUpControls() {
        hintLabel.text = strings.searching
        hintLabel.textColor = .white
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 2
        hintLabel.font = .preferredFont(forTextStyle: .headline)
        hintLabel.adjustsFontForContentSizeCategory = true
        hintLabel.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        hintLabel.layer.cornerRadius = 10
        hintLabel.clipsToBounds = true

        configureRoundButton(cancelButton, symbol: "xmark", label: strings.cancel)
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)

        configureRoundButton(flashButton, symbol: "bolt.badge.a.fill", label: strings.flashAuto)
        flashButton.addTarget(self, action: #selector(flashTapped), for: .touchUpInside)
        flashButton.isHidden = true

        modeButton.setTitleColor(.white, for: .normal)
        modeButton.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        modeButton.titleLabel?.adjustsFontForContentSizeCategory = true
        modeButton.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        modeButton.layer.cornerRadius = 16
        modeButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        modeButton.addTarget(self, action: #selector(modeTapped), for: .touchUpInside)
        updateModeButton()

        shutterButton.backgroundColor = .white
        shutterButton.layer.cornerRadius = 36
        shutterButton.layer.borderWidth = 5
        shutterButton.layer.borderColor = UIColor.white.withAlphaComponent(0.4).cgColor
        shutterButton.accessibilityLabel = strings.capture
        shutterButton.addTarget(self, action: #selector(shutterTapped), for: .touchUpInside)

        for control in [hintLabel, cancelButton, flashButton, modeButton, shutterButton] as [UIView] {
            control.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(control)
        }

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            cancelButton.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            cancelButton.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            cancelButton.widthAnchor.constraint(equalToConstant: 44),
            cancelButton.heightAnchor.constraint(equalToConstant: 44),

            modeButton.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            modeButton.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),

            flashButton.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            flashButton.centerYAnchor.constraint(equalTo: cancelButton.centerYAnchor),
            flashButton.widthAnchor.constraint(equalToConstant: 44),
            flashButton.heightAnchor.constraint(equalToConstant: 44),

            hintLabel.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            hintLabel.bottomAnchor.constraint(equalTo: shutterButton.topAnchor, constant: -24),
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 24),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -24),

            shutterButton.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            shutterButton.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -24),
            shutterButton.widthAnchor.constraint(equalToConstant: 72),
            shutterButton.heightAnchor.constraint(equalToConstant: 72)
        ])
    }

    private func setUpProcessingView() {
        let spinner = UIActivityIndicatorView(style: .large)
        spinner.color = .white
        spinner.startAnimating()
        let label = UILabel()
        label.text = strings.processing
        label.textColor = .white
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        let stack = UIStackView(arrangedSubviews: [spinner, label])
        stack.axis = .vertical
        stack.spacing = 12
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        processingView.contentView.addSubview(stack)
        processingView.translatesAutoresizingMaskIntoConstraints = false
        processingView.alpha = 0
        view.addSubview(processingView)
        NSLayoutConstraint.activate([
            processingView.topAnchor.constraint(equalTo: view.topAnchor),
            processingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            processingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            processingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.centerXAnchor.constraint(equalTo: processingView.contentView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: processingView.contentView.centerYAnchor)
        ])
    }

    private func configureRoundButton(_ button: UIButton, symbol: String, label: String) {
        button.setImage(UIImage(systemName: symbol), for: .normal)
        button.tintColor = .white
        button.backgroundColor = UIColor.black.withAlphaComponent(0.45)
        button.layer.cornerRadius = 22
        button.accessibilityLabel = label
    }

    /// Runs on `sessionQueue`.
    private func configureSession() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else {
            DispatchQueue.main.async { self.close { self.onFailure?("Camera is not available") } }
            return
        }

        session.beginConfiguration()
        session.sessionPreset = .photo
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            DispatchQueue.main.async { self.close { self.onFailure?("Camera input unavailable") } }
            return
        }
        session.addInput(input)
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: visionQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
        if let connection = photoOutput.connection(with: .video) {
            setPortrait(connection)
        }
        session.commitConfiguration()
        session.startRunning()

        let hasFlash = photoOutput.supportedFlashModes.contains(.on)
        DispatchQueue.main.async { self.flashButton.isHidden = !hasFlash }
    }

    private func setPortrait(_ connection: AVCaptureConnection) {
        if #available(iOS 17.0, *) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
    }

    // MARK: - Detection

    /// Corners in capture-device space, ordered top-left, top-right, bottom-right, bottom-left.
    private func handleDetection(_ corners: [CGPoint]?) {
        guard !isCapturing, !isClosing else { return }
        guard let corners = corners else {
            setOutlineVisible(false)
            resetSteadiness()
            setHint(strings.searching)
            return
        }

        drawOutline(corners)
        setOutlineVisible(true)

        guard Self.area(of: corners) >= Self.minimumArea else {
            resetSteadiness()
            setHint(strings.moveCloser)
            return
        }

        guard isAutomatic else {
            resetSteadiness()
            setHint(nil)
            return
        }

        setHint(strings.holdSteady)
        if let anchor = anchorCorners, let since = steadySince,
           zip(anchor, corners).allSatisfy({ hypot($0.x - $1.x, $0.y - $1.y) < Self.steadyTolerance }) {
            let progress = min(Date().timeIntervalSince(since) / Self.steadyDuration, 1)
            setFillStrength(progress)
            if progress >= 1 {
                capture()
            }
        } else {
            anchorCorners = corners
            steadySince = Date()
            setFillStrength(0)
        }
    }

    private func resetSteadiness() {
        anchorCorners = nil
        steadySince = nil
        setFillStrength(0)
    }

    /// Fill deepens while the document is held steady, as a countdown to the capture.
    private func setFillStrength(_ progress: Double) {
        let alpha = 0.2 + 0.35 * CGFloat(progress)
        outlineLayer.fillColor = UIColor.systemBlue.withAlphaComponent(alpha).cgColor
    }

    private static func area(of corners: [CGPoint]) -> CGFloat {
        var sum: CGFloat = 0
        for i in corners.indices {
            let a = corners[i], b = corners[(i + 1) % corners.count]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) / 2
    }

    private func drawOutline(_ corners: [CGPoint]) {
        let points = corners.map { previewLayer.layerPointConverted(fromCaptureDevicePoint: $0) }
        let path = UIBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.addLine(to: $0) }
        path.close()

        // Glide between detections instead of jumping every frame.
        let animation = CABasicAnimation(keyPath: "path")
        animation.fromValue = outlineLayer.presentation()?.path ?? outlineLayer.path
        animation.toValue = path.cgPath
        animation.duration = Self.detectionInterval
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        outlineLayer.path = path.cgPath
        if animation.fromValue != nil {
            outlineLayer.add(animation, forKey: "path")
        }
    }

    private func setOutlineVisible(_ visible: Bool) {
        let target: Float = visible ? 1 : 0
        guard outlineLayer.opacity != target else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = outlineLayer.presentation()?.opacity ?? outlineLayer.opacity
        fade.toValue = target
        fade.duration = 0.2
        outlineLayer.opacity = target
        outlineLayer.add(fade, forKey: "opacity")
        if !visible {
            outlineLayer.path = nil
        }
    }

    private func setHint(_ text: String?) {
        let hidden = text == nil
        guard hintLabel.text != text || hintLabel.isHidden != hidden else { return }
        UIView.transition(with: hintLabel, duration: 0.2, options: .transitionCrossDissolve) {
            if let text = text { self.hintLabel.text = text }
            self.hintLabel.isHidden = hidden
        }
    }

    // MARK: - Capture

    private func capture() {
        guard !isCapturing, !isClosing else { return }
        isCapturing = true
        shutterButton.isEnabled = false
        cancelButton.isEnabled = false
        modeButton.isEnabled = false
        flashButton.isEnabled = false
        videoOutput.setSampleBufferDelegate(nil, queue: nil)
        setHint(strings.capturing)
        pulseOutline()
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()

        let settings = AVCapturePhotoSettings()
        let mode: AVCaptureDevice.FlashMode
        switch flashMode {
        case .auto: mode = .auto
        case .on: mode = .on
        case .off: mode = .off
        }
        if photoOutput.supportedFlashModes.contains(mode) {
            settings.flashMode = mode
        }
        sessionQueue.async {
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    private func pulseOutline() {
        let pulse = CABasicAnimation(keyPath: "lineWidth")
        pulse.fromValue = 3
        pulse.toValue = 8
        pulse.duration = 0.15
        pulse.autoreverses = true
        outlineLayer.add(pulse, forKey: "pulse")
    }

    private func showProcessing() {
        let flash = UIView(frame: view.bounds)
        flash.backgroundColor = .white
        view.insertSubview(flash, belowSubview: processingView)
        UIView.animate(
            withDuration: 0.25,
            animations: { flash.alpha = 0 },
            completion: { _ in flash.removeFromSuperview() }
        )
        setOutlineVisible(false)
        UIView.animate(withDuration: 0.2) { self.processingView.alpha = 1 }
    }

    private func close(then action: @escaping () -> Void) {
        guard !isClosing else { return }
        isClosing = true
        sessionQueue.async { self.session.stopRunning() }
        action()
    }

    // MARK: - Actions

    @objc private func cancelTapped() {
        close { self.onCancel?() }
    }

    @objc private func shutterTapped() {
        capture()
    }

    @objc private func modeTapped() {
        isAutomatic.toggle()
        resetSteadiness()
        updateModeButton()
    }

    private func updateModeButton() {
        modeButton.setTitle(isAutomatic ? strings.automatic : strings.manual, for: .normal)
    }

    @objc private func flashTapped() {
        let all = FlashMode.allCases
        flashMode = all[(all.firstIndex(of: flashMode).map { $0 + 1 } ?? 0) % all.count]
        let (symbol, label): (String, String)
        switch flashMode {
        case .auto: (symbol, label) = ("bolt.badge.a.fill", strings.flashAuto)
        case .on: (symbol, label) = ("bolt.fill", strings.flashOn)
        case .off: (symbol, label) = ("bolt.slash.fill", strings.flashOff)
        }
        flashButton.setImage(UIImage(systemName: symbol), for: .normal)
        flashButton.accessibilityLabel = label
    }
}

// MARK: - Live detection

extension SinglePageCameraViewController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastDetection) >= Self.detectionInterval,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastDetection = now

        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up).perform([request])
        // Vision uses a bottom-left origin; capture-device points use top-left.
        let corners = request.results?.first.map { doc in
            [doc.topLeft, doc.topRight, doc.bottomRight, doc.bottomLeft].map { CGPoint(x: $0.x, y: 1 - $0.y) }
        }
        DispatchQueue.main.async { self.handleDetection(corners) }
    }
}

// MARK: - Photo capture

extension SinglePageCameraViewController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        DispatchQueue.main.async { self.showProcessing() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        sessionQueue.async { self.session.stopRunning() }
        guard error == nil, let data = photo.fileDataRepresentation() else {
            let message = error?.localizedDescription ?? "No photo data"
            DispatchQueue.main.async { self.close { self.onFailure?(message) } }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let image = SinglePagePhotoProcessor.uprightImage(fromPhotoData: data)
            DispatchQueue.main.async {
                guard let image = image else {
                    self.close { self.onFailure?("Could not process the photo") }
                    return
                }
                self.onCapture?(image)
            }
        }
    }
}

final class PaddedHintLabel: UILabel {
    private let insets = UIEdgeInsets(top: 8, left: 14, bottom: 8, right: 14)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height + insets.top + insets.bottom)
    }
}
