import SwiftUI

let jaune = Color(red: 1, green: 0.83, blue: 0)

struct ContentView: View {
    @StateObject private var model = MeasureModel()
    @StateObject private var store = ClientStore()
    @State private var showResults = false
    @State private var showProject = false

    var body: some View {
        ZStack {
            ARViewContainer(model: model).ignoresSafeArea()

            // Cotes affichées sur les segments
            ZStack {
                ForEach(model.labels) { l in
                    Text(l.text)
                        .font(.subheadline.weight(.bold)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(l.color, in: Capsule())
                        .foregroundStyle(.black)
                        .position(l.point)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)

            Reticle(active: model.hasTarget, live: model.liveText)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 8) {
                topBar
                Spacer()
                bottomBar
            }
            .padding()
        }
        .sheet(isPresented: $showResults) { ResultsView(model: model, store: store) }
        .sheet(isPresented: $showProject) { ClientsView(store: store) }
    }

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack {
                Picker("Mode", selection: $model.mode) {
                    ForEach(MeasureMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Picker("Unités", selection: $model.imperial) {
                    Text("m").tag(false)
                    Text("pi").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 90)
            }
            Text(model.status.isEmpty ? model.instruction : model.status)
                .font(.footnote.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.black.opacity(0.7), in: Capsule())
                .foregroundStyle(model.status.isEmpty ? .white : jaune)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            if model.mode == .scan && model.basePoints.count >= 3 {
                Button { model.computeScan() } label: {
                    Label(model.computing ? "Calcul…" : (model.scan == nil ? "Calculer le volume" : "Recalculer"),
                          systemImage: "cube.transparent")
                        .font(.headline)
                        .padding(.horizontal, 20).padding(.vertical, 12)
                        .background(jaune, in: Capsule())
                        .foregroundStyle(.black)
                }
                .disabled(model.computing || !model.hasLiDAR)
            }
            Button { showResults = true } label: {
                HStack(spacing: 0) {
                    stat("Aire", model.area > 0 ? Fmt.area(model.area, imperial: model.imperial) : "–")
                    stat("Périmètre", model.perimeter > 0 ? Fmt.len(model.perimeter, imperial: model.imperial) : "–")
                    stat(model.mode == .scan ? "H. moy." : "Prof.", model.depth.map { Fmt.len($0, imperial: model.imperial) } ?? "–")
                    stat("Volume", model.volume.map { Fmt.vol($0, imperial: model.imperial) } ?? "–")
                }
                .padding(.vertical, 10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)

            HStack {
                circleButton("arrow.uturn.backward", "Annuler le dernier point") { model.undo() }
                circleButton("trash", "Tout effacer") { model.reset() }
                Spacer()
                Button { model.addPoint() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 34, weight: .bold))
                        .frame(width: 78, height: 78)
                        .background(model.hasTarget ? jaune : .gray, in: Circle())
                        .foregroundStyle(.black)
                }
                .disabled(!model.hasTarget)
                .accessibilityLabel("Poser un point")
                Spacer()
                circleButton("list.bullet.rectangle", "Résultats") { showResults = true }
                circleButton("person.2", "Clients et projets") { showProject = true }
            }
        }
    }

