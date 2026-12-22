import SwiftUI

let jaune = Color(red: 1, green: 0.83, blue: 0)

/// Écran de mesure : ouvert depuis un projet pour une seule tâche, puis fermé.
/// La caméra et la réalité augmentée ne tournent que pendant qu'il est affiché.
struct MeasureView: View {
    @StateObject private var model: MeasureModel
    @ObservedObject var store: ClientStore
    let projectID: UUID?
    var onSwitch: ((CaptureKind) -> Void)?
    @State private var showResults = false
    @Environment(\.dismiss) private var dismiss

    init(task: MeasureTask, store: ClientStore, projectID: UUID?, onSwitch: ((CaptureKind) -> Void)? = nil) {
        _model = StateObject(wrappedValue: MeasureModel(task: task))
        _store = ObservedObject(wrappedValue: store)
        self.projectID = projectID
        self.onSwitch = onSwitch
    }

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

            Reticle(active: model.hasTarget, live: model.liveText, progress: model.sampling,
                    color: QualityGauge.color(model.quality.score))
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 8) {
                topBar
                Spacer()
                bottomBar
            }
            .padding()
        }
        .onAppear { if let projectID { store.activeProjectID = projectID } }
        .onDisappear { model.detach() }
        .sheet(isPresented: $showResults) {
            ResultsView(model: model, store: store, fixedProject: projectID != nil, onSaved: { dismiss() })
        }
    }

    /// Une seule consigne à la fois : problème de suivi, sinon conseil de qualité, sinon étape suivante.
    private var guide: (text: String, warn: Bool) {
        if !model.status.isEmpty { return (model.status, true) }
        if model.hasTarget && model.quality.score < 80 { return (model.quality.hint, true) }
        return (model.instruction, false)
    }

    /// Valeur principale affichée en bas : volume, sinon aire, sinon dernière longueur.
    private var mainValue: (label: String, value: String)? {
        if model.mode == .height {
            return model.heightReadings.last.map { ("Hauteur", Fmt.S($0, model.units)) }
        }
        if let v = model.volume { return ("Volume", Fmt.V(v, model.units)) }
        if model.area > 0 { return ("Aire", Fmt.area(model.area, imperial: model.imperial)) }
        if model.perimeter > 0 { return ("Longueur", Fmt.S(model.perimeter, model.units)) }
        return nil
    }

    private var topBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                roundButton("xmark", "Fermer la mesure", size: 46) { model.detach(); dismiss() }
                Spacer(minLength: 4)
                if let onSwitch {
                    ModeStrip(current: CaptureKind(task: model.task), onSwitch: onSwitch)
                }
                Spacer(minLength: 4)
                Menu {
                    Picker("Unités", selection: $model.units) {
                        ForEach(UnitPref.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Button(role: .destructive) { model.reset() } label: { Label("Tout effacer", systemImage: "trash") }
                    Button { model.detach(); dismiss() } label: { Label("Quitter la mesure", systemImage: "xmark.circle") }
                } label: {
                    Image(systemName: "ellipsis").font(.headline).frame(width: 40, height: 40)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel("Options")
            }
            if model.task.modes.count > 1 {
                Picker("Étape", selection: $model.mode) {
                    ForEach(model.task.modes) { Text($0 == .contour ? "Contour" : "Profondeur").tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
            }
            HStack(spacing: 8) {
                Circle().fill(model.hasTarget ? QualityGauge.color(model.quality.score) : Color.gray).frame(width: 10, height: 10)
                if model.hasTarget { Text("\(model.quality.score) %").font(.footnote.weight(.bold)).monospacedDigit() }
                Text(guide.text).font(.footnote.weight(.semibold)).lineLimit(2)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.black.opacity(0.6), in: Capsule())
            .foregroundStyle(guide.warn ? jaune : .white)
            .animation(.easeInOut(duration: 0.2), value: guide.text)
            if model.mode == .scan && model.basePoints.count >= 3 {
                HStack(spacing: 3) {
                    ForEach(0..<12, id: \.self) { i in
                        Capsule().fill(i < model.scanSectors.count ? Color.green : Color.white.opacity(0.3)).frame(width: 14, height: 5)
                    }
                }
                .padding(6).background(.black.opacity(0.5), in: Capsule())
                .accessibilityLabel("Tour du tas : \(model.scanSectors.count) sur 12")
            }
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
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
            if let mv = mainValue {
                Button { showResults = true } label: {
                    VStack(spacing: 0) {
                        Text(mv.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(mv.value).font(.system(.title2, design: .rounded).weight(.bold)).monospacedDigit()
                    }
                    .padding(.horizontal, 22).padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
            HStack {
                roundButton("arrow.uturn.backward", "Annuler le dernier point", size: 54) { model.undo() }
                Spacer()
                Button { model.addPoint() } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 34, weight: .bold))
                        .frame(width: 80, height: 80)
                        .background(model.hasTarget ? jaune : .gray, in: Circle())
                        .overlay(Circle().stroke(model.hasTarget ? QualityGauge.color(model.quality.score) : .clear, lineWidth: 5).padding(-6))
                        .foregroundStyle(.black)
                }
                .disabled(!model.hasTarget || model.sampling != nil)
                .accessibilityLabel("Poser un point")
                Spacer()
                Button { showResults = true } label: {
                    Image(systemName: "checkmark")
                        .font(.title3.weight(.bold))
                        .frame(width: 54, height: 54)
                        .background(model.canSave ? AnyShapeStyle(jaune) : AnyShapeStyle(.ultraThinMaterial), in: Circle())
                        .foregroundStyle(model.canSave ? .black : .primary)
                }
                .accessibilityLabel("Terminer")
            }
        }
    }

    private func roundButton(_ icon: String, _ label: String, size: CGFloat = 40, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(size > 44 ? .title3.weight(.semibold) : .headline)
                .frame(width: size, height: size)
                .background(.ultraThinMaterial, in: Circle())
                .contentShape(Rectangle().inset(by: -8))      // zone de toucher plus grande
        }
        .accessibilityLabel(label)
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

/// Jauge de qualité de la prise de données : 0 à 100 %, couleur et conseil.
struct QualityGauge: View {
    let quality: QualityResult
    var sectors: Int?          // scan de tas : côtés vus sur 12

    static func color(_ s: Int) -> Color { s >= 80 ? .green : (s >= 55 ? .orange : .red) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Qualité \(quality.score) % · \(quality.level)").font(.caption.weight(.bold))
                Spacer()
                Text("± \(Fmt.S(quality.sigma))").font(.caption.monospacedDigit())
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25))
                    Capsule().fill(Self.color(quality.score)).frame(width: g.size.width * CGFloat(quality.score) / 100)
                }
            }
            .frame(height: 8)
            .animation(.easeOut(duration: 0.25), value: quality.score)
            Text(quality.hint).font(.caption2)
            if let sectors {
                HStack(spacing: 3) {
                    Text("Tour du tas").font(.caption2.weight(.semibold))
                    ForEach(0..<12, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2).fill(i < sectors ? Color.green : Color.white.opacity(0.3)).frame(width: 12, height: 6)
                    }
                    Text("\(sectors)/12").font(.caption2.monospacedDigit())
                }
            }
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .frame(maxWidth: 360)
        .accessibilityElement(children: .combine)
    }
}

