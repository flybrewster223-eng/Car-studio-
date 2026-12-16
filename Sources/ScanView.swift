import QuickLook
import RealityKit
import SwiftUI

struct ScanRow: View {
    @ObservedObject var car: Car
    let kind: String
    let title: String
    @State private var scanning = false
    @State private var preview: URL?

    private var supported: Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return ObjectCaptureSession.isSupported && PhotogrammetrySession.isSupported
        #endif
    }

    var body: some View {
        HStack {
            Label(title, systemImage: "cube.transparent")
            Spacer()
            if car.files.hasScan(kind) {
                Button("View") { preview = car.files.scan(kind) }
                ShareLink(item: car.files.scan(kind)) { Image(systemName: "square.and.arrow.up") }
            }
            Button(car.files.hasScan(kind) ? "Rescan" : "Scan") { scanning = true }.disabled(!supported)
        }
        .buttonStyle(.bordered)
        .quickLookPreview($preview)
        .fullScreenCover(isPresented: $scanning) {
            #if targetEnvironment(simulator)
            Text("Scanning needs a real iPhone or iPad with LiDAR.")
            #else
            ScanView(car: car, kind: kind)
            #endif
        }
    }
}

#if !targetEnvironment(simulator)
struct ScanView: View {
    @ObservedObject var car: Car
    let kind: String
    @Environment(\.dismiss) private var dismiss
    @State private var session: ObjectCaptureSession?
    @State private var state: ObjectCaptureSession.CaptureState = .initializing
    @State private var count = 0
    @State private var modeling = false
    @State private var progress = 0.0
    @State private var message: String?

    private var isReady: Bool { if case .ready = state { return true }; return false }
    private var isCapturing: Bool { if case .capturing = state { return true }; return false }
    private var work: URL { FileManager.default.temporaryDirectory.appending(path: "scan-\(car.id.uuidString)-\(kind)") }
    private var images: URL { work.appending(path: "images") }
    private var checkpoints: URL { work.appending(path: "checkpoints") }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let session, !modeling { ObjectCaptureView(session: session).ignoresSafeArea() }
            if modeling {
                ProgressView(value: progress) { Text("Building the 3D model. Keep the app open.") }.padding(40)
            }
            VStack {
                HStack {
                    Button { session?.cancel(); dismiss() } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44).background(.black.opacity(0.6), in: Circle())
                    }
                    .accessibilityLabel("Close")
                    Spacer()
                    if isCapturing {
                        Text("\(count) photos").padding(10).background(.black.opacity(0.6), in: Capsule())
                    }
                }
                Spacer()
                controls
            }
            .padding()
        }
        .foregroundStyle(.white)
        .task { await run() }
        .task {
            while !Task.isCancelled {
                count = session?.numberOfShotsTaken ?? 0
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .alert("Scan", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { dismiss() }
        } message: { Text(message ?? "") }
    }

    @ViewBuilder private var controls: some View {
        if modeling {
            EmptyView()
        } else if isReady {
            VStack(spacing: 10) {
                Text(kind == "inside"
                     ? "Open the doors for light. Move slowly and sweep every seat, the dash and the roof."
                     : "Walk slowly around the car, then go round again a little higher.")
                    .multilineTextAlignment(.center)
                big("Start scan") { session?.startCapturing() }
            }
            .padding().background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        } else if isCapturing {
            big(count < 20 ? "Keep going" : "Finish scan") { session?.finish() }.disabled(count < 20)
        }
    }

    private func big(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                .background(.red, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func run() async {
        try? FileManager.default.removeItem(at: work)
        for folder in [images, checkpoints] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        var config = ObjectCaptureSession.Configuration()
        config.checkpointDirectory = checkpoints
        let new = ObjectCaptureSession()
        new.start(imagesDirectory: images, configuration: config)
        session = new
        for await next in new.stateUpdates {
            state = next
            if case .failed(let error) = next { message = error.localizedDescription; return }
            if case .completed = next { break }
        }
        guard !Task.isCancelled, case .completed = state else { return }
        session = nil   // Frees memory before modeling starts.
        modeling = true
        await model()
    }

    private func model() async {
        do {
            var config = PhotogrammetrySession.Configuration()
            config.checkpointDirectory = checkpoints
            config.isObjectMaskingEnabled = false   // Keep the whole area, not one object.
            let output = work.appending(path: "model.usdz")
            let maker = try PhotogrammetrySession(input: images, configuration: config)
            try maker.process(requests: [.modelFile(url: output)])
            for try await event in maker.outputs {
                switch event {
                case .requestProgress(_, let fraction): progress = fraction
                case .requestError(_, let error): throw error
                case .processingComplete:
                    let target = car.files.scan(kind)
                    try? FileManager.default.removeItem(at: target)
                    try FileManager.default.moveItem(at: output, to: target)
                    try? FileManager.default.removeItem(at: work)
                    car.revision += 1
                    dismiss()
                    return
                default: break
                }
            }
        } catch {
            message = "The 3D model didn't build: \(error.localizedDescription). Try again with more light and slower movement."
        }
    }
}
#endif
