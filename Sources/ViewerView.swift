import SwiftUI

/// The finished demo: drag to spin, tap to open things up.
struct ViewerView: View {
    @ObservedObject var car: Car
    @Environment(\.dismiss) private var dismiss
    @State private var frames: [String: UIImage] = [:]
    @State private var spin: [String] = []
    @State private var position = 0
    @State private var part: String?
    @State private var sharp: UIImage?
    @State private var dragStart: Int?
    @State private var inside = false
    @State private var exportURL: URL?
    @State private var exporting = false
    @State private var sharpTask: Task<Void, Never>?

    private var current: String? { part ?? (spin.indices.contains(position) ? spin[position] : nil) }
    private var parts: [Part] { Part.all.filter { frames[$0.id] != nil } }
    private var rooms: [Shot] { Shot.all.filter { $0.isInterior && car.files.hasFinal($0.id) } }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if inside { interior } else { exterior }
            VStack {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }
                        .accessibilityLabel("Close")
                    Spacer()
                    Text(car.info.name).font(.headline)
                    Spacer()
                    if let exportURL {
                        ShareLink(item: exportURL) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 44) }
                    } else if exporting {
                        ProgressView().frame(width: 44, height: 44)
                    } else {
                        Button { export() } label: { Image(systemName: "globe").frame(width: 44, height: 44) }
                            .accessibilityLabel("Make a web page")
                    }
                }
                Spacer()
                buttons
            }
            .padding()
        }
        .foregroundStyle(.white)
        .tint(.white)
        .statusBarHidden()
        .task { await load() }
    }

    private var exterior: some View {
        GeometryReader { geo in
            ZStack {
                if let id = current, let image = frames[id] {
                    Image(uiImage: image).resizable().scaledToFit()
                        .id(id)
                        .transition(.opacity)
                }
                if let sharp { Image(uiImage: sharp).resizable().scaledToFit() }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        guard !spin.isEmpty else { return }
                        if dragStart == nil { closePart(); dragStart = position }
                        let step = max(geo.size.width / CGFloat(spin.count + 2), 1)
                        let moved = Int((value.translation.width / step).rounded())
                        let next = (((dragStart ?? 0) + moved) % spin.count + spin.count) % spin.count
                        if next != position { sharp = nil; position = next }
                    }
                    .onEnded { _ in dragStart = nil; sharpen() }
            )
        }
    }

    private var interior: some View {
        TabView {
            ForEach(rooms) { shot in
                ZoomPhoto(url: car.files.final(shot.id)).overlay(alignment: .bottom) {
                    Text(shot.title).padding(8).background(.black.opacity(0.5), in: Capsule()).padding(.bottom, 90)
                }
            }
        }
        .tabViewStyle(.page)
        .ignoresSafeArea()
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if !inside {
                ForEach(parts) { item in
                    pill(item.title, on: part == item.id) { toggle(item.id) }
                }
            }
            if !rooms.isEmpty {
                pill(inside ? "Outside" : "Inside", on: inside) { inside.toggle() }
            }
        }
    }

    private func pill(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: 130, minHeight: 46)
                .foregroundStyle(on ? Color.black : Color.white)
                .background(on ? Color.white : Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func closePart() {
        guard part != nil else { return }
        sharp = nil
        part = nil
    }

    private func toggle(_ id: String) {
        sharp = nil
        if part == id {
            withAnimation(.easeInOut(duration: 0.5)) { part = nil }
            sharpen(after: 0.55)
            return
        }
        Task {
            if part != nil { withAnimation(.easeInOut(duration: 0.3)) { part = nil } }
            // Spin round to the angle this photo was taken from, then open it.
            if let base = Shot.find(id)?.base, let target = spin.firstIndex(of: base) {
                var delta = ((target - position) % spin.count + spin.count) % spin.count
                if delta > spin.count / 2 { delta -= spin.count }
                while delta != 0 {
                    let step = delta > 0 ? 1 : -1
                    position = (position + step + spin.count) % spin.count
                    delta -= step
                    try? await Task.sleep(for: .milliseconds(90))
                }
            }
            withAnimation(.easeInOut(duration: 0.6)) { part = id }
            sharpen(after: 0.65)
        }
    }

    /// Swaps in the full 4K picture once the car stops moving.
    private func sharpen(after delay: Double = 0.15) {
        sharpTask?.cancel()
        sharpTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let id = current else { return }
            let url = car.files.final(id)
            let image = await Task.detached { ImageFile.load(url, maxPixel: 3840) }.value
            if !Task.isCancelled, current == id, dragStart == nil { sharp = image }
        }
    }

    private func load() async {
        let files = car.files
        let ids = Shot.all.filter { !$0.isInterior && files.hasFinal($0.id) }.map(\.id)
        let loaded = await Task.detached { () -> [String: UIImage] in
            var result: [String: UIImage] = [:]
            for id in ids { result[id] = ImageFile.load(files.final(id), maxPixel: 1600) }
            return result
        }.value
        frames = loaded
        spin = ids.filter { $0.hasPrefix("spin") && loaded[$0] != nil }
        position = spin.firstIndex(of: Shot.spinID(1)) ?? 0
        sharpen()
    }

    private func export() {
        exporting = true
        let files = car.files
        let name = car.info.name
        Task {
            exportURL = await Task.detached { WebExport.make(files: files, name: name) }.value
            exporting = false
        }
    }
}

struct ZoomPhoto: View {
    let url: URL
    @State private var image: UIImage?
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .scaleEffect(max(1, scale * pinch))
                    .gesture(MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { scale = min(5, max(1, scale * $0.magnification)) })
                    .onTapGesture(count: 2) { withAnimation { scale = scale > 1 ? 1 : 2.5 } }
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            let url = url
            image = await Task.detached { ImageFile.load(url, maxPixel: 4032) }.value
        }
    }
}