struct Reticle: View {
    let active: Bool
    let live: String?
    var progress: Double? = nil
    var color: Color = jaune

    var body: some View {
        ZStack {
            Circle().stroke(active ? color : .white.opacity(0.5), lineWidth: 3).frame(width: 36, height: 36)
            Circle().fill(active ? color : .white.opacity(0.5)).frame(width: 6, height: 6)
            if let progress {
                Circle().trim(from: 0, to: progress).stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 48, height: 48).rotationEffect(.degrees(-90))
                Text("Stabilisation…").font(.caption2.weight(.semibold)).padding(4)
                    .background(.black.opacity(0.6), in: Capsule()).foregroundStyle(.white).offset(y: 42)
            }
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
    var fixedProject = false
    var onSaved: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saving = false

    var body: some View {
        NavigationStack {
            KeyboardForm {
                if model.mode == .height {
                    Section("Hauteurs mesurées") {
                        if model.heightReadings.isEmpty {
                            Text("Posez deux points (bas puis haut) pour chaque hauteur.").foregroundStyle(.secondary)
                        }
                        ForEach(Array(model.heightReadings.enumerated()), id: \.offset) { i, h in
                            row("Hauteur \(i + 1)", Fmt.S(h, model.units))
                        }
                        if model.heightReadings.count > 1 {
                            row("Moyenne", Fmt.S(model.heightReadings.reduce(0, +) / Double(model.heightReadings.count), model.units))
                            row("Maximum", Fmt.S(model.heightReadings.max() ?? 0, model.units))
                        }
                    }
                } else {
                // Résultat principal en gros ; la fiabilité se déplie au besoin
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(headline.value).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                            Spacer()
                            if let q = model.measureQuality {
                                Text("\(q) %").font(.subheadline.weight(.bold))
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background(QualityGauge.color(q).opacity(0.18), in: Capsule())
                                    .foregroundStyle(QualityGauge.color(q))
                            }
                        }
                        Text(headline.label).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    if let q = model.measureQuality {
                        DisclosureGroup("Fiabilité") {
                            if let s = model.measureSigma {
                                LabeledContent("Précision par point", value: "± \(Fmt.S(s, model.units))")
                                if model.mode == .contour || model.mode == .depth, model.contour.count >= 3 {
                                    LabeledContent("Aire", value: "± \(Fmt.A(Quality.areaSigma(model.planContour.points, sigma: s), model.units))")
                                }
                            }
                            Text(q < 55 ? "Fiabilité faible : reprenez les points plus près et immobile."
                                 : "Selon la distance, la stabilité, l'éclairage et la confiance du LiDAR à chaque point.")
                                .font(.caption).foregroundStyle(q < 55 ? .red : .secondary)
                        }
                    }
                }
                Section(model.mode == .scan ? "Base du tas" : "Mesures") {
                    row("Points", "\(model.mode == .scan ? model.basePoints.count : model.contour.count)")
                    row("Périmètre", Fmt.S(model.perimeter, model.units))
                    row("Aire (en plan)", Fmt.area(model.area, imperial: model.imperial))
                    if model.mode != .scan && model.contour.count >= 3 {
                        Toggle("Équerrer les coins (±8°)", isOn: $model.squareCorners)
                        if model.squareCorners {
                            let pc = model.planContour
                            Text(pc.fixed == 0 ? "Tous les coins sont déjà d'équerre."
                                 : "\(pc.fixed) coin\(pc.fixed > 1 ? "s" : "") redressé\(pc.fixed > 1 ? "s" : "") à 90°. Aire sans équerrage : \(Fmt.area(model.rawArea, imperial: model.imperial)).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if model.mode == .scan {
                    Section {
                        if let s = model.scan {
                            row("Hauteur maximale", Fmt.S(s.maxHeight, model.units))
                            row("Hauteur moyenne", model.depth.map { Fmt.S($0, model.units) } ?? "–")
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
                        TextField(model.units == .imperial ? "Profondeur en pouces" : (model.units == .mm ? "Profondeur en mm" : "Profondeur en cm"), text: $model.manualDepthText)
                            .keyboardType(.decimalPad)
                    } else {
                        ForEach(Array(model.depthReadings.enumerated()), id: \.offset) { i, d in
                            row("Point de fond \(i + 1)", Fmt.S(d, model.units))
                        }
                        if model.depthReadings.isEmpty {
                            Text("Mode Profondeur : visez le fond et posez un ou plusieurs points.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    row("Profondeur moyenne", model.depth.map { Fmt.S($0, model.units) } ?? "–")
                } header: { Text("Profondeur") }
                }

                if !model.usesMaterial {
                    Section("Volume") {
                        row("Volume", model.volume.map { "\(Fmt.vol($0, imperial: model.imperial)) · \(Fmt.yd3($0))" }
                            ?? "– (ajoutez une profondeur pour l'obtenir)")
                    }
                } else {
                Section("Volume de matériel") {
                    row("Volume", model.volume.map { "\(Fmt.vol($0, imperial: model.imperial)) · \(Fmt.yd3($0))" } ?? "–")
                    Picker("Matériau", selection: $model.materialID) {
                        ForEach(materials) { m in Text(m.name).tag(m.id) }
                    }
                    Picker("Humidité", selection: $model.humidity) {
                        ForEach(humidityLevels.indices, id: \.self) { Text(humidityLevels[$0]).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Foisonnement", selection: $model.swellMode) {
                        ForEach(SwellMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if model.swellMode == .manual {
                        Stepper("Foisonnement : \(Int(model.wastePct)) %", value: $model.wastePct, in: 0...80, step: 5)
                    } else {
                        row("Foisonnement appliqué", model.swellMode == .auto
                            ? "\(Int(model.material.swell)) % (moyenne : \(model.material.name.lowercased()))" : "0 %")
                    }
                    if model.material.density(model.humidity) > 0 {
                        row("Masse volumique", "≈ \(Fmt.num(model.material.density(model.humidity), 2)) t/m³")
                    }
                    row("À commander", model.orderVolume.map { Fmt.V($0, model.units) } ?? "–")
                    if let t = model.tonnes { row("Poids approx.", "\(Fmt.num(t, 1)) t") }
                    Text("Le foisonnement convertit un volume en place (sol non excavé) en volume en vrac (camion). Un tas déjà excavé est déjà foisonné : choisissez « Aucun » pour son volume réel.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                }
                }

                Section {
                    if fixedProject {
                        LabeledContent("Projet", value: store.label(store.activeProjectID))
                    } else {
                        Picker("Projet", selection: $store.activeProjectID) {
                            Text("Aucun (non classé)").tag(UUID?.none)
                            ForEach(store.allProjects, id: \.project.id) { item in
                                Text("\(item.project.number) · \(item.client.name)").tag(Optional(item.project.id))
                            }
                        }
                    }
                    TextField("Nom (ex. Fosse septique)", text: $name)
                    Button(action: save) {
                        Label(saving ? "Enregistrement…" : "Enregistrer dans le projet", systemImage: "tray.and.arrow.down.fill")
                            .font(.headline)
                    }
                    .disabled(!model.canSave || saving)
                    if model.usesMaterial && model.material.id != 0, let t = model.tonnes {
                        Button {
                            addToLedger()
                            model.reset()
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onSaved() }
                        } label: {
                            Label("Ajouter au bilan seulement (≈ \(Fmt.num(t, 1)) t, sans le scan)", systemImage: "scalemass")
                        }
                        .disabled(saving)
                    }
                } header: { Text("Enregistrer") } footer: {
                    Text(model.canSave
                         ? "Enregistré dans le projet choisi, avec une photo et le contour pour le plan à l'échelle."
                         : "Posez au moins deux points (ou calculez le scan) pour pouvoir enregistrer.")
                }
            }
            .navigationTitle("Résultats")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu("Retour") {
                        Button { dismiss() } label: { Label("Continuer à mesurer", systemImage: "camera.viewfinder") }
                        Button(role: .destructive) {
                            dismiss()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onSaved() }   // ferme aussi la caméra
                        } label: { Label("Quitter sans enregistrer", systemImage: "xmark.circle") }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save).fontWeight(.semibold).disabled(!model.canSave || saving)
                }
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).monospacedDigit().foregroundStyle(.secondary) }
    }

    /// Ce qui compte le plus pour cette mesure, affiché en gros.
    private var headline: (value: String, label: String) {
        let u = model.units
        if model.mode == .height {
            let h = model.heightReadings
            return (h.last.map { Fmt.S($0, u) } ?? "–", h.count > 1 ? "\(h.count) hauteurs · max \(Fmt.S(h.max() ?? 0, u))" : "Hauteur")
        }
        if let v = model.volume {
            let t = model.tonnes.map { " · ≈ \(Fmt.num($0, 1)) t" } ?? ""
            return (Fmt.V(v, u), "Volume · aire \(Fmt.A(model.area, u))\(t)")
        }
        if model.area > 0 { return (Fmt.A(model.area, u), "Aire · périmètre \(Fmt.S(model.perimeter, u))") }
        return (model.perimeter > 0 ? Fmt.S(model.perimeter, u) : "–", "Longueur")
    }

    /// Garde seulement le matériau, les tonnes et le volume dans le bilan du projet.
    private func addToLedger() {
        guard model.usesMaterial, model.material.id != 0, let t = model.tonnes, t > 0 else { return }
        let n = name.trimmingCharacters(in: .whitespaces)
        store.addLoad(MaterialLoad(material: model.material.name, group: model.material.group, tonnes: t,
                                   volume: model.orderVolume ?? 0, note: n, source: "scan"),
                      to: store.activeProjectID)
    }

    private func finish(_ item: SavedMeasure) {
        saving = true
        model.snapshot { img in
            var it = item
            it.photo = img.flatMap { store.savePhoto($0) }
            store.add(it)
            addToLedger()
            model.reset()
            dismiss()
            // Ferme aussi l'écran de mesure : la caméra s'arrête et on revient au projet
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onSaved() }
        }
    }

    private func save() {
        if model.mode == .height {
            let h = model.heightReadings
            guard !h.isEmpty else { return }
            var item = SavedMeasure(
                name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Hauteurs" : name,
                date: .now, area: 0, perimeter: 0, depth: h.reduce(0, +) / Double(h.count),
                volume: 0, order: 0, material: "Hauteurs", tonnes: 0)
            item.kind = "hauteur"
            item.maxHeight = h.max()
            item.depthMarks = h.map { DepthMark(x: 0, z: 0, d: $0) }
            finish(item)
            return
        }
        guard model.canSave else { return }
        let v = model.volume ?? 0, d = model.depth ?? 0, o = model.orderVolume ?? v
        let count = (store.project(store.activeProjectID)?.project.measures.count ?? 0) + 1
        var item = SavedMeasure(
            name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Section \(count)" : name,
            date: .now, area: model.area, perimeter: model.perimeter, depth: d,
            volume: v, order: o,
            material: !model.usesMaterial || model.material.id == 0 ? ""
                : "\(model.material.name), humidité \(humidityLevels[model.humidity].lowercased())",
            tonnes: model.tonnes ?? 0)
        // Contour vu en plan, relatif au premier point, pour le plan à l'échelle
        let pts = model.mode == .scan ? model.basePoints : model.contour
        let origin = pts.first ?? .zero
        item.kind = model.mode == .scan ? "scan" : "contour"
        item.quality = model.measureQuality
        item.sigma = model.measureSigma
        if model.mode == .scan {
            item.outline = pts.map { PlanPoint(x: Double($0.x - origin.x), z: Double($0.z - origin.z)) }
            item.maxHeight = model.scan?.maxHeight
        } else {
            // Contour nettoyé, orienté et équerré ; les points de profondeur suivent la même rotation
            let pc = model.planContour
            item.outline = pc.points.map { PlanPoint(x: $0.x, z: $0.y) }
            if !model.manualDepthOn {
                item.depthMarks = zip(model.depthPoints, model.depthReadings).map { p, d in
                    let q = Geo2.rotate([SIMD2(Double(p.x - origin.x), Double(p.z - origin.z))], by: pc.rotation)[0]
                    return DepthMark(x: q.x, z: q.y, d: d)
                }
            }
        }
        finish(item)
    }
}
