import AVFoundation
import UIKit

/// Native QR scanner used only by the LY paper-code entry. It never reads the photo library or uploads frames.
final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.xingce.ai.qr-session")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var completion: ((String) -> Void)?
    private var finished = false

    static func present(from host: UIViewController, completion: @escaping (String) -> Void) {
        let finish: (String) -> Void = { value in DispatchQueue.main.async { completion(value) } }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            show(from: host, completion: finish)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted { show(from: host, completion: finish) }
                    else { finish("ERR:未获得相机权限，请在 iPad 设置中允许行测AI小助手使用相机") }
                }
            }
        default:
            finish("ERR:未获得相机权限，请在 iPad 设置中允许行测AI小助手使用相机")
        }
    }

    private static func show(from host: UIViewController, completion: @escaping (String) -> Void) {
        guard AVCaptureDevice.default(for: .video) != nil else {
            completion("ERR:此设备没有可用相机")
            return
        }
        let scanner = QRScannerViewController()
        scanner.completion = completion
        scanner.modalPresentationStyle = .fullScreen
        host.present(scanner, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureSession()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
        if let connection = previewLayer?.connection {
            if #available(iOS 17.0, *) {
                if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    private func configureSession() {
        guard let device = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            finish("ERR:无法打开相机")
            return
        }
        session.beginConfiguration()
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            finish("ERR:相机不支持二维码识别")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) { output.metadataObjectTypes = [.qr] }
        session.commitConfiguration()

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        previewLayer = layer

        let shade = UIView()
        shade.translatesAutoresizingMaskIntoConstraints = false
        shade.backgroundColor = UIColor.black.withAlphaComponent(0.22)
        shade.isUserInteractionEnabled = false
        view.addSubview(shade)

        let frameView = UIView()
        frameView.translatesAutoresizingMaskIntoConstraints = false
        frameView.layer.borderColor = UIColor(red: 1, green: 0.79, blue: 0.36, alpha: 1).cgColor
        frameView.layer.borderWidth = 3
        frameView.layer.cornerRadius = 22
        frameView.backgroundColor = .clear
        frameView.isUserInteractionEnabled = false
        view.addSubview(frameView)

        let title = UILabel()
        title.translatesAutoresizingMaskIntoConstraints = false
        title.text = "扫描 LY 试卷二维码"
        title.textColor = .white
        title.font = .systemFont(ofSize: 24, weight: .bold)
        title.textAlignment = .center
        view.addSubview(title)

        let hint = UILabel()
        hint.translatesAutoresizingMaskIntoConstraints = false
        hint.text = "将试卷上的二维码完整放入框内，识别后会自动进入答题界面"
        hint.textColor = UIColor.white.withAlphaComponent(0.86)
        hint.font = .systemFont(ofSize: 15, weight: .medium)
        hint.numberOfLines = 0
        hint.textAlignment = .center
        view.addSubview(hint)

        let close = UIButton(type: .system)
        close.translatesAutoresizingMaskIntoConstraints = false
        close.setTitle("取消", for: .normal)
        close.setTitleColor(.white, for: .normal)
        close.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        close.backgroundColor = UIColor.white.withAlphaComponent(0.16)
        close.layer.cornerRadius = 22
        close.contentEdgeInsets = UIEdgeInsets(top: 10, left: 22, bottom: 10, right: 22)
        close.addTarget(self, action: #selector(cancelScan), for: .touchUpInside)
        view.addSubview(close)

        NSLayoutConstraint.activate([
            shade.leadingAnchor.constraint(equalTo: view.leadingAnchor), shade.trailingAnchor.constraint(equalTo: view.trailingAnchor), shade.topAnchor.constraint(equalTo: view.topAnchor), shade.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            frameView.centerXAnchor.constraint(equalTo: view.centerXAnchor), frameView.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: -36), frameView.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.72), frameView.heightAnchor.constraint(equalTo: frameView.widthAnchor),
            title.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24), title.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -24), title.centerXAnchor.constraint(equalTo: view.centerXAnchor), title.bottomAnchor.constraint(equalTo: frameView.topAnchor, constant: -28),
            hint.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 40), hint.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -40), hint.topAnchor.constraint(equalTo: frameView.bottomAnchor, constant: 26),
            close.centerXAnchor.constraint(equalTo: view.centerXAnchor), close.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -34)
        ])
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard !finished, let code = metadataObjects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first(where: { $0.type == .qr })?.stringValue, !code.isEmpty else { return }
        finish(code)
    }

    @objc private func cancelScan() { finish("") }

    private func finish(_ value: String) {
        guard !finished else { return }
        finished = true
        sessionQueue.async { [weak self] in if self?.session.isRunning == true { self?.session.stopRunning() } }
        dismiss(animated: true) { [weak self] in self?.completion?(value) }
    }
}
