import SwiftUI

struct SavedMeasure: Identifiable, Codable {
    var id = UUID()
    var name: String
    var date: Date
    var area: Double
    var perimeter: Double
    var depth: Double
    var volume: Double
    var order: Double
    var material: String
    var tonnes: Double
    var photo: String?
}

/// Projet enregistré sur le téléphone (Documents/projet.json + photos JPEG).
@MainActor
final class ProjectStore: ObservableObject {
    @Published var items: [SavedMeasure] = [] {
        didSet { persist() }
    }

    private let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var file: URL { dir.appendingPathComponent("projet.json") }

    init() {
        if let d = try? Data(contentsOf: file),
           let v = try? JSONDecoder().decode([SavedMeasure].self, from: d) {
            items = v
        }
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: file, options: .atomic) }
    }

    func savePhoto(_ img: UIImage) -> String? {
        guard let d = img.jpegData(compressionQuality: 0.7) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do { try d.write(to: dir.appendingPathComponent(name)); return name } catch { return nil }
    }

    func image(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(name).path)
    }

    func delete(at offsets: IndexSet) {
        for i in offsets {
            if let p = items[i].photo { try? FileManager.default.removeItem(at: dir.appendingPathComponent(p)) }
        }
        items.remove(atOffsets: offsets)
    }

    var totalVolume: Double { items.map(\.volume).reduce(0, +) }
    var totalOrder: Double { items.map(\.order).reduce(0, +) }
    var totalArea: Double { items.map(\.area).reduce(0, +) }

    var summary: String {
        let lines = items.map {
            "\($0.name) (\($0.material)) : aire \(Fmt.num($0.area)) m², prof. \(Fmt.num($0.depth * 100, 1)) cm, volume \(Fmt.num($0.volume)) m³, commande \(Fmt.num($0.order)) m³ (\(Fmt.yd3($0.order)))"
        }
        return (lines + ["TOTAL : \(Fmt.num(totalVolume)) m³, commande \(Fmt.num(totalOrder)) m³ (\(Fmt.yd3(totalOrder)))"])
            .joined(separator: "\n")
    }
}
