import SwiftUI

@main
struct CarStudioApp: App {
    @StateObject private var library = Library()
    var body: some Scene {
        WindowGroup {
            HomeView().environmentObject(library)
        }
    }
}

struct HomeView: View {
    @EnvironmentObject var library: Library
    @State private var naming = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(library.cars) { car in
                    NavigationLink {
                        CarView(car: car)
                    } label: {
                        CarRow(car: car)
                    }
                }
                .onDelete { library.delete(at: $0) }
            }
            .overlay {
                if library.cars.isEmpty {
                    ContentUnavailableView("No cars yet", systemImage: "car.side",
                                           description: Text("Add a car, then follow the shot list."))
                }
            }
            .navigationTitle("Car Studio")
            .toolbar {
                Button { newName = ""; naming = true } label: { Label("Add car", systemImage: "plus") }
            }
            .alert("Name this car", isPresented: $naming) {
                TextField("2027 Rogue Hybrid", text: $newName)
                Button("Add") { library.add(name: newName.isEmpty ? "New car" : newName) }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

struct CarRow: View {
    @ObservedObject var car: Car
    var body: some View {
        HStack(spacing: 14) {
            Group {
                if let image = car.thumbnail() {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "car.side").foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 60)
            .background(.quaternary)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading) {
                Text(car.info.name).font(.headline)
                Text("\(car.shotCount) of \(Shot.all.count) photos").foregroundStyle(.secondary)
            }
        }
    }
}
