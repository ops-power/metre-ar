import SwiftUI
import RoomPlan
import simd

/// Résultat d'un scan de pièce, converti en données de l'app.
struct RoomResult: Identifiable {
    let id = UUID()
    var outline: [PlanPoint]
    var openings: [Opening]
    var walls: [WallSeg]
    var wallHeight: Double
    var usdz: URL?

    var area: Double { Geo2.area(outline.map { SIMD2($0.x, $0.z) }) }
    var perimeter: Double { Geo2.perimeter(outline.map { SIMD2($0.x, $0.z) }) }

    init(room: CapturedRoom) {
        func world(_ t: simd_float4x4, _ p: SIMD3<Float>) -> SIMD3<Float> {
            let w = t * SIMD4<Float>(p.x, p.y, p.z, 1)
            return SIMD3(w.x, w.y, w.z)
        }
        // Contour du plancher : polygone du plancher détecté, sinon murs enchaînés bout à bout
        var poly: [SIMD3<Float>] = []
        if let f = room.floors.first, f.polygonCorners.count >= 3 {
            poly = f.polygonCorners.map { world(f.transform, $0) }
        } else {
            var segs = room.walls.map { w -> (SIMD3<Float>, SIMD3<Float>) in
                let half = w.dimensions.x / 2
                return (world(w.transform, SIMD3(-half, 0, 0)), world(w.transform, SIMD3(half, 0, 0)))
            }
            if !segs.isEmpty {
                var cur = segs.removeFirst()
                poly = [cur.0, cur.1]
                while !segs.isEmpty {
                    let end = poly[poly.count - 1]
                    var best = 0, bestD = Float.greatestFiniteMagnitude, flip = false
                    for (i, s) in segs.enumerated() {
                        let d0 = simd_distance(s.0, end), d1 = simd_distance(s.1, end)
                        if d0 < bestD { bestD = d0; best = i; flip = false }
                        if d1 < bestD { bestD = d1; best = i; flip = true }
                    }
                    cur = segs.remove(at: best)
                    poly.append(flip ? cur.0 : cur.1)
                }
            }
        }
        let wallBottoms = room.walls.map { $0.transform.columns.3.y - $0.dimensions.y / 2 }
        let floorY = poly.map(\.y).min() ?? wallBottoms.min() ?? 0
        let heights = room.walls.map { Double($0.dimensions.y) }
        wallHeight = heights.isEmpty ? 2.44 : heights.reduce(0, +) / Double(heights.count)

        let o = poly.first ?? .zero
        let pts = Geo2.clean(poly.map { SIMD2(Double($0.x - o.x), Double($0.z - o.z)) }, minDist: 0.03, minTurn: 2)
        outline = pts.map { PlanPoint(x: $0.x, z: $0.y) }

        func opening(_ s: CapturedRoom.Surface, _ type: String) -> Opening {
            let c = s.transform.columns.3, d = s.transform.columns.0
            let h = Double(s.dimensions.y)
            return Opening(type: type, x: Double(c.x - o.x), z: Double(c.z - o.z), angle: Double(atan2(d.z, d.x)),
                           width: Double(s.dimensions.x), height: h, sill: max(0, Double(c.y - floorY) - h / 2))
        }
        walls = room.walls.map { w in
            let half = w.dimensions.x / 2
            let a = world(w.transform, SIMD3(-half, 0, 0)), b = world(w.transform, SIMD3(half, 0, 0))
            return WallSeg(x1: Double(a.x - o.x), z1: Double(a.z - o.z), x2: Double(b.x - o.x), z2: Double(b.z - o.z),
                           height: Double(w.dimensions.y))
        }
        openings = room.doors.map { opening($0, "porte") } + room.windows.map { opening($0, "fenetre") }
            + room.openings.map { opening($0, "ouverture") }

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("piece-\(UUID().uuidString).usdz")
        usdz = (try? room.export(to: url, exportOptions: .parametric)) != nil ? url : nil
    }
}

/// Pilote la session RoomPlan.
final class RoomScanController: NSObject, ObservableObject, RoomCaptureViewDelegate {
    @Published var scanning = true
    @Published var result: RoomResult?
    @Published var error: String?
    private weak var view: RoomCaptureView?

    override init() { super.init() }
    required init?(coder: NSCoder) { super.init() }
    func encode(with coder: NSCoder) {}

    func makeView() -> RoomCaptureView {
        let v = RoomCaptureView(frame: .zero)
        v.delegate = self
        v.captureSession.run(configuration: RoomCaptureSession.Configuration())
        view = v
        return v
    }

    func finish() {
        scanning = false
        view?.captureSession.stop()
    }

    func cancel() { view?.captureSession.stop() }

    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool { true }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        if let error { self.error = error.localizedDescription }
        let r = RoomResult(room: processedResult)
        DispatchQueue.main.async { self.result = r }
    }
}

