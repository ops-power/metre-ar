import SwiftUI

let jaune = Color(red: 1, green: 0.83, blue: 0)

struct ContentView: View {
    @StateObject private var model = MeasureModel()
    @StateObject private var store = ProjectStore()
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
        .sheet(isPresented: $showProject) { ProjectView(store: store) }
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
                circleButton("folder", "Projet") { showProject = true }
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
    @ObservedObject var store: ProjectStore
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
                    TextField("Nom (ex. Fosse septique)", text: $name)
                    Button("Enregistrer dans le projet", action: save)
                        .disabled(model.volume == nil)
                } footer: {
                    Text("Une photo de la vue caméra est jointe. Aire calculée à l'horizontale. Densités approximatives, à confirmer avec le fournisseur.")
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
        let item = SavedMeasure(
            name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Section \(store.items.count + 1)" : name,
            date: .now, area: model.area, perimeter: model.perimeter, depth: d,
            volume: v, order: o,
            material: model.material.id == 0 ? model.material.name
                : "\(model.material.name), humidité \(humidityLevels[model.humidity].lowercased())", tonnes: model.tonnes ?? 0)
        model.snapshot { img in
            var it = item
            it.photo = img.flatMap { store.savePhoto($0) }
            store.items.append(it)
            model.reset()
            dismiss()
        }
    }
}

struct ProjectView: View {
    @ObservedObject var store: ProjectStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if store.items.isEmpty {
                    Text("Aucune section. Mesurez une zone puis « Enregistrer dans le projet ».")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.items) { it in
                    HStack(alignment: .top, spacing: 12) {
                        if let img = store.image(it.photo) {
                            Image(uiImage: img).resizable().scaledToFill()
                                .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(it.name).font(.headline)
                            Text("\(it.material) · \(it.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption).foregroundStyle(.secondary)
                            Text("\(Fmt.num(it.area)) m² × \(Fmt.num(it.depth * 100, 1)) cm = \(Fmt.num(it.volume)) m³")
                                .font(.subheadline).monospacedDigit()
                            Text("Commande \(Fmt.num(it.order)) m³ · \(Fmt.yd3(it.order))" + (it.tonnes > 0 ? " · ≈ \(Fmt.num(it.tonnes, 1)) t" : ""))
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                        }
                    }
                }
                .onDelete { store.delete(at: $0) }

                if !store.items.isEmpty {
                    Section("Total") {
                        HStack { Text("Aire"); Spacer(); Text("\(Fmt.num(store.totalArea)) m²") }
                        HStack { Text("Volume"); Spacer(); Text("\(Fmt.num(store.totalVolume)) m³") }
                        HStack { Text("À commander").bold(); Spacer(); Text("\(Fmt.num(store.totalOrder)) m³ · \(Fmt.yd3(store.totalOrder))").bold() }
                    }
                    .monospacedDigit()
                }
            }
            .navigationTitle("Projet")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: store.summary) { Label("Partager", systemImage: "square.and.arrow.up") }
                        .disabled(store.items.isEmpty)
                }
            }
        }
    }
}
