import SwiftUI
import RealityKit
import ARKit
import Combine

enum MeasureMode: String, CaseIterable, Identifiable {
    case contour = "Contour"
    case depth = "Profondeur"
    var id: String { rawValue }
}

struct ScreenLabel: Identifiable {
    let id: String
    let point: CGPoint
    let text: String
    let color: Color
}

@MainActor
final class MeasureModel: ObservableObject {
    // Points posés
    @Published var mode: MeasureMode = .contour
    @Published private(set) var contour: [SIMD3<Float>] = []
    @Published private(set) var depthPoints: [SIMD3<Float>] = []

    // Réglages
    @Published var imperial = false
    @Published var manualDepthOn = false
    @Published var manualDepthText = ""
    @Published var wastePct: Double = 10
    @Published var materialID = 1

    // Affichage
    @Published var labels: [ScreenLabel] = []
    @Published var liveText: String?
    @Published var hasTarget = false
    @Published var status = "Bougez lentement le téléphone vers le sol"

    weak var arView: ARView?
    let root = AnchorEntity(world: .zero)
    private var target: SIMD3<Float>?
    private var frame = 0
    private var sub: Cancellable?

    // MARK: Résultats

    var area: Double { Calc.area(contour) }
    var perimeter: Double { Calc.perimeter(contour) }
    var refY: Float? { Calc.meanHeight(contour) }

    /// Profondeur de chaque point de fond, mesurée à la verticale sous le niveau moyen du contour.
    var depthReadings: [Double] { Calc.depths(contour: contour, bottoms: depthPoints) }

    var manualDepth: Double? {
        guard let v = Double(manualDepthText.replacingOccurrences(of: ",", with: ".")), v > 0 else { return nil }
        return imperial ? v * U.inch : v / 100
    }

    var depth: Double? {
        if manualDepthOn { return manualDepth }
        let r = depthReadings
        return r.isEmpty ? nil : r.reduce(0, +) / Double(r.count)
    }

    var volume: Double? {
        guard area > 0, let d = depth else { return nil }
        return area * d
    }

    var orderVolume: Double? { volume.map { $0 * (1 + wastePct / 100) } }
    var material: Material { materials[materialID] }
    var tonnes: Double? {
        guard let o = orderVolume, material.density > 0 else { return nil }
        return o * material.density
    }

    var instruction: String {
        switch mode {
        case .contour:
            return contour.count < 3
                ? "Visez un coin de la zone et appuyez sur +. Faites le tour dans l'ordre."
                : "Continuez le tour ou passez à Profondeur. Le contour se ferme tout seul."
        case .depth:
            return contour.isEmpty
                ? "Posez d'abord le contour : il sert de niveau de référence."
                : "Visez le fond et appuyez sur +. Plusieurs points = profondeur moyenne."
        }
    }

    // MARK: Actions

