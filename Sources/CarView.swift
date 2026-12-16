import SwiftUI
import PhotosUI

struct CarView: View {
    @ObservedObject var car: Car
    @State private var shooting: Shot?
    @State private var importing: Shot?
    @State private var pick: PhotosPickerItem?
    @State private var showPicker = false
    @State private var backdropPick: PhotosPickerItem?
    @State private var building = false
    @State private var progress = 0.0
    @State private var message: String?
    @State private var showViewer = false
    @State private var showCommercial = false

    private let columns = [GridItem(.adaptive(minimum: 104), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                actions
                section("Outside", Shot.all.filter { !$0.isInterior })
                section("Inside", Shot.all.filter { $0.isInterior })
                scans
            }
            .padding()
        }
        .navigationTitle(car.info.name)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $shooting) { CaptureView(car: car, start: $0) }
        .fullScreenCover(isPresented: $showViewer) { ViewerView(car: car) }
        .sheet(isPresented: $showCommercial) { CommercialView(car: car) }
        .photosPicker(isPresented: $showPicker, selection: $pick, matching: .images)
        .onChange(of: pick) { _, item in
            guard let item, let shot = importing else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) { car.setPhoto(data, for: shot.id) }
                pick = nil
            }
        }
        .onChange(of: backdropPick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    try? data.write(to: car.files.backdropPhoto, options: .atomic)
                    car.info.backdrop = .photo
                }
                backdropPick = nil
            }
        }
        .alert("Car Studio", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") {}
        } message: { Text(message ?? "") }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                shooting = Shot.all.first { !car.files.hasRaw($0.id) } ?? Shot.all[0]
            } label: {
                Label(car.shotCount == 0 ? "Start shooting" : "Continue shooting", systemImage: "camera.fill")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)

            HStack {
                Text("Background")
                Spacer()
                Picker("Background", selection: $car.info.backdrop) {
                    ForEach(Backdrop.allCases) { Text($0.title).tag($0) }
                }
                PhotosPicker(selection: $backdropPick, matching: .images) {
                    Image(systemName: "photo.badge.plus").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Choose a background photo")
            }

            if building {
                ProgressView(value: progress) { Text("Cutting out the car and adding the background") }
            } else {
                HStack {
                    Button { build() } label: {
                        Label("Build demo", systemImage: "wand.and.stars").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .disabled(!car.files.hasRaw(Shot.spinID(1)) && !car.files.hasRaw(Shot.spinID(0)))
                    Button { showViewer = true } label: {
                        Label("Open demo", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .disabled(!Shot.all.contains { car.files.hasFinal($0.id) })
                }
                .buttonStyle(.bordered)
                Button { showCommercial = true } label: {
                    Label("Make commercial", systemImage: "film").frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .disabled(!Shot.all.contains { car.files.hasFinal($0.id) })
            }
        }
    }

    private func section(_ title: String, _ shots: [Shot]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold())
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(shots) { shot in
                    Menu {
                        Button("Take photo", systemImage: "camera") { shooting = shot }
                        Button("Choose from Photos", systemImage: "photo") { importing = shot; showPicker = true }
                    } label: {
                        ShotCell(car: car, shot: shot)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var scans: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("LiDAR 3D scan").font(.title3.bold())
            Text("Best for the inside. Shiny paint and glass scan badly, so the photos stay the main view of the outside.")
                .font(.subheadline).foregroundStyle(.secondary)
            ScanRow(car: car, kind: "inside", title: "Inside")
            ScanRow(car: car, kind: "outside", title: "Outside")
        }
    }

    private func build() {
        building = true
        progress = 0
        let files = car.files
        let backdrop = car.info.backdrop
        Task {
            let failed = await Task.detached(priority: .userInitiated) {
                Processor(files: files, backdrop: backdrop).buildAll { value in
                    Task { @MainActor in progress = value }
                }
            }.value
            building = false
            car.revision += 1
            if failed.isEmpty { showViewer = true } else {
                let names = failed.compactMap { Shot.find($0)?.title }.joined(separator: ", ")
                message = "The car couldn't be cut out of these photos: \(names). Retake them with the whole car in frame."
            }
        }
    }
}

struct ShotCell: View {
    @ObservedObject var car: Car
    let shot: Shot
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                Rectangle().fill(.quaternary)
                if let image = ImageFile.load(car.files.raw(shot.id), maxPixel: 320) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "camera").foregroundStyle(.secondary)
                }
            }
            .frame(height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(shot.title).font(.caption).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
        }
        .contentShape(Rectangle())
    }
}
