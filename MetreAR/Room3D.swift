import SwiftUI
import SceneKit

/// Construit la scène 3D d'une mesure : plancher jaune, murs, portes et fenêtres avec leurs dimensions.
enum RoomScene {
    static let floorColor = UIColor(red: 1, green: 0.88, blue: 0.35, alpha: 1)

    static let wallColor = UIColor(red: 0.93, green: 0.91, blue: 0.86, alpha: 1)   // gypse

    /// Murs de la mesure : ceux du scan (cloisons comprises) s'ils existent, sinon un par côté du contour.
    static func segments(_ m: SavedMeasure) -> [WallSeg] {
        let pts = m.outline ?? []
        let h = m.wallHeight ?? 8 * U.ft
        if let w = m.walls, !w.isEmpty { return w }
        guard pts.count >= 3 else { return [] }
        return pts.indices.map { i in
            let a = pts[i], b = pts[(i + 1) % pts.count]
            return WallSeg(x1: a.x, z1: a.z, x2: b.x, z2: b.z, height: h)
        }
    }

    /// Mur sur lequel se trouve une ouverture (le plus proche, à moins de 40 cm).
    static func wallIndex(for o: Opening, in segs: [WallSeg]) -> Int? {
        var best: (Int, Double)?
        for (i, s) in segs.enumerated() {
            let dx = s.x2 - s.x1, dz = s.z2 - s.z1, l2 = dx * dx + dz * dz
            guard l2 > 1e-6 else { continue }
            let t = max(0, min(1, ((o.x - s.x1) * dx + (o.z - s.z1) * dz) / l2))
            let d = hypot(o.x - (s.x1 + t * dx), o.z - (s.z1 + t * dz))
            if d < 0.4, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        return best?.0
    }

    static func make(_ m: SavedMeasure, transparentWalls: Bool = false) -> SCNScene {
        let scene = SCNScene()
        let pts = m.outline ?? []
        let h = m.wallHeight ?? 8 * U.ft
        guard pts.count >= 3 else { return scene }

        // Plancher (SCNShape est dessiné dans le plan x-y : on le couche à l'horizontale)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: pts[0].x, y: -pts[0].z))
        for p in pts.dropFirst() { path.addLine(to: CGPoint(x: p.x, y: -p.z)) }
        path.close()
        path.flatness = 0.001
        let floor = SCNShape(path: path, extrusionDepth: 0.03)
        floor.firstMaterial = material(floorColor)
        let floorNode = SCNNode(geometry: floor)
        floorNode.eulerAngles.x = -.pi / 2
        scene.rootNode.addChildNode(floorNode)

        // Murs : ceux du scan (cloisons comprises) s'ils existent, sinon un par côté du contour
        for (i, s) in segments(m).enumerated() {
            let a = PlanPoint(x: s.x1, z: s.z1), b = PlanPoint(x: s.x2, z: s.z2)
            let len = s.length
            let wh = s.height > 0.5 ? s.height : h
            guard len > 0.02 else { continue }
            let wall = SCNBox(width: len, height: wh, length: 0.12, chamferRadius: 0)
            wall.firstMaterial = material(wallColor, transparency: transparentWalls ? 0.35 : 1)
            let node = SCNNode(geometry: wall)
            node.name = "mur:\(i)"
            node.position = SCNVector3((a.x + b.x) / 2, wh / 2, (a.z + b.z) / 2)
            node.eulerAngles.y = Float(-atan2(b.z - a.z, b.x - a.x))
            scene.rootNode.addChildNode(node)
            // Arête du haut, plus foncée, pour bien lire la forme
            let top = SCNBox(width: len, height: 0.03, length: 0.13, chamferRadius: 0)
            top.firstMaterial = material(UIColor(white: 0.3, alpha: 1))
            let topNode = SCNNode(geometry: top)
            topNode.name = "arete:\(i)"
            topNode.position = SCNVector3((a.x + b.x) / 2, wh, (a.z + b.z) / 2)
            topNode.eulerAngles = node.eulerAngles
            scene.rootNode.addChildNode(topNode)
        }

        // Portes, fenêtres et ouvertures, avec leurs dimensions
        var count = [String: Int]()
        for o in m.openings ?? [] {
            count[o.type, default: 0] += 1
            let color: UIColor = o.type == "porte" ? UIColor(red: 0.55, green: 0.34, blue: 0.18, alpha: 1)
                : (o.type == "fenetre" ? UIColor(red: 0.35, green: 0.65, blue: 0.95, alpha: 1) : UIColor.systemOrange)
            let box = SCNBox(width: o.width, height: o.height, length: 0.14, chamferRadius: 0)
            box.firstMaterial = material(color, transparency: o.type == "porte" ? 1 : 0.7)
            let node = SCNNode(geometry: box)
            node.name = "ouv:\(o.type):\(o.id.uuidString)"
            node.position = SCNVector3(o.x, o.sill + o.height / 2, o.z)
            node.eulerAngles.y = Float(-o.angle)
            scene.rootNode.addChildNode(node)

            let txt = "\(o.prefix)\(count[o.type]!)  \(Fmt.opening(o.width, o.height))"
            let label = textNode(txt)
            label.name = "lbl:\(o.type)"
            label.position = SCNVector3(o.x, o.sill + o.height + 0.18, o.z)
            scene.rootNode.addChildNode(label)
        }
        return scene
    }

    static func material(_ c: UIColor, transparency: CGFloat = 1) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = c
        m.transparency = transparency
        m.isDoubleSided = true
        m.lightingModel = .physicallyBased
        m.roughness.contents = 0.8
        return m
    }

