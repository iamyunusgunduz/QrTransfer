import SwiftUI
import AVFoundation

// ContentView: SwiftUI entry
struct ContentView: View {
    @State private var scannedCode: String = ""
    @State private var isScanning: Bool = true
    @State private var showCameraDeniedAlert: Bool = false
    
    var body: some View {
        NavigationView {
            VStack(spacing: 20) {
                ZStack {
                    // Scanner container
                    ScannerView(scannedCode: $scannedCode, isScanning: $isScanning, cameraDenied: $showCameraDeniedAlert)
                        .cornerRadius(12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.secondary.opacity(0.2)))
                        .frame(height: 360)
                    
                    VStack {
                        HStack {
                            Text("QR Tarayıcı")
                                .font(.headline)
                                .padding(8)
                                .background(Color.black.opacity(0.3))
                                .cornerRadius(8)
                                .foregroundColor(.white)
                            Spacer()
                        }
                        .padding()
                        Spacer()
                    }
                }
                
                Group {
                    HStack {
                        Text("Okunan:")
                            .bold()
                        Spacer()
                    }
                    ScrollView {
                        Text(scannedCode.isEmpty ? "Henüz bir QR kod okunmadı" : scannedCode)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(.secondarySystemBackground))
                            .cornerRadius(8)
                    }
                    .frame(height: 120)
                }
                
                HStack(spacing: 12) {
                    Button(action: {
                        if !scannedCode.isEmpty {
                            UIPasteboard.general.string = scannedCode
                        }
                    }) {
                        HStack {
                            Image(systemName: "doc.on.doc")
                            Text("Kopyala")
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(scannedCode.isEmpty ? Color.gray.opacity(0.3) : Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                    }
                    .disabled(scannedCode.isEmpty)
                    
                    Button(action: {
                        isScanning.toggle()
                    }) {
                        HStack {
                            Image(systemName: isScanning ? "pause.fill" : "play.fill")
                            Text(isScanning ? "Durdur" : "Başlat")
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.blue)
                        .foregroundColor(.white)
                        .cornerRadius(8)
                    }
                }
                
                Spacer()
            }
            .padding()
            .navigationTitle("QR Okuyucu")
            .alert(isPresented: $showCameraDeniedAlert) {
                Alert(
                    title: Text("Kamera erişimi kapalı"),
                    message: Text("Uygulamanın kamera erişimi yok. Ayarlardan izin vermeniz gerekiyor."),
                    primaryButton: .default(Text("Ayarlar"), action: {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }),
                    secondaryButton: .cancel()
                )
            }
        }
    }
}

// MARK: - ScannerView (UIViewControllerRepresentable)
struct ScannerView: UIViewControllerRepresentable {
    @Binding var scannedCode: String
    @Binding var isScanning: Bool
    @Binding var cameraDenied: Bool
    
    func makeUIViewController(context: Context) -> ScannerViewController {
        let vc = ScannerViewController()
        vc.delegate = context.coordinator
        return vc
    }
    
    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {
        uiViewController.isScanning = isScanning
        uiViewController.startIfNeeded { status in
            DispatchQueue.main.async {
                if status == .denied { cameraDenied = true }
            }
        }
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }
    
    class Coordinator: NSObject, ScannerViewControllerDelegate {
        var parent: ScannerView
        init(parent: ScannerView) { self.parent = parent }
        
        func scannerDidFind(code: String) {
            // send value back to SwiftUI
            DispatchQueue.main.async {
                self.parent.scannedCode = code
                // optionally stop scanning briefly
                self.parent.isScanning = false
            }
        }
    }
}

// MARK: - ScannerViewControllerDelegate
protocol ScannerViewControllerDelegate: AnyObject {
    func scannerDidFind(code: String)
}

// MARK: - ScannerViewController (AVCaptureSession)
class ScannerViewController: UIViewController {
    weak var delegate: ScannerViewControllerDelegate?
    var captureSession: AVCaptureSession?
    var previewLayer: AVCaptureVideoPreviewLayer?
    var isScanning: Bool = true {
        didSet {
            if isScanning { resumeSession() } else { pauseSession() }
        }
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
    }
    
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }
    
    enum StartStatus {
        case ok, denied, failed
    }
    
    /// Call to initialize & start session. Completion gives camera permission status.
    func startIfNeeded(completion: @escaping (StartStatus) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setupSessionIfNeeded()
            startRunningIfNeeded()
            completion(.ok)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.setupSessionIfNeeded()
                        self.startRunningIfNeeded()
                        completion(.ok)
                    } else {
                        completion(.denied)
                    }
                }
            }
        case .denied, .restricted:
            completion(.denied)
        @unknown default:
            completion(.failed)
        }
    }
    
    private func setupSessionIfNeeded() {
        guard captureSession == nil else { return }
        let session = AVCaptureSession()
        session.sessionPreset = .high
        
        guard let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            return
        }
        guard let videoInput = try? AVCaptureDeviceInput(device: videoDevice) else { return }
        if session.canAddInput(videoInput) { session.addInput(videoInput) }
        
        let metadataOutput = AVCaptureMetadataOutput()
        if session.canAddOutput(metadataOutput) {
            session.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
            metadataOutput.metadataObjectTypes = [.qr]
        }
        
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer?.videoGravity = .resizeAspectFill
        if let pl = previewLayer {
            view.layer.addSublayer(pl)
            pl.frame = view.bounds
        }
        
        captureSession = session
    }
    
    private func startRunningIfNeeded() {
        guard let session = captureSession, !session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }
    
    private func pauseSession() {
        guard let session = captureSession, session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            session.stopRunning()
        }
    }
    
    private func resumeSession() {
        startRunningIfNeeded()
    }
}

// MARK: - AVCaptureMetadataOutputObjectsDelegate
extension ScannerViewController: AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard isScanning else { return }
        guard let metadataObj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              metadataObj.type == .qr,
              let code = metadataObj.stringValue else { return }
        
        // give delegate the scanned value
        delegate?.scannerDidFind(code: code)
        
        // provide a small haptic feedback
        DispatchQueue.main.async {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        }
    }
}