    func attach(_ v: ARView) {
        arView = v
        sub = v.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFrame() }
        }
    }

    func addPoint() {
        guard let p = target else { return }
        if mode == .depth && contour.isEmpty { return }
        if mode == .contour { contour.append(p) } else { depthPoints.append(p) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        rebuild()
    }

    func undo() {
        if mode == .contour { _ = contour.popLast() } else { _ = depthPoints.popLast() }
        rebuild()
    }

    func reset() {
        contour = []
        depthPoints = []
        rebuild()
    }

    func snapshot(_ done: @escaping @MainActor (UIImage?) -> Void) {
        guard let v = arView else { done(nil); return }
        v.snapshot(saveToHDR: false) { img in
            Task { @MainActor in done(img) }
        }
    }

    // MARK: Boucle d'affichage

    private func onFrame() {
        guard let v = arView, v.bounds.width > 0 else { return }
        frame += 1

        let c = CGPoint(x: v.bounds.midX, y: v.bounds.midY)
        if let r = v.raycast(from: c, allowing: .estimatedPlane, alignment: .any).first {
            let t = r.worldTransform.columns.3
            target = SIMD3(t.x, t.y, t.z)
        } else {
            target = nil
        }
        let has = target != nil
        if has != hasTarget { hasTarget = has }

        guard frame % 3 == 0 else { return }
        updateLabels(v)
        if frame % 15 == 0 { updateStatus(v) }
    }

    private func updateStatus(_ v: ARView) {
        guard let cam = v.session.currentFrame?.camera else { return }
        let msg: String
        switch cam.trackingState {
        case .normal: msg = hasTarget ? "" : "Visez le sol ou une surface"
        case .notAvailable: msg = "Suivi indisponible"
        case .limited(let r):
            switch r {
            case .initializing: msg = "Initialisation… bougez lentement"
            case .excessiveMotion: msg = "Bougez plus lentement"
            case .insufficientFeatures: msg = "Pas assez de détails : éclairez ou visez une surface texturée"
            case .relocalizing: msg = "Relocalisation…"
            @unknown default: msg = "Suivi limité"
            }
        }
        if msg != status { status = msg }
    }

    private func updateLabels(_ v: ARView) {
        let camM = v.cameraTransform.matrix
        let camPos = SIMD3(camM.columns.3.x, camM.columns.3.y, camM.columns.3.z)
        let fwd = -SIMD3(camM.columns.2.x, camM.columns.2.y, camM.columns.2.z)
        var out: [ScreenLabel] = []

        func add(_ id: String, _ at: SIMD3<Float>, _ text: String, _ col: Color) {
            guard simd_dot(at - camPos, fwd) > 0, let p = v.project(at) else { return }
            out.append(ScreenLabel(id: id, point: p, text: text, color: col))
        }

        let n = contour.count
        if n >= 2 {
            let segs = n >= 3 ? n : n - 1
            for i in 0..<segs {
                let a = contour[i], b = contour[(i + 1) % n]
                add("c\(i)", (a + b) / 2, Fmt.len(Calc.distance(a, b), imperial: imperial), jaune)
            }
        }
        if let r = refY {
            for (i, p) in depthPoints.enumerated() {
                let top = SIMD3(p.x, r, p.z)
                add("d\(i)", (p + top) / 2, Fmt.len(Double(abs(r - p.y)), imperial: imperial), .cyan)
            }
        }
        labels = out

        var live: String?
        if let t = target {
            if mode == .contour, let last = contour.last {
                live = Fmt.len(Calc.distance(last, t), imperial: imperial)
            } else if mode == .depth, let r = refY {
                live = "Prof. " + Fmt.len(Double(abs(r - t.y)), imperial: imperial)
            }
        }
        if live != liveText { liveText = live }
    }

    // MARK: Objets 3D

    private func rebuild() {
        root.children.removeAll()
        let y = UIColor(red: 1, green: 0.83, blue: 0, alpha: 1)
        for p in contour { root.addChild(sphere(p, y)) }
        if contour.count >= 2 {
            for i in 0..<(contour.count - 1) { root.addChild(line(contour[i], contour[i + 1], y)) }
        }
        if contour.count >= 3, let last = contour.last {
            root.addChild(line(last, contour[0], y.withAlphaComponent(0.6)))
        }
        if let r = refY {
            for p in depthPoints {
                root.addChild(sphere(p, .systemCyan))
                root.addChild(line(p, SIMD3(p.x, r, p.z), .systemCyan))
            }
        }
    }

    private func sphere(_ p: SIMD3<Float>, _ c: UIColor) -> ModelEntity {
        let e = ModelEntity(mesh: .generateSphere(radius: 0.012), materials: [UnlitMaterial(color: c)])
        e.position = p
        return e
    }

    private func line(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: UIColor) -> ModelEntity {
        let len = simd_distance(a, b)
        let e = ModelEntity(mesh: .generateBox(width: 0.005, height: 0.005, depth: max(len, 0.001)),
                            materials: [UnlitMaterial(color: c)])
        let dir = len > 0 ? (b - a) / len : SIMD3<Float>(0, 0, 1)
        let up: SIMD3<Float> = abs(dir.y) > 0.95 ? [0, 0, 1] : [0, 1, 0]
        e.look(at: b, from: (a + b) / 2, upVector: up, relativeTo: nil)
        return e
    }
}

struct ARViewContainer: UIViewRepresentable {
    let model: MeasureModel

    func makeUIView(context: Context) -> ARView {
        let v = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        let cfg = ARWorldTrackingConfiguration()
        cfg.planeDetection = [.horizontal, .vertical]
        if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
            cfg.sceneReconstruction = .mesh // iPhone Pro avec LiDAR : détection plus rapide et plus précise
        }
        v.session.run(cfg)

        let coach = ARCoachingOverlayView()
        coach.session = v.session
        coach.goal = .horizontalPlane
        coach.activatesAutomatically = true
        coach.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.addSubview(coach)

        v.scene.addAnchor(model.root)
        model.attach(v)
        return v
    }

    func updateUIView(_ uiView: ARView, context: Context) {}
}