struct RoomCaptureRepresentable: UIViewRepresentable {
    let controller: RoomScanController
    func makeUIView(context: Context) -> RoomCaptureView { controller.makeView() }
    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
    static func dismantleUIView(_ uiView: RoomCaptureView, coordinator: ()) { uiView.captureSession.stop() }
}

/// Écran plein : scanner une pièce, puis enregistrer dans le projet.
struct RoomScanView: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID?
    var onSwitch: ((CaptureKind) -> Void)?
    @StateObject private var ctl = RoomScanController()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            if RoomCaptureSession.isSupported {
                RoomCaptureRepresentable(controller: ctl).ignoresSafeArea()
            } else {
                Text("Le scan de pièce demande un iPhone Pro ou iPad Pro avec capteur LiDAR.")
                    .multilineTextAlignment(.center).padding()
            }
            VStack(spacing: 8) {
                HStack {
                    Button { ctl.cancel(); dismiss() } label: {
                        Image(systemName: "xmark").font(.headline).frame(width: 40, height: 40)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    Spacer()
                }
                if let onSwitch, ctl.scanning {
                    ModeStrip(current: .room) { k in ctl.cancel(); onSwitch(k) }
                }
                if ctl.scanning {
                    Text("Balayez lentement murs, portes et fenêtres")
                        .font(.footnote.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.black.opacity(0.6), in: Capsule()).foregroundStyle(.white)
                }
                Spacer()
                if ctl.scanning {
                    Button { ctl.finish() } label: {
                        Label("Terminer le scan", systemImage: "checkmark").font(.headline)
                            .padding(.horizontal, 22).padding(.vertical, 14)
                            .background(jaune, in: Capsule()).foregroundStyle(.black)
                    }
                } else if ctl.result == nil {
                    VStack(spacing: 10) {
                        if let e = ctl.error {
                            Text("Le modèle n'a pas pu être créé : \(e)").font(.footnote).multilineTextAlignment(.center)
                        } else {
                            ProgressView("Création du modèle 3D…")
                        }
                        Button("Quitter") { ctl.cancel(); dismiss() }.buttonStyle(.bordered)
                    }
                    .padding().background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding()
        }
        .sheet(item: $ctl.result) { r in
            RoomSaveSheet(store: store, projectID: projectID, result: r) { dismiss() }
                .interactiveDismissDisabled()
        }
    }
}

struct RoomSaveSheet: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID?
    let result: RoomResult
    let onDone: () -> Void
    @State private var name = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            KeyboardForm {
                Section("Pièce") {
                    TextField("Nom (ex. Salon)", text: $name)
                    LabeledContent("Plancher", value: Fmt.A(result.area))
                    LabeledContent("Périmètre", value: Fmt.L(result.perimeter))
                    LabeledContent("Hauteur des murs", value: Fmt.L(result.wallHeight))
                }
                Section("Ossature (estimation)") {
                    let p = result.outline
                    let walls = p.indices.map { i in hypot(p[(i + 1) % p.count].x - p[i].x, p[(i + 1) % p.count].z - p[i].z) }
                    let spacing = UserDefaults.standard.object(forKey: "entraxe") as? Double ?? 16
                    let f = Framing.compute(walls: walls, wallHeight: result.wallHeight, spacing: spacing, corners: p.count,
                                            openings: result.openings.map { FramingOpening(width: $0.width, height: $0.height, isDoor: $0.type == "porte") })
                    LabeledContent("Montants à \(Fmt.num(spacing, 1))″ c/c", value: "≈ \(f.studs)")
                    LabeledContent("Lisses et sablières", value: "\(f.platePieces + f.plateWaste) × 16 pi")
                    Text("Détail et réglages après l'enregistrement : Vue 3D, puis Calculer l'ossature.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Portes, fenêtres et ouvertures (\(result.openings.count))") {
                    if result.openings.isEmpty { Text("Aucune détectée.").foregroundStyle(.secondary) }
                    ForEach(Array(result.openings.enumerated()), id: \.offset) { _, o in
                        LabeledContent(o.label, value: Fmt.opening(o.width, o.height) + (o.sill > 0.05 ? " · allège \(Fmt.S(o.sill))" : ""))
                    }
                }
            }
            .navigationTitle("Pièce scannée")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abandonner") { dismiss(); onDone() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", action: save).fontWeight(.semibold) }
            }
        }
    }

    private func save() {
        var m = SavedMeasure(name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "Pièce" : name,
                             date: .now, area: result.area, perimeter: result.perimeter, depth: 0,
                             volume: 0, order: 0, material: "", tonnes: 0)
        m.kind = "piece"
        m.outline = result.outline
        m.openings = result.openings
        m.walls = result.walls
        m.wallHeight = result.wallHeight
        if let u = result.usdz { m.roomFile = store.saveRoomFile(from: u) }
        if let projectID { store.add(m, to: projectID) } else { store.add(m) }
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { onDone() }
    }
}