    private func stat(_ t: String, _ v: String) -> some View {
        VStack(spacing: 2) {
            Text(t).font(.caption2).foregroundStyle(.secondary)
            Text(v).font(.subheadline.weight(.bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
    }

    private func circleButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .frame(width: 50, height: 50)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }
}

struct Reticle: View {
    let active: Bool
    let live: String?

    var body: some View {
        ZStack {
            Circle().stroke(active ? jaune : .white.opacity(0.5), lineWidth: 3).frame(width: 36, height: 36)
            Circle().fill(active ? jaune : .white.opacity(0.5)).frame(width: 6, height: 6)
            if let live, active {
                Text(live)
                    .font(.headline).monospacedDigit()
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(.black.opacity(0.75), in: Capsule())
                    .foregroundStyle(jaune)
                    .offset(y: -46)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ResultsView: View {
    @ObservedObject var model: MeasureModel
    @ObservedObject var store: ClientStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(model.mode == .scan ? "Base du tas" : "Mesures") {
                    row("Points", "\(model.mode == .scan ? model.basePoints.count : model.contour.count)")
                    row("Périmètre", Fmt.len(model.perimeter, imperial: model.imperial))
                    row("Aire (en plan)", Fmt.area(model.area, imperial: model.imperial))
                }
                if model.mode == .scan {
                    Section {
                        if let s = model.scan {
                            row("Hauteur maximale", Fmt.len(s.maxHeight, imperial: model.imperial))
                            row("Hauteur moyenne", model.depth.map { Fmt.len($0, imperial: model.imperial) } ?? "–")
                            row("Couverture du scan", "\(Int((s.coverage * 100).rounded())) %")
                            if s.coverage < 0.6 {
                                Text("Scan incomplet : faites un autre tour du tas en visant le dessus, puis Recalculer.")
                                    .foregroundStyle(.orange)
                            }
                        } else {
                            Text("Posez la base, tournez autour du tas, puis touchez « Calculer le volume ».")
                                .foregroundStyle(.secondary)
                        }
                        Button(model.computing ? "Calcul…" : "Calculer le volume") { model.computeScan() }
                            .disabled(model.basePoints.count < 3 || model.computing)
                    } header: { Text("Scan LiDAR") }
                } else {
                Section {
                    Toggle("Entrer la profondeur à la main", isOn: $model.manualDepthOn)
                    if model.manualDepthOn {
                        TextField(model.imperial ? "Profondeur en pouces" : "Profondeur en cm", text: $model.manualDepthText)
                            .keyboardType(.decimalPad)
                    } else {
                        ForEach(Array(model.depthReadings.enumerated()), id: \.offset) { i, d in
                            row("Point de fond \(i + 1)", Fmt.len(d, imperial: model.imperial))
                        }
                        if model.depthReadings.isEmpty {
                            Text("Mode Profondeur : visez le fond et posez un ou plusieurs points.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    row("Profondeur moyenne", model.depth.map { Fmt.len($0, imperial: model.imperial) } ?? "–")
                } header: { Text("Profondeur") }
                }

                Section("Quantités") {
                    row("Volume", model.volume.map { "\(Fmt.vol($0, imperial: model.imperial)) · \(Fmt.yd3($0))" } ?? "–")
                    Stepper("Pertes / foisonnement : \(Int(model.wastePct)) %", value: $model.wastePct, in: 0...50, step: 5)
                    Picker("Matériau", selection: $model.materialID) {
                        ForEach(materials) { m in Text(m.name).tag(m.id) }
                    }
                    Picker("Humidité", selection: $model.humidity) {
                        ForEach(humidityLevels.indices, id: \.self) { Text(humidityLevels[$0]).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if model.material.density(model.humidity) > 0 {
                        row("Masse volumique", "≈ \(Fmt.num(model.material.density(model.humidity), 2)) t/m³")
                    }
                    row("À commander", model.orderVolume.map { "\(Fmt.num($0)) m³ · \(Fmt.yd3($0))" } ?? "–")
                    if let t = model.tonnes { row("Poids approx.", "\(Fmt.num(t, 1)) t") }
                }

                Section {
                    Picker("Projet", selection: $store.activeProjectID) {
                        Text("Aucun (non classé)").tag(UUID?.none)
                        ForEach(store.allProjects, id: \.project.id) { item in
                            Text("\(item.project.number) · \(item.client.name)").tag(Optional(item.project.id))
                        }
                    }
                    TextField("Nom (ex. Fosse septique)", text: $name)
                    Button("Enregistrer dans le projet", action: save)
                        .disabled(model.volume == nil)
                } footer: {
                    Text("Enregistré dans le projet choisi, avec une photo et le contour pour le plan à l'échelle. Aire calculée à l'horizontale. Densités approximatives, à confirmer avec le fournisseur.")
                }
            }
            .navigationTitle("Résultats")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { dismiss() } } }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).monospacedDigit().foregroundStyle(.secondary) }
    }

    private func save() {
        guard let v = model.volume, let d = model.depth, let o = model.orderVolume else { return }
        let count = (store.project(store.activeProjectID)?.project.measures.count ?? 0) + 1
        var item = SavedMeasure(
            name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Section \(count)" : name,
            date: .now, area: model.area, perimeter: model.perimeter, depth: d,
            volume: v, order: o,
            material: model.material.id == 0 ? model.material.name
                : "\(model.material.name), humidité \(humidityLevels[model.humidity].lowercased())",
            tonnes: model.tonnes ?? 0)
        // Contour vu en plan, relatif au premier point, pour le plan à l'échelle
        let pts = model.mode == .scan ? model.basePoints : model.contour
        let origin = pts.first ?? .zero
        item.kind = model.mode == .scan ? "scan" : "contour"
        item.outline = pts.map { PlanPoint(x: Double($0.x - origin.x), z: Double($0.z - origin.z)) }
        if model.mode == .scan {
            item.maxHeight = model.scan?.maxHeight
        } else if !model.manualDepthOn {
            item.depthMarks = zip(model.depthPoints, model.depthReadings).map {
                DepthMark(x: Double($0.0.x - origin.x), z: Double($0.0.z - origin.z), d: $0.1)
            }
        }
        let saved = item
        model.snapshot { img in
            var it = saved
            it.photo = img.flatMap { store.savePhoto($0) }
            store.add(it)
            model.reset()
            dismiss()
        }
    }
}
