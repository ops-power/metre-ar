import SwiftUI
import RealityKit
import ARKit
import Combine

enum MeasureMode: String, CaseIterable, Identifiable {
    case contour = "Contour"
    case depth = "Profondeur"
    case height = "Hauteur"
    case scan = "Scan tas"
    var id: String { rawValue }
}

/// Ce que l'utilisateur a choisi avec le bouton + d'un projet. Détermine ce qui est activé.
enum MeasureTask: String, Identifiable {
    case surface, height, scan
    var id: String { rawValue }
    var title: String {
        switch self {
        case .surface: return "Surface et profondeur"
        case .height: return "Hauteurs"
        case .scan: return "Scanner un tas"
        }
    }
    var modes: [MeasureMode] {
        switch self {
        case .surface: return [.contour, .depth]
        case .height: return [.height]
        case .scan: return [.scan]
        }
    }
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
    let task: MeasureTask
    @Published var mode: MeasureMode { didSet { applyMode() } }
    @Published private(set) var contour: [SIMD3<Float>] = []
    @Published private(set) var depthPoints: [SIMD3<Float>] = []
    @Published private(set) var basePoints: [SIMD3<Float>] = []   // base du tas (mode scan)
    @Published private(set) var heightPoints: [SIMD3<Float>] = [] // paires bas/haut (mode hauteur)
    @Published private(set) var scan: StockpileResult?
    @Published private(set) var computing = false

    // Réglages
    @Published var units: UnitPref = .current
    var imperial: Bool { units == .imperial }
    @Published var manualDepthOn = false
    @Published var manualDepthText = ""
    @Published var wastePct: Double = 10          // valeur manuelle
    @Published var swellMode: SwellMode = .auto
    @Published var squareCorners = true   // équerrage des côtés presque droits
    @Published var materialID = 4
    @Published var humidity = 1   // 0 faible, 1 moyenne, 2 élevée, 3 très élevée

    // Affichage
    @Published var labels: [ScreenLabel] = []
    @Published var liveText: String?
    @Published var hasTarget = false
    @Published var status = "Bougez lentement le téléphone vers le sol"

    init(task: MeasureTask) {
        self.task = task
        self.mode = task.modes[0]
    }

    weak var arView: ARView?
    let root = AnchorEntity(world: .zero)
    private var target: SIMD3<Float>?
    private var frame = 0
    private var sub: Cancellable?

    // MARK: Résultats

