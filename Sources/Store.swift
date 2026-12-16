import SwiftUI
import ImageIO

struct CarInfo: Codable {
    var id = UUID()
    var name: String
    var backdrop: Backdrop = .white
    var created = Date()
}

@MainActor
final class Library: ObservableObject {
    @Published var cars: [Car] = []
    private let root = URL.documentsDirectory.appending(path: "Cars")

    init() {
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        cars = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: "car.json")),
                  let info = try? JSONDecoder().decode(CarInfo.self, from: data) else { return nil }
            return Car(info: info, folder: folder)
        }
        .sorted { $0.info.created > $1.info.created }
    }

    func add(name: String) {
        let info = CarInfo(name: name)
        let car = Car(info: info, folder: root.appending(path: info.id.uuidString))
        car.save()
        cars.insert(car, at: 0)
    }

    func delete(at offsets: IndexSet) {
        for i in offsets { try? FileManager.default.removeItem(at: cars[i].folder) }
        cars.remove(atOffsets: offsets)
    }
}

@MainActor
final class Car: ObservableObject, Identifiable {
    let folder: URL
    nonisolated let id: UUID
    @Published var info: CarInfo { didSet { save() } }
    /// Goes up whenever files change, so views reload.
    @Published var revision = 0

    init(info: CarInfo, folder: URL) {
        self.info = info
        self.folder = folder
        self.id = info.id
        for sub in ["raw", "final", "scans"] {
            try? FileManager.default.createDirectory(at: folder.appending(path: sub), withIntermediateDirectories: true)
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(info) {
            try? data.write(to: folder.appending(path: "car.json"), options: .atomic)
        }
    }

    var files: CarFiles { CarFiles(folder: folder) }
    var shotCount: Int { Shot.all.filter { files.hasRaw($0.id) }.count }

    func setPhoto(_ data: Data, for shot: String) {
        try? data.write(to: files.raw(shot), options: .atomic)
        revision += 1
    }

    func thumbnail() -> UIImage? {
        for id in [Shot.spinID(1), Shot.spinID(0)] {
            if let image = ImageFile.load(files.final(id), maxPixel: 300) ?? ImageFile.load(files.raw(id), maxPixel: 300) {
                return image
            }
        }
        return nil
    }
}

/// Where each file lives. Safe to use off the main thread.
struct CarFiles: Sendable {
    let folder: URL
    func raw(_ shot: String) -> URL { folder.appending(path: "raw/\(shot).heic") }
    func final(_ shot: String) -> URL { folder.appending(path: "final/\(shot).jpg") }
    var backdropPhoto: URL { folder.appending(path: "backdrop.heic") }
    func scan(_ kind: String) -> URL { folder.appending(path: "scans/\(kind).usdz") }
    func hasRaw(_ shot: String) -> Bool { FileManager.default.fileExists(atPath: raw(shot).path) }
    func hasFinal(_ shot: String) -> Bool { FileManager.default.fileExists(atPath: final(shot).path) }
    func hasScan(_ kind: String) -> Bool { FileManager.default.fileExists(atPath: scan(kind).path) }
}

enum ImageFile {
    /// Decodes at the size needed, upright, without loading the full 48MP photo.
    static func cgImage(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Small previews use the thumbnail the camera already stored, which is much faster.
        let key = maxPixel <= 320 ? kCGImageSourceCreateThumbnailFromImageIfAbsent : kCGImageSourceCreateThumbnailFromImageAlways
        let options: [CFString: Any] = [
            key: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static let cache = NSCache<NSString, UIImage>()

    static func load(_ url: URL, maxPixel: Int) -> UIImage? {
        guard maxPixel <= 320 else { return cgImage(url, maxPixel: maxPixel).map { UIImage(cgImage: $0) } }
        guard let changed = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else { return nil }
        let key = "\(url.path)|\(maxPixel)|\(changed.timeIntervalSince1970)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let image = cgImage(url, maxPixel: maxPixel).map({ UIImage(cgImage: $0) }) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}