    static func textNode(_ s: String) -> SCNNode {
        let t = SCNText(string: s, extrusionDepth: 0.5)
        t.font = UIFont.systemFont(ofSize: 10, weight: .bold)
        t.flatness = 0.2
        t.firstMaterial = material(.black)
        let n = SCNNode(geometry: t)
        let (minB, maxB) = n.boundingBox
        n.pivot = SCNMatrix4MakeTranslation((maxB.x - minB.x) / 2 + minB.x, minB.y, 0)
        n.scale = SCNVector3(0.012, 0.012, 0.012)
        n.constraints = [SCNBillboardConstraint()]
        return n
    }

    /// Caméra en vue plongeante sur l'ensemble de la pièce.
    static func camera(for m: SavedMeasure) -> SCNNode {
        let pts = m.outline ?? []
        let xs = pts.map(\.x), zs = pts.map(\.z)
        let cx = ((xs.min() ?? 0) + (xs.max() ?? 0)) / 2, cz = ((zs.min() ?? 0) + (zs.max() ?? 0)) / 2
        let size = max((xs.max() ?? 1) - (xs.min() ?? 0), (zs.max() ?? 1) - (zs.min() ?? 0), 2)
        let cam = SCNNode()
        cam.camera = SCNCamera()
        cam.camera?.zFar = 500
        cam.position = SCNVector3(cx + size * 0.35, size * 1.1 + (m.wallHeight ?? 8 * U.ft), cz + size * 1.0)
        cam.look(at: SCNVector3(cx, 0, cz))
        return cam
    }
}

/// Affichage des murs dans la vue 3D.
enum WallMode: String, CaseIterable, Identifiable {
    case opaque = "Opaques", transparent = "Transparents", hidden = "Masqués"
    var id: String { rawValue }
}

/// Vue SceneKit : la scène n'est reconstruite que si la mesure change (hauteur, ouvertures, murs) ;
/// l'affichage des murs s'applique directement aux murs existants, sans perdre l'angle de vue.
struct SceneKitView: UIViewRepresentable {
    let measure: SavedMeasure
    var wallMode: WallMode = .opaque
    var showDoors = true
    var showWindows = true
    var selectedWall: Int?
    var onTap: ((String) -> Void)?