    var hasLiDAR: Bool { ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) }
    /// Contour vu en plan, relatif au premier point : nettoyé, orienté (murs droits) et équerré si demandé.
    var planContour: (points: [SIMD2<Double>], rotation: Double, fixed: Int) {
        guard let o = contour.first else { return ([], 0, 0) }
        let raw = contour.map { SIMD2(Double($0.x - o.x), Double($0.z - o.z)) }
        let c = Geo2.clean(raw)
        if squareCorners { return Geo2.square(c) }
        let rot = -Geo2.dominantAngle(c)
        return (Geo2.rotate(c, by: rot), rot, 0)
    }
    var rawArea: Double { Calc.area(contour) }
    var area: Double { mode == .scan ? Calc.area(basePoints) : Geo2.area(planContour.points) }
    var perimeter: Double { mode == .scan ? Calc.perimeter(basePoints) : Geo2.perimeter(planContour.points) }
    var refY: Float? { Calc.meanHeight(contour) }
    /// Hauteur du terrain de référence (plan ajusté au contour) à la verticale d'un point.
    func ref(at p: SIMD3<Float>) -> Float? { Calc.referenceY(contour, x: p.x, z: p.z) }

    // MARK: Qualité de la prise de données
    @Published private(set) var quality = QualityResult(score: 0, hint: "Visez une surface", sigma: 0.05)
    @Published private(set) var sampling: Double?          // progression de la moyenne des lectures (0 à 1)
    @Published private(set) var scanSectors = Set<Int>()   // côtés du tas déjà vus (12 secteurs de 30°)
    private(set) var pointQuality: [Int] = []
    private(set) var pointSigma: [Double] = []
    private var recent: [SIMD3<Float>] = []
    private var samples: [SIMD3<Float>] = []
    private var samplingFrames = 0
    private var lastCam: (pos: SIMD3<Float>, t: TimeInterval)?
    private var speed: Double = 0
    var lidar: Bool { ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) }

    /// Indice de confiance de la mesure : le plus faible des points posés (et, pour un tas, la couverture).
    var measureQuality: Int? {
        guard var q = pointQuality.min() else { return nil }
        if mode == .scan {
            q = min(q, scanSectors.count * 100 / 12)
            if let s = scan { q = min(q, Int(s.coverage * 100)) }
        }
        return q
    }
    /// Précision estimée d'un point (moyenne quadratique des points posés).
    var measureSigma: Double? {
        pointSigma.isEmpty ? nil : sqrt(pointSigma.map { $0 * $0 }.reduce(0, +) / Double(pointSigma.count))
    }

    /// Hauteur verticale de chaque paire de points (1-2, 3-4…).
    var heightReadings: [Double] {
        stride(from: 0, to: heightPoints.count - 1, by: 2).map { Double(abs(heightPoints[$0 + 1].y - heightPoints[$0].y)) }
    }

    /// Profondeur de chaque point de fond, mesurée à la verticale sous le niveau moyen du contour.
    var depthReadings: [Double] { Calc.depths(contour: contour, bottoms: depthPoints) }

    var manualDepth: Double? {
        guard let v = Double(manualDepthText.replacingOccurrences(of: ",", with: ".")), v > 0 else { return nil }
        switch units {
        case .imperial: return v * U.inch
        case .metric: return v / 100
        case .mm: return v / 1000
        }
    }

    var depth: Double? {
        if mode == .scan {
            guard let s = scan, s.baseArea > 0 else { return nil }
            return s.volume / s.baseArea // hauteur moyenne du tas
        }
        if manualDepthOn { return manualDepth }
        let r = depthReadings
        return r.isEmpty ? nil : r.reduce(0, +) / Double(r.count)
    }

    var volume: Double? {
        if mode == .scan { return scan?.volume }
        guard area > 0, let d = depth else { return nil }
        return area * d
    }

    /// Foisonnement, matériau et humidité : seulement pour un volume de matériel (scan de tas).
    var usesMaterial: Bool { task == .scan }
    var swellPct: Double { usesMaterial ? swellMode.percent(material: material, manual: wastePct) : 0 }
    var orderVolume: Double? { volume.map { $0 * (1 + swellPct / 100) } }
    var material: Material { materials[materialID] }

    /// On peut enregistrer dès qu'il y a quelque chose de mesuré (une longueur suffit).
    var canSave: Bool {
        switch mode {
        case .height: return !heightReadings.isEmpty
        case .scan: return scan != nil
        case .contour, .depth: return contour.count >= 2
        }
    }
    var tonnes: Double? {
        let d = material.density(humidity)
        guard usesMaterial, let o = orderVolume, d > 0 else { return nil }
        return o * d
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
        case .height:
            return heightPoints.count % 2 == 0
                ? "Visez le bas (sol ou pied du mur) et appuyez sur +."
                : "Visez le haut et appuyez sur +. La hauteur verticale s'affiche."
        case .scan:
            if !hasLiDAR { return "Le scan demande un iPhone Pro (capteur LiDAR)." }
            if basePoints.count < 3 { return "1. Posez des points au sol tout autour de la base du tas." }
            if computing { return "Calcul du volume…" }
            if scan == nil { return "2. Tournez lentement autour du tas (à 3 à 6 pi) en visant le dessus, puis Calculer." }
            return "Volume calculé. Faites un autre tour puis Calculer pour affiner."
        }
    }

    // MARK: Actions

    /// Arrête tout (caméra, suivi, LiDAR) quand on ferme l'écran de mesure.
    func detach() {
        sub?.cancel()
        sub = nil
        arView?.session.pause()
        arView = nil
    }

    func attach(_ v: ARView) {
        arView = v
        applyMode()
        sub = v.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
            MainActor.assumeIsolated { self?.onFrame() }
        }
    }

    /// Lance la moyenne de 10 lectures (environ 0,4 s) ; le point est posé à leur médiane.
    func addPoint() {
        guard target != nil, sampling == nil else { return }
        if mode == .depth && contour.isEmpty { return }
        samples = []
        samplingFrames = 0
        sampling = 0
    }

    /// Fin de la moyenne : pose le point avec les lectures obtenues (au moins 4), sinon annule avec une vibration.
    private func finishSampling() {
        if samples.count >= 4, let m = Calc.median(samples) {
            commit(m)
        } else {
            sampling = nil
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }

    private func commit(_ p: SIMD3<Float>) {
        sampling = nil
        pointQuality.append(quality.score)
        pointSigma.append(quality.sigma)
        switch mode {
        case .contour: contour.append(p)
        case .depth: depthPoints.append(p)
        case .height: heightPoints.append(p)
        case .scan: basePoints.append(p); scan = nil
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        rebuild()
    }

    func undo() {
        _ = pointQuality.popLast(); _ = pointSigma.popLast()
        switch mode {
        case .contour: _ = contour.popLast()
        case .depth: _ = depthPoints.popLast()
        case .height: _ = heightPoints.popLast()
        case .scan: _ = basePoints.popLast(); scan = nil
        }
        rebuild()
    }

    func reset() {
        contour = []
        depthPoints = []
        basePoints = []
        heightPoints = []
        scan = nil
        pointQuality = []; pointSigma = []; scanSectors = []
        rebuild()
    }

    /// Affiche le maillage 3D du LiDAR seulement en mode scan.
    private func applyMode() {
        arView?.debugOptions = mode == .scan ? [.showSceneUnderstanding] : []
    }

    /// Lit le maillage LiDAR accumulé pendant le tour du tas, puis calcule le volume hors du fil principal.
    func computeScan() {
        guard basePoints.count >= 3, !computing, let frame = arView?.session.currentFrame else { return }
        computing = true
        var tris: [SIMD3<Float>] = []
        for case let m as ARMeshAnchor in frame.anchors {
            let g = m.geometry, T = m.transform
            let vs = g.vertices, fs = g.faces
            var verts = [SIMD3<Float>]()
            verts.reserveCapacity(vs.count)
            let vp = vs.buffer.contents()
            for i in 0..<vs.count {
                let f = vp.advanced(by: vs.offset + vs.stride * i).assumingMemoryBound(to: Float.self)
                let w = T * SIMD4<Float>(f[0], f[1], f[2], 1)
                verts.append(SIMD3(w.x, w.y, w.z))
            }
            let ip = fs.buffer.contents()
            let per = fs.indexCountPerPrimitive
            tris.reserveCapacity(tris.count + fs.count * 3)
            for face in 0..<fs.count {
                for c in 0..<3 {
                    let o = (face * per + c) * fs.bytesPerIndex
                    let idx = fs.bytesPerIndex == 4
                        ? Int(ip.load(fromByteOffset: o, as: UInt32.self))
                        : Int(ip.load(fromByteOffset: o, as: UInt16.self))
                    if idx < verts.count { tris.append(verts[idx]) }
                }
            }
        }
        let base = basePoints
        Task.detached(priority: .userInitiated) { [weak self] in
            let r = Calc.stockpile(triangles: tris, base: base)
            await MainActor.run {
                self?.scan = r
                self?.computing = false
                UINotificationFeedbackGenerator().notificationOccurred(r == nil ? .error : .success)
            }
        }
    }

    func snapshot(_ done: @escaping @MainActor (UIImage?) -> Void) {
        guard let v = arView else { done(nil); return }
        // Si la photo tarde, on enregistre quand même sans elle
        let flag = OnceFlag()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            MainActor.assumeIsolated { if flag.claim() { done(nil) } }
        }
        v.snapshot(saveToHDR: false) { img in
            Task { @MainActor in
                if flag.claim() { done(img) }
            }
        }
    }

    // MARK: Boucle d'affichage

    private func onFrame() {
        guard let v = arView, v.bounds.width > 0 else { return }
        frame += 1
        guard frame % 2 == 0 else { return } // 30 visées par seconde suffisent

        let c = CGPoint(x: v.bounds.midX, y: v.bounds.midY)
        if let r = v.raycast(from: c, allowing: .estimatedPlane, alignment: .any).first {
            let t = r.worldTransform.columns.3
            target = SIMD3(t.x, t.y, t.z)
        } else {
            target = nil
        }
        let has = target != nil
        if has != hasTarget { hasTarget = has }

        // Lectures récentes (pour le tremblement) ; on repart à zéro si la visée change de place
        if let t = target {
            if let l = recent.last, simd_distance(l, t) > 0.15 { recent = [] }
            recent.append(t)
            if recent.count > 12 { recent.removeFirst() }
            if sampling != nil {
                samples.append(t)
                sampling = Double(samples.count) / 10
                if samples.count >= 10, let m = Calc.median(samples) { commit(m) }
            }
        }
        // Jamais plus de 1,5 s (45 visées) : on pose avec ce qu'on a, ou on annule clairement
        if sampling != nil {
            samplingFrames += 1
            if target == nil || samplingFrames >= 45 { finishSampling() }
        }
        // Vitesse de l'iPhone
        let cm = v.cameraTransform.matrix
        let camPos = SIMD3(cm.columns.3.x, cm.columns.3.y, cm.columns.3.z)
        if let f = v.session.currentFrame {
            if let l = lastCam, f.timestamp > l.t { speed = Double(simd_distance(camPos, l.pos)) / (f.timestamp - l.t) }
            lastCam = (camPos, f.timestamp)
        }
        // Côtés du tas déjà vus
        if mode == .scan, basePoints.count >= 3 {
            let cxz = basePoints.reduce(SIMD3<Float>.zero, +) / Float(basePoints.count)
            let dx = camPos.x - cxz.x, dz = camPos.z - cxz.z
            let dist = hypot(dx, dz)
            if dist > 0.4 && dist < 6 {
                let sector = Int(((atan2(dz, dx) + .pi) / (2 * .pi) * 12).rounded(.down)) % 12
                if !scanSectors.contains(sector) { scanSectors.insert(sector) }
            }
        }

        guard frame % 6 == 0 else { return } // cotes à l'écran et jauge : 10 fois par seconde
        updateLabels(v)
        updateQuality(v, camPos: camPos)
        if frame % 30 == 0 { updateStatus(v) }
    }

    private func updateQuality(_ v: ARView, camPos: SIMD3<Float>) {
        guard let f = v.session.currentFrame else { return }
        var q = QualityInput()
        switch f.camera.trackingState {
        case .normal: q.tracking = 0
        case .limited: q.tracking = 1
        case .notAvailable: q.tracking = 2
        }
        q.hasTarget = target != nil
        q.distance = target.map { Double(simd_distance($0, camPos)) }
        q.jitterMM = recent.count >= 5 ? Calc.jitter(recent) * 1000 : 0
        q.speed = speed
        q.lux = f.lightEstimate.map { Double($0.ambientIntensity) }
        q.lidar = lidar
        q.confidence = centerConfidence(f)
        let r = Quality.evaluate(q)
        if r != quality { quality = r }
    }

    /// Confiance du LiDAR au centre de l'image : 0 faible, 1 moyenne, 2 élevée.
    private func centerConfidence(_ f: ARFrame) -> Int? {
        guard let map = f.sceneDepth?.confidenceMap else { return nil }
        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(map) else { return nil }
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map), row = CVPixelBufferGetBytesPerRow(map)
        return Int(base.load(fromByteOffset: (h / 2) * row + w / 2, as: UInt8.self))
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
                add("c\(i)", (a + b) / 2, Fmt.S(Calc.distance(a, b), units), jaune)
            }
        }
        // Angle de chaque coin du contour : vert si d'équerre (±1,5°), orange sinon
        if contour.count >= 3 && (mode == .contour || mode == .depth) {
            let p2 = contour.map { SIMD2(Double($0.x), Double($0.z)) }
            for (i, a) in Geo2.cornerAngles(p2).enumerated() where a < 175 {
                add("a\(i)", contour[i] + SIMD3<Float>(0, 0.04, 0), "\(Fmt.num(a, 1))°", abs(a - 90) < 1.5 ? .green : .orange)
            }
        }
        let nb = basePoints.count
        if nb >= 2 {
            for i in 0..<(nb >= 3 ? nb : nb - 1) {
                let a = basePoints[i], b = basePoints[(i + 1) % nb]
                add("b\(i)", (a + b) / 2, Fmt.S(Calc.distance(a, b), units), .orange)
            }
        }
        for i in stride(from: 0, to: heightPoints.count - 1, by: 2) {
            let a = heightPoints[i], b = heightPoints[i + 1]
            add("h\(i)", (a + b) / 2, "H " + Fmt.S(Double(abs(b.y - a.y)), units), .green)
        }
        for (i, p) in depthPoints.enumerated() {
            if let r = ref(at: p) {
                let top = SIMD3(p.x, r, p.z)
                add("d\(i)", (p + top) / 2, Fmt.S(Double(abs(r - p.y)), units), .cyan)
            }
        }
        labels = out

        var live: String?
        if let t = target {
            if mode == .height, heightPoints.count % 2 == 1, let last = heightPoints.last {
                live = "H " + Fmt.S(Double(abs(t.y - last.y)), units)
            } else if mode == .scan, let last = basePoints.last {
                live = Fmt.S(Calc.distance(last, t), units)
            } else if mode == .contour, let last = contour.last {
                live = Fmt.S(Calc.distance(last, t), units)
            } else if mode == .depth, let r = ref(at: t) {
                live = "Prof. " + Fmt.S(Double(abs(r - t.y)), units)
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
        for (i, p) in heightPoints.enumerated() {
            root.addChild(sphere(p, .systemGreen))
            if i % 2 == 1 { root.addChild(line(heightPoints[i - 1], p, .systemGreen)) }
        }
        let o = UIColor.systemOrange
        for p in basePoints { root.addChild(sphere(p, o)) }
        if basePoints.count >= 2 {
            for i in 0..<(basePoints.count - 1) { root.addChild(line(basePoints[i], basePoints[i + 1], o)) }
        }
        if basePoints.count >= 3, let last = basePoints.last { root.addChild(line(last, basePoints[0], o.withAlphaComponent(0.6))) }
        for p in depthPoints {
            root.addChild(sphere(p, .systemCyan))
            if let r = ref(at: p) { root.addChild(line(p, SIMD3(p.x, r, p.z), .systemCyan)) }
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
        v.renderOptions.insert([.disableMotionBlur, .disableDepthOfField, .disableHDR])
        let cfg = ARWorldTrackingConfiguration()
        switch model.task {
        case .scan:
            // Seul le scan de tas utilise le maillage LiDAR (le plus gourmand)
            cfg.planeDetection = [.horizontal]
            if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) { cfg.sceneReconstruction = .mesh }
        case .surface:
            cfg.planeDetection = [.horizontal]
        case .height:
            cfg.planeDetection = [.horizontal, .vertical]
        }
        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            cfg.frameSemantics.insert(.sceneDepth)   // confiance du LiDAR pour la jauge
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

    static func dismantleUIView(_ uiView: ARView, coordinator: ()) {
        uiView.session.pause()
    }
}

/// Garantit qu'une action n'est exécutée qu'une fois (photo reçue ou délai dépassé).
final class OnceFlag: @unchecked Sendable {
    private var used = false
    private let lock = NSLock()
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if used { return false }
        used = true
        return true
    }
}
