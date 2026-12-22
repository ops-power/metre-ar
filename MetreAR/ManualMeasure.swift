import SwiftUI

/// Ajout d'une mesure ou d'un volume de matériel au clavier, sans caméra.
struct ManualMeasureForm: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID

    enum Shape: String, CaseIterable, Identifiable {
        case rectangle = "Rectangle", circle = "Cercle", volume = "Volume connu"
        var id: String { rawValue }
    }

    @State private var name = ""
    @State private var shape: Shape = .rectangle
    @State private var imperial = UnitPref.current == .imperial
    @State private var length = ""
    @State private var width = ""
    @State private var depth = ""
    @State private var directVolume = ""
    @State private var materialID = 4
    @State private var humidity = 1
    @State private var waste: Double = 10
    @State private var swellMode: SwellMode = .auto
    @Environment(\.dismiss) private var dismiss

    private func num(_ s: String) -> Double? {
        guard let v = Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)), v > 0 else { return nil }
        return v
    }
    /// Longueurs : m ou pi. Épaisseur : cm ou po.
    private var lenM: Double? { num(length).map { imperial ? $0 * U.ft : $0 } }
    private var widM: Double? { num(width).map { imperial ? $0 * U.ft : $0 } }
    private var depM: Double? { num(depth).map { imperial ? $0 * U.inch : $0 / 100 } }

    private var area: Double? {
        switch shape {
        case .rectangle: if let l = lenM, let w = widM { return l * w }
        case .circle: if let d = lenM { return Double.pi * d * d / 4 }
        case .volume: return nil
        }
        return nil
    }
    private var perimeter: Double {
        switch shape {
        case .rectangle: return 2 * ((lenM ?? 0) + (widM ?? 0))
        case .circle: return Double.pi * (lenM ?? 0)
        case .volume: return 0
        }
    }
    private var volume: Double? {
        if shape == .volume { return num(directVolume).map { imperial ? $0 * U.yd3 : $0 } }
        guard let a = area, let d = depM else { return nil }
        return a * d
    }
    private var order: Double? { volume.map { $0 * (1 + swellMode.percent(material: material, manual: waste) / 100) } }
    private var material: Material { materials[materialID] }
    private var tonnes: Double? {
        let d = material.density(humidity)
        guard let o = order, d > 0 else { return nil }
        return o * d
    }

    var body: some View {
        NavigationStack {
            KeyboardForm {
                Section {
                    TextField("Nom (ex. Gravier entrée)", text: $name)
                    Picker("Forme", selection: $shape) {
                        ForEach(Shape.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Unités", selection: $imperial) {
                        Text("Métrique").tag(false)
                        Text("Impérial").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                Section("Dimensions") {
                    switch shape {
                    case .rectangle:
                        field("Longueur", $length, imperial ? "pi" : "m")
                        field("Largeur", $width, imperial ? "pi" : "m")
                        field("Épaisseur / profondeur", $depth, imperial ? "po" : "cm")
                    case .circle:
                        field("Diamètre", $length, imperial ? "pi" : "m")
                        field("Épaisseur / profondeur", $depth, imperial ? "po" : "cm")
                    case .volume:
                        field("Volume", $directVolume, imperial ? "vg³" : "m³")
                    }
                }
                Section("Matériau") {
                    Picker("Matériau", selection: $materialID) {
                        ForEach(materials) { Text($0.name).tag($0.id) }
                    }
                    Picker("Humidité", selection: $humidity) {
                        ForEach(humidityLevels.indices, id: \.self) { Text(humidityLevels[$0]).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Foisonnement", selection: $swellMode) {
                        ForEach(SwellMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if swellMode == .manual {
                        Stepper("Foisonnement : \(Int(waste)) %", value: $waste, in: 0...80, step: 5)
                    } else {
                        row("Foisonnement appliqué", swellMode == .auto
                            ? "\(Int(material.swell)) % (moyenne : \(material.name.lowercased()))" : "0 %")
                    }
                }
                Section("Résultat") {
                    if let a = area { row("Aire", Fmt.A(a, imperial ? .imperial : .metric)) }
                    row("Volume", volume.map { Fmt.V($0, imperial ? .imperial : .metric) } ?? "–")
                    row("À commander", order.map { Fmt.V($0, imperial ? .imperial : .metric) } ?? "–")
                    if let t = tonnes { row("Poids approx.", "≈ \(Fmt.num(t, 1)) t") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button { hideKeyboard(); dismiss() } label: { Text("Annuler").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    Button { hideKeyboard(); save() } label: { Text("Ajouter").fontWeight(.semibold).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .disabled(volume == nil)
                }
                .controlSize(.large)
                .padding()
                .background(.bar)
            }
            .navigationTitle("Saisie manuelle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Ajouter", action: save).disabled(volume == nil) }
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).monospacedDigit().foregroundStyle(.secondary) }
    }

    private func save() {
        guard let v = volume, let o = order else { return }
        let a = area ?? 0
        var m = SavedMeasure(
            name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "\(shape.rawValue) (saisie)" : name,
            date: .now, area: a, perimeter: perimeter,
            depth: shape == .volume ? 0 : (depM ?? 0), volume: v, order: o,
            material: material.id == 0 ? material.name : "\(material.name), humidité \(humidityLevels[humidity].lowercased())",
            tonnes: tonnes ?? 0)
        m.kind = "manuel"
        // Contour pour le plan à l'échelle
        switch shape {
        case .rectangle:
            if let l = lenM, let w = widM { m.outline = [.init(x: 0, z: 0), .init(x: l, z: 0), .init(x: l, z: w), .init(x: 0, z: w)] }
        case .circle:
            if let d = lenM {
                m.outline = (0..<48).map { i in
                    let t = Double(i) / 48 * 2 * Double.pi
                    return PlanPoint(x: d / 2 * cos(t), z: d / 2 * sin(t))
                }
            }
        case .volume: break
        }
        store.add(m, to: projectID)
        if material.id != 0, let t = tonnes, t > 0 {
            store.addLoad(MaterialLoad(material: material.name, group: material.group, tonnes: t, volume: o,
                                       note: m.name, source: "saisie"), to: projectID)
        }
        dismiss()
    }
}