    final class Coordinator: NSObject {
        var signature = ""
        var onTap: ((String) -> Void)?
        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let v = g.view as? SCNView else { return }
            // Premier élément touché qui est un mur ou une ouverture
            for hit in v.hitTest(g.location(in: v), options: nil) {
                if let n = hit.node.name, n.hasPrefix("mur:") || n.hasPrefix("ouv:") || n.hasPrefix("arete:") {
                    onTap?(n.replacingOccurrences(of: "arete:", with: "mur:"))
                    return
                }
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    private var signature: String {
        "\(measure.wallHeight ?? 0)-\((measure.openings ?? []).map(\.id))-\(measure.walls?.count ?? 0)-\(measure.outline?.count ?? 0)"
    }

    func makeUIView(context: Context) -> SCNView {
        let v = SCNView()
        v.allowsCameraControl = true
        v.autoenablesDefaultLighting = true
        v.antialiasingMode = .multisampling4X
        v.backgroundColor = .secondarySystemBackground
        v.addGestureRecognizer(UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:))))
        context.coordinator.onTap = onTap
        build(v, context)
        applyWalls(v)
        return v
    }
    func updateUIView(_ v: SCNView, context: Context) {
        context.coordinator.onTap = onTap
        if context.coordinator.signature != signature { build(v, context) }
        applyWalls(v)
    }
    private func build(_ v: SCNView, _ context: Context) {
        let scene = RoomScene.make(measure)
        let cam = RoomScene.camera(for: measure)
        scene.rootNode.addChildNode(cam)
        v.scene = scene
        v.pointOfView = cam
        context.coordinator.signature = signature
    }
    private func applyWalls(_ v: SCNView) {
        v.scene?.rootNode.enumerateChildNodes { n, _ in
            guard let name = n.name else { return }
            if name.hasPrefix("mur:") || name.hasPrefix("arete:") {
                n.isHidden = wallMode == .hidden
                n.opacity = wallMode == .transparent ? 0.3 : 1
                if name.hasPrefix("mur:") {
                    let selected = name == "mur:\(selectedWall ?? -1)"
                    n.geometry?.firstMaterial?.diffuse.contents = selected ? UIColor(red: 1, green: 0.8, blue: 0.2, alpha: 1) : RoomScene.wallColor
                }
            } else if name.hasPrefix("ouv:porte") || name == "lbl:porte" {
                n.isHidden = !showDoors
            } else if name.hasPrefix("ouv:fenetre") || name == "lbl:fenetre" {
                n.isHidden = !showWindows
            }
        }
    }
}

