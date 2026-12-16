import Foundation

/// One photo in the shot list.
struct Shot: Identifiable, Hashable {
    let id: String
    let title: String
    let tip: String
    /// The closed photo taken from the same spot. It shows as a ghost in the camera.
    var base: String? = nil
    var isInterior = false

    var spinIndex: Int? { id.hasPrefix("spin") ? Int(id.dropFirst(4)) : nil }

    static let spinCount = 12
    static func spinID(_ i: Int) -> String { String(format: "spin%02d", i) }

    private static let spots = [
        "Front, straight on", "Front corner, driver side", "Front side, driver side",
        "Side, driver side", "Rear side, driver side", "Rear corner, driver side",
        "Rear, straight on", "Rear corner, passenger side", "Rear side, passenger side",
        "Side, passenger side", "Front side, passenger side", "Front corner, passenger side"
    ]

    /// Matched shots come straight after their base photo, so the phone never has to move back.
    static let all: [Shot] = {
        var list: [Shot] = []
        for i in 0..<spinCount {
            list.append(Shot(id: spinID(i), title: spots[i],
                             tip: "Everything closed, lights off. Keep the whole car in frame and the same size each time."))
            switch i {
            case 1:
                list.append(Shot(id: "lights", title: "Lights on",
                                 tip: "Don't move the phone. Turn the headlights on.", base: spinID(1)))
                list.append(Shot(id: "hood", title: "Hood open",
                                 tip: "Don't move the phone. Lights off, open only the hood.", base: spinID(1)))
            case 2:
                list.append(Shot(id: "doors", title: "Doors open",
                                 tip: "Don't move the phone. Open only the doors.", base: spinID(2)))
            case 5:
                list.append(Shot(id: "trunk", title: "Trunk open",
                                 tip: "Don't move the phone. Open only the trunk.", base: spinID(5)))
            default: break
            }
        }
        list.append(Shot(id: "dash", title: "Dashboard",
                         tip: "From the middle of the back seat. Tap 0.5x to fit it all in.", isInterior: true))
        list.append(Shot(id: "front", title: "Front seats",
                         tip: "From the open driver door. Tap 0.5x.", isInterior: true))
        list.append(Shot(id: "rear", title: "Back seats",
                         tip: "From an open rear door. Tap 0.5x.", isInterior: true))
        list.append(Shot(id: "cargo", title: "Cargo area",
                         tip: "From behind, trunk open.", isInterior: true))
        return list
    }()

    static func find(_ id: String) -> Shot? { all.first { $0.id == id } }
}

/// A button in the finished demo.
struct Part: Identifiable {
    let id: String
    let title: String
    static let all = [Part(id: "doors", title: "Doors"), Part(id: "trunk", title: "Trunk"),
                      Part(id: "hood", title: "Hood"), Part(id: "lights", title: "Lights")]
}

enum Backdrop: String, Codable, CaseIterable, Identifiable {
    case white, gray, dark, sunset, photo, original
    var id: String { rawValue }
    var title: String {
        switch self {
        case .white: return "White studio"
        case .gray: return "Gray studio"
        case .dark: return "Dark showroom"
        case .sunset: return "Sunset"
        case .photo: return "My photo"
        case .original: return "Real background"
        }
    }
}
