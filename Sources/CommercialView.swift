import SwiftUI
import UIKit

/// Gets the best photos and a written brief ready for an AI video tool.
struct CommercialView: View {
    @ObservedObject var car: Car
    @Environment(\.dismiss) private var dismiss
    @State private var length = 15
    @State private var tall = true
    @State private var style = "Clean and premium"
    @State private var line = ""
    @State private var pictures: [URL] = []
    @State private var preparing = true
    @State private var copied = false

    private let styles = ["Clean and premium", "Fun and upbeat", "Family road trip", "Night city"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Commercial") {
                    Picker("Length", selection: $length) {
                        ForEach([10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                    }
                    Picker("Shape", selection: $tall) {
                        Text("Tall, for Reels").tag(true)
                        Text("Wide").tag(false)
                    }
                    Picker("Style", selection: $style) { ForEach(styles, id: \.self) { Text($0).tag($0) } }
                    TextField("Ending line, such as your dealership name", text: $line, axis: .vertical)
                }
                Section("1. Copy the brief") {
                    Text(brief).font(.footnote).textSelection(.enabled)
                    Button(copied ? "Copied" : "Copy brief", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        UIPasteboard.general.string = brief
                        copied = true
                    }
                }
                Section {
                    if preparing {
                        ProgressView()
                    } else if pictures.isEmpty {
                        Text("Build the demo first, then come back here.")
                    } else {
                        ShareLink(items: pictures) {
                            Label("Share \(pictures.count) photos", systemImage: "square.and.arrow.up")
                        }
                    }
                } header: {
                    Text("2. Send the photos")
                } footer: {
                    Text("Share to the video app, or save the photos and upload them with the brief. Check every frame against the real car before posting.")
                }
            }
            .navigationTitle("Make commercial")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .onChange(of: brief) { _, _ in copied = false }
            .task {
                let files = car.files
                pictures = await Task.detached { CommercialPack.make(files: files) }.value
                preparing = false
            }
        }
    }

    private var brief: String {
        let list = pictures.map { "- " + $0.deletingPathExtension().lastPathComponent }.joined(separator: "\n")
        let ending = line.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        Make a realistic \(length)-second car commercial for the \(car.info.name). \
        \(tall ? "Vertical 9:16" : "Wide 16:9"). Style: \(style.lowercased()).

        Use my attached photos as the car. They are real photos of the exact vehicle:
        \(list)

        Rules:
        - Keep the car exactly as photographed. Don't change its shape, badges, grille, wheels, lights, paint color or interior.
        - Use the photos themselves as the shots, with smooth camera moves. Where there is a closed and an open photo of the same view, use them as the first and last frame.
        - If you use a video generator, show me each clip before you cut them together.
        - Don't show prices, mileage, offers or claims that I haven't given you.
        - Leave out any real people, and use music that is cleared for advertising.
        \(ending.isEmpty ? "- End on the front corner view." : "- End on the front corner view with this text: \(ending)")

        Start with a shot list for me to approve.
        """
    }
}

enum CommercialPack {
    /// Ten photos at most, in the order a commercial would use them. Open shots follow their closed match.
    private static let picks: [(id: String, name: String)] = [
        ("spin01", "Front corner"), ("lights", "Front corner, lights on"), ("spin00", "Front"),
        ("spin02", "Front side, doors closed"), ("doors", "Front side, doors open"),
        ("spin05", "Rear corner, trunk closed"), ("trunk", "Rear corner, trunk open"),
        ("spin03", "Side"), ("dash", "Dashboard"), ("front", "Front seats")
    ]

    static func make(files: CarFiles) -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appending(path: "commercial-\(files.folder.lastPathComponent)")
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var result: [URL] = []
        for pick in picks where files.hasFinal(pick.id) {
            let target = folder.appending(path: String(format: "%02d ", result.count + 1) + pick.name + ".jpg")
            if (try? FileManager.default.copyItem(at: files.final(pick.id), to: target)) != nil { result.append(target) }
        }
        return result
    }
}