/// Écran 3D d'une mesure : modèle, ouvertures, hauteur des murs, surfaces et export.
struct Room3DView: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let measureID: UUID
    @State private var addOpening = false
    @State private var wallMode: WallMode = .opaque
    @State private var showDoors = true
    @State private var showWindows = true
    @State private var selectedWall: Int?
    @State private var editingOpening: Opening?
    @State private var exportURL: URL?
    @State private var confirmDelete = false
    @State private var showDetails = false
    @Environment(\.dismiss) private var dismiss

    private func summary(_ t: String, _ v: String) -> some View {
        VStack(spacing: 2) {
            Text(t).font(.caption2).foregroundStyle(.secondary)
            Text(v).font(.system(.subheadline, design: .rounded).weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }

    var body: some View {
        if let r = store.project(projectID), let m = r.project.measures.first(where: { $0.id == measureID }) {
            ZStack {
                SceneKitView(measure: m, wallMode: wallMode, showDoors: showDoors, showWindows: showWindows,
                             selectedWall: selectedWall) { name in
                    if name.hasPrefix("mur:"), let i = Int(name.dropFirst(4)) {
                        selectedWall = i
                    } else if name.hasPrefix("ouv:"), let id = UUID(uuidString: String(name.split(separator: ":").last ?? "")),
                              let o = m.openings?.first(where: { $0.id == id }) {
                        editingOpening = o
                    }
                }
                .ignoresSafeArea(edges: .bottom)

                VStack {
                    // Filtres : une seule barre compacte
                    HStack(spacing: 8) {
                        Menu {
                            Picker("Murs", selection: $wallMode) {
                                ForEach(WallMode.allCases) { Text($0.rawValue).tag($0) }
                            }
                        } label: {
                            Label("Murs : \(wallMode.rawValue)", systemImage: "square.stack.3d.up")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .overlay(Capsule().stroke(Color.accentColor, lineWidth: 1))
                        }
                        FilterChip(title: "Portes", icon: "door.left.hand.closed", on: $showDoors)
                        FilterChip(title: "Fenêtres", icon: "window.vertical.closed", on: $showWindows)
                    }
                    .padding(8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(.top, 8)

                    Spacer()

                    // Carte du bas : l'essentiel et deux actions
                    VStack(spacing: 10) {
                        HStack(spacing: 0) {
                            summary("Plancher", Fmt.A(m.area))
                            summary("Murs nets", Fmt.A(m.netWallArea))
                            summary("Hauteur", Fmt.L(m.wallHeight ?? 8 * U.ft))
                        }
                        HStack(spacing: 10) {
                            Button { showDetails = true } label: {
                                Label("Détails", systemImage: "list.bullet").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            Button { addOpening = true } label: {
                                Label("Ouverture", systemImage: "plus").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .controlSize(.large)
                        Text("Touchez un mur ou une ouverture pour ses mesures").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                    .padding(.horizontal, 12).padding(.bottom, 8)
                }
            }
            .navigationTitle("\(m.name) · 3D")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Menu {
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Partager le modèle 3D", systemImage: "square.and.arrow.up") }
                    }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
            .confirmationDialog("Supprimer « \(m.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    let all = r.project.measures
                    if let i = all.firstIndex(where: { $0.id == m.id }) {
                        dismiss()
                        store.deleteMeasures(projectID: projectID, at: IndexSet(integer: i))
                    }
                }
            } message: {
                Text(m.kind == "piece" ? "La pièce scannée et son modèle 3D seront supprimés." : "La mesure et sa vue 3D seront supprimées.")
            }
            .task(id: "\(m.wallHeight ?? 0)-\(m.openings?.count ?? 0)") {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(m.name)-3D.usdz")
                try? FileManager.default.removeItem(at: url)
                exportURL = RoomScene.make(m).write(to: url, options: nil, delegate: nil, progressHandler: nil) ? url : nil
            }
            .sheet(isPresented: $addOpening) { OpeningForm(store: store, projectID: projectID, measure: m) }
            .sheet(item: Binding(get: { selectedWall.map { WallRef(index: $0) } }, set: { selectedWall = $0?.index })) { w in
                WallDetailSheet(store: store, projectID: projectID, measure: m, index: w.index) { o in
                    selectedWall = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editingOpening = o }
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(item: $editingOpening) { o in
                OpeningEditSheet(store: store, projectID: projectID, measure: m, opening: o)
            }
            .sheet(isPresented: $showDetails) {
                Room3DDetails(store: store, projectID: projectID, measureID: measureID) { o in
                    showDetails = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { editingOpening = o }
                }
                .presentationDetents([.medium, .large])
            }
        } else {
            Text("Mesure supprimée.").foregroundStyle(.secondary)
        }
    }
}

/// Ajout manuel d'une porte, fenêtre ou ouverture sur un mur du contour.
struct OpeningForm: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let measure: SavedMeasure
    @State private var type = "porte"
    @State private var wall = 0
    private let u = UnitPref.current
    @State private var offset = UnitPref.current == .imperial ? "12" : (UnitPref.current == .mm ? "300" : "0,30")
    @State private var width = UnitPref.current == .imperial ? "36" : (UnitPref.current == .mm ? "914" : "0,91")
    @State private var height = UnitPref.current == .imperial ? "80" : (UnitPref.current == .mm ? "2032" : "2,03")
    @State private var sill = "0"
    @Environment(\.dismiss) private var dismiss

    private var pts: [PlanPoint] { measure.outline ?? [] }
    /// Valeur tapée → mètres. Impérial : pouces (ou pieds-pouces avec ′, ex. 6'8).
    private func num(_ s: String) -> Double? { parseLen(s, u) }
    private func letter(_ i: Int) -> String { i < 26 ? String(UnicodeScalar(65 + i)!) : "\(i + 1)" }
    private func wallLength(_ i: Int) -> Double {
        let a = pts[i], b = pts[(i + 1) % pts.count]
        return hypot(b.x - a.x, b.z - a.z)
    }

    var body: some View {
        NavigationStack {
            KeyboardForm {
                Picker("Type", selection: $type) {
                    Text("Porte").tag("porte"); Text("Fenêtre").tag("fenetre"); Text("Ouverture").tag("ouverture")
                }
                .pickerStyle(.segmented)
                .onChange(of: type) {
                    let d: (Double, Double, Double) = type == "porte" ? (36, 80, 0) : (type == "fenetre" ? (48, 48, 36) : (60, 82, 0))
                    func show(_ inch: Double) -> String {
                        switch u {
                        case .imperial: return Fmt.num(inch, 2)
                        case .metric: return Fmt.num(inch * U.inch, 2)
                        case .mm: return Fmt.num(inch * U.inch * 1000, 0)
                        }
                    }
                    width = show(d.0); height = show(d.1); sill = show(d.2)
                }
                Section("Emplacement") {
                    Picker("Mur", selection: $wall) {
                        ForEach(pts.indices, id: \.self) { i in
                            Text("\(letter(i))–\(letter((i + 1) % pts.count)) (\(Fmt.L(wallLength(i))))").tag(i)
                        }
                    }
                    field("Distance depuis le coin \(letter(wall))", $offset)
                }
                Section("Dimensions") {
                    field("Largeur", $width)
                    field("Hauteur", $height)
                    field(type == "fenetre" ? "Allège (bas de la fenêtre)" : "Seuil", $sill)
                }
                Section {
                    Text(u == .imperial ? "Les lettres des coins sont celles du plan coté. Dimensions en pouces (ou pieds-pouces, ex. 6'8)."
                         : "Les lettres des coins sont celles du plan coté. Dimensions en \(u == .mm ? "millimètres" : "mètres").")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ajouter une ouverture")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter", action: save).disabled(num(width) == nil || num(height) == nil || pts.count < 3)
                }
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 90)
            Text(u == .imperial ? "po" : u.short).foregroundStyle(.secondary)
        }
    }

    private func save() {
        guard let w = num(width), let h = num(height), pts.count >= 3 else { return }
        let a = pts[wall], b = pts[(wall + 1) % pts.count]
        let len = max(hypot(b.x - a.x, b.z - a.z), 0.01)
        let along = min(max((num(offset) ?? 0) + w / 2, w / 2), max(len - w / 2, w / 2))
        let o = Opening(type: type, x: a.x + (b.x - a.x) / len * along, z: a.z + (b.z - a.z) / len * along,
                        angle: atan2(b.z - a.z, b.x - a.x), width: w, height: h, sill: max(0, num(sill) ?? 0))
        var m = measure
        m.openings = (m.openings ?? []) + [o]
        if m.wallHeight == nil { m.wallHeight = 8 * U.ft }
        store.update(measure: m, in: projectID)
        dismiss()
    }
}


struct WallRef: Identifiable { let index: Int; var id: Int { index } }

/// Bouton filtre (allumé / éteint).
struct FilterChip: View {
    let title: String
    let icon: String
    @Binding var on: Bool
    var body: some View {
        Button { on.toggle() } label: {
            Label(title, systemImage: icon).font(.caption.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(on ? Color.accentColor.opacity(0.2) : Color.clear, in: Capsule())
                .overlay(Capsule().stroke(on ? Color.accentColor : Color.secondary.opacity(0.5), lineWidth: 1))
                .foregroundStyle(on ? Color.accentColor : .secondary)
        }
        .buttonStyle(.plain)
    }
}


/// Volet « Détails » de la vue 3D : surfaces, hauteur, ouvertures modifiables, ossature.
struct Room3DDetails: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let measureID: UUID
    var onEditOpening: (Opening) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            if let r = store.project(projectID), let m = r.project.measures.first(where: { $0.id == measureID }) {
                List {
                    Section("Surfaces") {
                        LabeledContent("Plancher", value: Fmt.A(m.area))
                        LabeledContent("Périmètre", value: Fmt.L(m.perimeter))
                        LabeledContent("Murs (nets, sans ouvertures)", value: Fmt.A(m.netWallArea))
                        Stepper(value: Binding(get: { ((m.wallHeight ?? 8 * U.ft) / U.inch).rounded() }, set: { v in
                            var n = m; n.wallHeight = v * U.inch; store.update(measure: n, in: projectID)
                        }), in: 60...240, step: 1) {
                            LabeledContent("Hauteur des murs", value: Fmt.L(m.wallHeight ?? 8 * U.ft))
                        }
                    }
                    Section("Portes, fenêtres et ouvertures (\((m.openings ?? []).count))") {
                        let list = m.openings ?? []
                        if list.isEmpty { Text("Aucune. Touchez « Ouverture » pour en ajouter.").foregroundStyle(.secondary) }
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, o in
                            let n = list[..<i].filter { $0.type == o.type }.count + 1
                            Button { onEditOpening(o) } label: {
                                LabeledContent("\(o.prefix)\(n) · \(o.label)",
                                               value: Fmt.opening(o.width, o.height) + (o.sill > 0.05 ? " · allège \(Fmt.S(o.sill))" : ""))
                            }
                            .foregroundStyle(.primary)
                        }
                        .onDelete { idx in
                            var n = m; n.openings?.remove(atOffsets: idx); store.update(measure: n, in: projectID)
                        }
                    }
                    Section {
                        NavigationLink { FramingView(measure: m, client: r.client, project: r.project) } label: {
                            Label("Ossature et matériaux", systemImage: "hammer")
                        }
                    }
                }
                .navigationTitle(m.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            }
        }
    }
}
