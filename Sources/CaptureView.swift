import SwiftUI

struct CaptureView: View {
    @ObservedObject var car: Car
    @StateObject private var camera = Camera()
    @State private var shot: Shot
    @State private var review: UIImage?
    @State private var ghost: UIImage?
    @State private var ghostStrength = 0.4
    @Environment(\.dismiss) private var dismiss

    init(car: Car, start: Shot) {
        self.car = car
        _shot = State(initialValue: start)
    }

    private var index: Int { Shot.all.firstIndex(of: shot) ?? 0 }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(camera: camera).ignoresSafeArea()
            if review == nil, let ghost {
                Image(uiImage: ghost).resizable().scaledToFit().opacity(ghostStrength)
                    .ignoresSafeArea().allowsHitTesting(false)
            }
            if let review {
                Color.black.ignoresSafeArea()
                Image(uiImage: review).resizable().scaledToFit().ignoresSafeArea()
            }
            VStack {
                top
                Spacer()
                bottom
            }
            .padding()
            if camera.denied {
                ContentUnavailableView("Camera is off", systemImage: "camera",
                                       description: Text("Turn it on in Settings, then Car Studio."))
                    .background(.black)
            }
        }
        .foregroundStyle(.white)
        .statusBarHidden()
        .onAppear { camera.start(); loadGhost(); UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { camera.stop(); UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: shot) { _, _ in loadGhost() }
        .alert("Camera", isPresented: Binding(get: { camera.errorText != nil }, set: { if !$0 { camera.errorText = nil } })) {
            Button("OK") {}
        } message: { Text(camera.errorText ?? "") }
    }

    private var top: some View {
        HStack(alignment: .top) {
            Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                .accessibilityLabel("Close")
            VStack(alignment: .leading, spacing: 2) {
                Text("\(index + 1) of \(Shot.all.count): \(shot.title)").font(.headline)
                Text(shot.tip).font(.subheadline)
            }
            Spacer()
        }
        .padding(8)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }

    @ViewBuilder private var bottom: some View {
        if review != nil {
            HStack {
                Button("Retake") { review = nil }.frame(maxWidth: .infinity, minHeight: 50)
                Button("Use and continue") { next() }
                    .frame(maxWidth: .infinity, minHeight: 50).background(.red, in: RoundedRectangle(cornerRadius: 10))
            }
            .font(.headline)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        } else {
            VStack(spacing: 12) {
                if ghost != nil {
                    HStack {
                        Text("Guide")
                        Slider(value: $ghostStrength, in: 0...0.8).frame(maxWidth: 240)
                    }
                }
                HStack(spacing: 28) {
                    Button { camera.setLocked(!camera.locked) } label: {
                        Image(systemName: camera.locked ? "lock.fill" : "lock.open").frame(width: 50, height: 50)
                    }
                    .accessibilityLabel(camera.locked ? "Unlock exposure" : "Lock exposure")
                    Button { shoot() } label: {
                        Circle().fill(camera.taking ? .gray : .white).frame(width: 72, height: 72)
                            .overlay(Circle().stroke(.black, lineWidth: 2).padding(5))
                    }
                    .disabled(camera.taking)
                    .accessibilityLabel("Take photo")
                    Button { camera.toggleWide() } label: {
                        Text(camera.wide ? "0.5x" : "1x").frame(width: 50, height: 50)
                    }
                    Button { advance() } label: { Text("Skip").frame(minWidth: 50, minHeight: 50) }
                }
            }
            .padding(10)
            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func loadGhost() {
        ghost = shot.base.flatMap { ImageFile.load(car.files.raw($0), maxPixel: 2000) }
    }

    private func shoot() {
        let target = shot
        camera.take { data in
            car.setPhoto(data, for: target.id)
            review = ImageFile.load(car.files.raw(target.id), maxPixel: 2000)
        }
    }

    private func next() { review = nil; advance() }

    private func advance() {
        if index + 1 < Shot.all.count { shot = Shot.all[index + 1] } else { dismiss() }
    }
}
