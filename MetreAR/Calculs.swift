import Foundation
import simd

/// Géométrie des points posés dans l'espace (ARKit : y = vertical, en mètres).
enum Calc {
    static func distance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Double {
        Double(simd_distance(a, b))
    }

    /// Somme des côtés, contour fermé dès 3 points.
    static func perimeter(_ p: [SIMD3<Float>]) -> Double {
        guard p.count >= 2 else { return 0 }
        var s = 0.0
        for i in 0..<(p.count - 1) { s += distance(p[i], p[i + 1]) }
        if p.count >= 3, let last = p.last { s += distance(last, p[0]) }
        return s
    }

    /// Aire en plan (projection horizontale), formule du lacet.
    /// Les points doivent être posés dans l'ordre, en faisant le tour.
    static func area(_ p: [SIMD3<Float>]) -> Double {
        guard p.count >= 3 else { return 0 }
        var s = 0.0
        for i in 0..<p.count {
            let a = p[i], b = p[(i + 1) % p.count]
            s += Double(a.x) * Double(b.z) - Double(b.x) * Double(a.z)
        }
        return abs(s) / 2
    }

    /// Profondeur de chaque point de fond, à la verticale sous le niveau moyen du contour.
    /// Profondeur de chaque point de fond, à la verticale sous le plan du terrain ajusté aux points du contour
    /// (juste aussi sur un terrain en pente) ; hauteur moyenne si moins de 3 points.
    static func depths(contour: [SIMD3<Float>], bottoms: [SIMD3<Float>]) -> [Double] {
        guard !contour.isEmpty else { return [] }
        return bottoms.map { b in Double(abs((referenceY(contour, x: b.x, z: b.z) ?? b.y) - b.y)) }
    }

    /// Hauteur du terrain de référence à la verticale de (x, z).
    static func referenceY(_ contour: [SIMD3<Float>], x: Float, z: Float) -> Float? {
        guard !contour.isEmpty else { return nil }
        guard contour.count >= 3 else { return meanHeight(contour) }
        let g = groundPlane(contour)
        return Float(g.a * Double(x) + g.b * Double(z) + g.c)
    }

    /// Médiane, axe par axe, d'une série de lectures (élimine les valeurs aberrantes).
    static func median(_ p: [SIMD3<Float>]) -> SIMD3<Float>? {
        guard !p.isEmpty else { return nil }
        func m(_ v: [Float]) -> Float { let s = v.sorted(); return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2 }
        return SIMD3(m(p.map(\.x)), m(p.map(\.y)), m(p.map(\.z)))
    }

    /// Tremblement : écart quadratique moyen des lectures autour de leur moyenne (m).
    static func jitter(_ p: [SIMD3<Float>]) -> Double {
        guard p.count >= 2 else { return 0 }
        let c = p.reduce(SIMD3<Float>.zero, +) / Float(p.count)
        return sqrt(p.reduce(0) { $0 + Double(simd_distance_squared($1, c)) } / Double(p.count))
    }

    /// Hauteur moyenne des points du contour : sert de niveau de référence pour la profondeur.
    static func meanHeight(_ p: [SIMD3<Float>]) -> Float? {
        guard !p.isEmpty else { return nil }
        return p.map(\.y).reduce(0, +) / Float(p.count)
    }
}

enum U {
    static let ft = 0.3048
    static let inch = 0.0254
    static let ft2 = 0.09290304
    static let ft3 = 0.0283168466
    static let yd3 = 0.764554858
}

struct Material: Identifiable, Hashable {
    let id: Int
    let name: String
    /// Masse volumique en vrac (t/m³) selon l'humidité : faible, moyenne, élevée, très élevée.
    /// Valeurs moyennes approximatives, à confirmer avec le fournisseur ou un billet de pesée.
    let densities: [Double]
    /// Foisonnement moyen (%) : augmentation de volume entre le sol en place et le matériau excavé, en vrac.
    /// Valeurs moyennes des tables de terrassement ; varient selon le compactage et l'humidité.
    var swell: Double = 0
    func density(_ humidity: Int) -> Double { densities[min(max(humidity, 0), densities.count - 1)] }
}

/// Mode de calcul du foisonnement.
enum SwellMode: String, CaseIterable, Identifiable {
    case auto = "Automatique", manual = "Manuel", none = "Aucun"
    var id: String { rawValue }

    /// Pourcentage appliqué selon le mode, le matériau et la valeur manuelle.
    func percent(material: Material, manual: Double) -> Double {
        switch self {
        case .auto: return material.swell
        case .manual: return manual
        case .none: return 0
        }
    }
}

let humidityLevels = ["Faible", "Moyenne", "Élevée", "Très élevée"]

let materials: [Material] = [
    Material(id: 0, name: "Aucun", densities: [0, 0, 0, 0]),
    Material(id: 1, name: "Béton (frais)", densities: [2.4, 2.4, 2.4, 2.4]),
    Material(id: 2, name: "Gravier / pierre concassée", densities: [1.5, 1.6, 1.7, 1.8], swell: 15),
    Material(id: 3, name: "Sable", densities: [1.45, 1.6, 1.8, 1.95], swell: 12),
    Material(id: 4, name: "Terre / remblai", densities: [1.3, 1.5, 1.7, 1.9], swell: 25),
    Material(id: 5, name: "Terre noire / végétale", densities: [1.0, 1.2, 1.4, 1.6], swell: 25),
    Material(id: 6, name: "Argile", densities: [1.4, 1.6, 1.8, 2.0], swell: 35),
    Material(id: 7, name: "Asphalte", densities: [2.3, 2.3, 2.3, 2.3]),
    Material(id: 8, name: "Paillis", densities: [0.3, 0.4, 0.55, 0.7]),
    Material(id: 9, name: "Roc dynamité", densities: [1.7, 1.75, 1.8, 1.85], swell: 60),
    // Agrégats calibrés : densité régulière, estimation fiable (valeurs moyennes en vrac)
    Material(id: 10, name: "Pierre nette ¾″", densities: [1.45, 1.5, 1.55, 1.6], swell: 10),
    Material(id: 11, name: "0-¾″ (MG-20)", densities: [1.7, 1.8, 1.9, 2.0], swell: 15),
    Material(id: 12, name: "0-2½″ (MG-56)", densities: [1.75, 1.85, 1.95, 2.05], swell: 15),
]

extension Material {
    /// Famille de matériaux, regroupés par comportement (densité, foisonnement, humidité).
    var group: String {
        switch id {
        case 2, 10, 11, 12: return "Agrégats"
        case 3: return "Sables"
        case 4, 5, 6: return "Terres"
        case 9: return "Roc"
        case 1, 7: return "Béton et asphalte"
        default: return "Autre"
        }
    }
    /// Fiabilité d'une estimation de tonnage à partir d'un volume.
    var precision: String {
        switch group {
        case "Agrégats", "Sables", "Béton et asphalte": return "Bonne"
        case "Terres": return "Moyenne (varie avec l'humidité)"
        default: return "Faible (marge élevée)"
        }
    }
    static func named(_ name: String) -> Material? {
        materials.first { name.hasPrefix($0.name) && $0.id != 0 }
    }
}

/// Ordre d'affichage des familles dans le bilan.
let materialGroups = ["Agrégats", "Sables", "Terres", "Roc", "Béton et asphalte", "Autre"]

enum Fmt {
    static let fr = Locale(identifier: "fr_CA")

    static func num(_ x: Double, _ d: Int = 2) -> String {
        x.formatted(.number.precision(.fractionLength(0...d)).locale(fr))
    }

    static func len(_ m: Double, imperial: Bool) -> String {
        if !imperial { return m < 1 ? "\(num(m * 100, 1)) cm" : "\(num(m)) m" }
        return ftIn(m)
    }

    /// Pieds-pouces au 1/8 de pouce près, comme sur un ruban : 32′ 4 ½″.
    static func ftIn(_ m: Double) -> String {
        let eighths = Int((abs(m) / U.inch * 8).rounded())
        let ft = eighths / 96, rem = eighths % 96
        let inch = rem / 8, frac = ["", "⅛", "¼", "⅜", "½", "⅝", "¾", "⅞"][rem % 8]
        let inStr = inch == 0 && !frac.isEmpty ? frac : "\(inch)\(frac.isEmpty ? "" : " " + frac)"
        return ft == 0 ? "\(inStr)″" : "\(ft)′ \(inStr)″"
    }

    /// Longueur selon l'unité choisie dans les réglages.
    static func L(_ m: Double, _ u: UnitPref = .current) -> String {
        switch u {
        case .imperial: return ftIn(m)
        case .metric: return m < 1 ? "\(num(m * 100, 1)) cm" : "\(num(m)) m"
        case .mm: return "\(num(m * 1000, 0)) mm"
        }
    }
    /// Aire selon l'unité choisie (pi² en impérial, m² sinon).
    static func A(_ a: Double, _ u: UnitPref = .current) -> String {
        u == .imperial ? "\(num(a / U.ft2, 1)) pi²" : "\(num(a)) m²"
    }
    /// Volume selon l'unité choisie (verges cubes en impérial, m³ sinon).
    static func V(_ v: Double, _ u: UnitPref = .current) -> String {
        u == .imperial ? yd3(v) : "\(num(v, 2)) m³"
    }

    static func area(_ a: Double, imperial: Bool) -> String {
        imperial ? "\(num(a / U.ft2, 1)) pi²" : "\(num(a)) m²"
    }

    static func vol(_ v: Double, imperial: Bool) -> String {
        imperial ? "\(num(v / U.ft3, 1)) pi³" : "\(num(v, 3)) m³"
    }

    static func yd3(_ v: Double) -> String { "\(num(v / U.yd3)) vg³" }
}

// MARK: - Scan d'un tas (maillage LiDAR)

struct StockpileResult: Equatable {
    let volume: Double      // m³ au-dessus du sol, dans le contour de base
    let baseArea: Double    // m²
    let maxHeight: Double   // m
    let coverage: Double    // part du contour couverte par le maillage (0 à 1)
}

extension Calc {
    /// Plan du sol y = a·x + b·z + c ajusté aux points de base (moindres carrés).
    /// Gère un terrain en pente. Repli sur la hauteur moyenne si les points sont alignés.
    static func groundPlane(_ p: [SIMD3<Float>]) -> (a: Double, b: Double, c: Double) {
        guard !p.isEmpty else { return (0, 0, 0) }
        let n = Double(p.count)
        // Coordonnées centrées pour un calcul stable
        let mx = p.map { Double($0.x) }.reduce(0, +) / n
        let mz = p.map { Double($0.z) }.reduce(0, +) / n
        let my = p.map { Double($0.y) }.reduce(0, +) / n
        var sxx = 0.0, szz = 0.0, sxz = 0.0, sxy = 0.0, szy = 0.0
        for v in p {
            let x = Double(v.x) - mx, z = Double(v.z) - mz, y = Double(v.y) - my
            sxx += x * x; szz += z * z; sxz += x * z; sxy += x * y; szy += z * y
        }
        let d = sxx * szz - sxz * sxz
        guard p.count >= 3, d > 1e-6 * max(sxx * szz, 1e-12) else { return (0, 0, my) }
        let a = (sxy * szz - szy * sxz) / d
        let b = (szy * sxx - sxy * sxz) / d
        return (a, b, my - a * mx - b * mz)
    }

    /// Point (x, z) à l'intérieur du polygone formé par les points (vue en plan).
    static func inside(_ x: Double, _ z: Double, _ poly: [SIMD3<Float>]) -> Bool {
        var c = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let xi = Double(poly[i].x), zi = Double(poly[i].z)
            let xj = Double(poly[j].x), zj = Double(poly[j].z)
            if (zi > z) != (zj > z) && x < (xj - xi) * (z - zi) / (zj - zi) + xi { c.toggle() }
            j = i
        }
        return c
    }

    /// Volume d'un tas : le maillage (triangles, 3 sommets à la suite) est projeté sur une grille
    /// au sol ; chaque case garde la hauteur la plus haute au-dessus du plan du sol.
    /// Les trous du scan sont comblés par la moyenne des cases voisines.
    static func stockpile(triangles: [SIMD3<Float>], base: [SIMD3<Float>], cell: Double = 0.05) -> StockpileResult? {
        guard base.count >= 3, cell > 0 else { return nil }
        let g = groundPlane(base)
        let xs = base.map { Double($0.x) }, zs = base.map { Double($0.z) }
        guard let x0 = xs.min(), let x1 = xs.max(), let z0 = zs.min(), let z1 = zs.max() else { return nil }
        let nx = max(1, Int(ceil((x1 - x0) / cell))), nz = max(1, Int(ceil((z1 - z0) / cell)))
        guard nx * nz <= 4_000_000 else { return nil } // environ 100 m × 100 m à 5 cm

        var inPoly = [Bool](repeating: false, count: nx * nz)
        for i in 0..<nx {
            for k in 0..<nz {
                inPoly[i * nz + k] = inside(x0 + (Double(i) + 0.5) * cell, z0 + (Double(k) + 0.5) * cell, base)
            }
        }
        var h = [Double](repeating: -.infinity, count: nx * nz)
        func ground(_ x: Double, _ z: Double) -> Double { g.a * x + g.b * z + g.c }
        func put(_ x: Double, _ y: Double, _ z: Double) {
            let i = Int((x - x0) / cell), k = Int((z - z0) / cell)
            guard i >= 0, i < nx, k >= 0, k < nz, inPoly[i * nz + k] else { return }
            h[i * nz + k] = max(h[i * nz + k], y - ground(x, z))
        }

        var t = 0
        while t + 2 < triangles.count {
            let p0 = SIMD3<Double>(triangles[t]), p1 = SIMD3<Double>(triangles[t + 1]), p2 = SIMD3<Double>(triangles[t + 2])
            t += 3
            let minX = min(p0.x, p1.x, p2.x), maxX = max(p0.x, p1.x, p2.x)
            let minZ = min(p0.z, p1.z, p2.z), maxZ = max(p0.z, p1.z, p2.z)
            if maxX < x0 || minX > x1 || maxZ < z0 || minZ > z1 { continue }
            // Les sommets comptent toujours (petits triangles plus petits qu'une case)
            put(p0.x, p0.y, p0.z); put(p1.x, p1.y, p1.z); put(p2.x, p2.y, p2.z)
            let d = (p1.z - p2.z) * (p0.x - p2.x) + (p2.x - p1.x) * (p0.z - p2.z)
            guard abs(d) > 1e-12 else { continue } // triangle vertical
            let i0 = max(0, Int(floor((minX - x0) / cell))), i1 = min(nx - 1, Int(floor((maxX - x0) / cell)))
            let k0 = max(0, Int(floor((minZ - z0) / cell))), k1 = min(nz - 1, Int(floor((maxZ - z0) / cell)))
            guard i0 <= i1, k0 <= k1 else { continue }
            for i in i0...i1 {
                let x = x0 + (Double(i) + 0.5) * cell
                for k in k0...k1 {
                    let idx = i * nz + k
                    guard inPoly[idx] else { continue }
                    let z = z0 + (Double(k) + 0.5) * cell
                    let l0 = ((p1.z - p2.z) * (x - p2.x) + (p2.x - p1.x) * (z - p2.z)) / d
                    let l1 = ((p2.z - p0.z) * (x - p2.x) + (p0.x - p2.x) * (z - p2.z)) / d
                    let l2 = 1 - l0 - l1
                    if l0 < -1e-9 || l1 < -1e-9 || l2 < -1e-9 { continue }
                    h[idx] = max(h[idx], l0 * p0.y + l1 * p1.y + l2 * p2.y - ground(x, z))
                }
            }
        }

        let total = inPoly.filter { $0 }.count
        guard total > 0 else { return nil }
        var filled = 0
        for i in h.indices where inPoly[i] && h[i].isFinite { filled += 1 }

        // Combler les trous avec la moyenne des voisins
        for _ in 0..<60 {
            var next = h
            var changed = false
            for i in 0..<nx {
                for k in 0..<nz {
                    let idx = i * nz + k
                    guard inPoly[idx], !h[idx].isFinite else { continue }
                    var s = 0.0, c = 0.0
                    for (di, dk) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                        let a = i + di, b = k + dk
                        guard a >= 0, a < nx, b >= 0, b < nz else { continue }
                        let v = h[a * nz + b]
                        if v.isFinite { s += v; c += 1 }
                    }
                    if c > 0 { next[idx] = s / c; changed = true }
                }
            }
            h = next
            if !changed { break }
        }

        var vol = 0.0, maxH = 0.0
        for i in h.indices where inPoly[i] {
            let v = h[i].isFinite ? min(max(h[i], 0), 20) : 0
            vol += v
            maxH = max(maxH, v)
        }
        return StockpileResult(volume: vol * cell * cell, baseArea: Double(total) * cell * cell,
                               maxHeight: maxH, coverage: Double(filled) / Double(total))
    }
}

// MARK: - Plan à l'échelle

enum PlanScale {
    /// Échelles d'architecture courantes (1:N).
    static let scales = [10, 20, 25, 50, 75, 100, 125, 200, 250, 500, 1000, 2000, 5000, 10000]

    /// Points PDF (1/72 po) par mètre réel à l'échelle 1:N. 1 m réel = 1000/N mm sur papier.
    static func pointsPerMeter(_ n: Int) -> Double { 1000.0 / Double(n) * 72.0 / 25.4 }

    /// Plus grande échelle (le plus de détail) où un dessin de w × h mètres tient dans une zone de boxW × boxH points.
    static func best(width w: Double, height h: Double, boxW: Double, boxH: Double) -> Int {
        for n in scales where w * pointsPerMeter(n) <= boxW && h * pointsPerMeter(n) <= boxH { return n }
        return scales[scales.count - 1]
    }

    /// Longueur « ronde » de la barre d'échelle : environ le quart de la largeur du dessin.
    static func barLength(drawingWidth w: Double) -> Double {
        let target = max(w / 4, 0.1)
        let nice = [0.1, 0.2, 0.25, 0.5, 1, 2, 2.5, 5, 10, 20, 25, 50, 100, 200, 250, 500]
        return nice.last(where: { $0 <= target }) ?? 0.1
    }

    /// Espacement de la grille (m) pour que les lignes restent à au moins ~14 points l'une de l'autre.
    static func gridStep(_ n: Int) -> Double {
        let ppm = pointsPerMeter(n)
        return [0.1, 0.25, 0.5, 1, 2, 5, 10, 20, 50, 100].first(where: { $0 * ppm >= 14 }) ?? 100
    }
}

// MARK: - Équerrage d'un contour (vue en plan)

enum Geo2 {
    typealias P = SIMD2<Double>

    static func area(_ p: [P]) -> Double {
        guard p.count >= 3 else { return 0 }
        var s = 0.0
        for i in 0..<p.count { let a = p[i], b = p[(i + 1) % p.count]; s += a.x * b.y - b.x * a.y }
        return abs(s) / 2
    }

    static func perimeter(_ p: [P]) -> Double {
        guard p.count >= 2 else { return 0 }
        var s = 0.0
        for i in 0..<(p.count - 1) { s += simd_distance(p[i], p[i + 1]) }
        if p.count >= 3 { s += simd_distance(p[p.count - 1], p[0]) }
        return s
    }

    /// Direction principale des murs (radians, entre -45° et 45°) : moyenne des angles des côtés
    /// modulo 90°, pondérée par leur longueur.
    static func dominantAngle(_ p: [P]) -> Double {
        guard p.count >= 2 else { return 0 }
        var c = 0.0, s = 0.0
        let n = p.count >= 3 ? p.count : p.count - 1
        for i in 0..<n {
            let d = p[(i + 1) % p.count] - p[i]
            let l = simd_length(d)
            guard l > 1e-9 else { continue }
            let a = atan2(d.y, d.x)
            c += l * cos(4 * a); s += l * sin(4 * a)
        }
        return atan2(s, c) / 4
    }

    static func rotate(_ p: [P], by a: Double) -> [P] {
        let c = cos(a), s = sin(a)
        return p.map { P($0.x * c - $0.y * s, $0.x * s + $0.y * c) }
    }

    /// Angle intérieur (degrés) à chaque sommet d'un contour fermé.
    static func cornerAngles(_ p: [P]) -> [Double] {
        guard p.count >= 3 else { return [] }
        return p.indices.map { i in
            let a = p[(i - 1 + p.count) % p.count] - p[i], b = p[(i + 1) % p.count] - p[i]
            let la = simd_length(a), lb = simd_length(b)
            guard la > 1e-9, lb > 1e-9 else { return 180 }
            return acos(max(-1, min(1, simd_dot(a, b) / (la * lb)))) * 180 / .pi
        }
    }

    /// Retire les points en double (moins de `minDist` m) et les points presque alignés (moins de `minTurn`°).
    static func clean(_ input: [P], minDist: Double = 0.05, minTurn: Double = 4) -> [P] {
        var p = [P]()
        for q in input where p.last.map({ simd_distance($0, q) >= minDist }) ?? true { p.append(q) }
        if p.count >= 3, simd_distance(p[0], p[p.count - 1]) < minDist { p.removeLast() }
        var changed = true
        while changed && p.count > 3 {
            changed = false
            for i in p.indices {
                let ang = cornerAngles(p)[i]
                if ang > 180 - minTurn {
                    p.remove(at: i); changed = true; break
                }
            }
        }
        return p
    }

    /// Oriente le contour (murs principaux droits) puis redresse les côtés à moins de `tolerance`°
    /// de l'horizontale ou de la verticale. Les côtés vraiment en biais sont conservés.
    /// Renvoie les points orientés, l'angle de rotation appliqué et le nombre de coins redressés.
    static func square(_ input: [P], tolerance: Double = 8) -> (points: [P], rotation: Double, fixed: Int) {
        let rot = -dominantAngle(input)
        var p = rotate(input, by: rot)
        guard p.count >= 3 else { return (p, rot, 0) }
        let before = cornerAngles(p)
        let n = p.count
        var px = Array(0..<n), pz = Array(0..<n)
        func find(_ a: inout [Int], _ i: Int) -> Int { var i = i; while a[i] != i { a[i] = a[a[i]]; i = a[i] }; return i }
        for i in 0..<n {
            let j = (i + 1) % n
            let d = p[j] - p[i]
            var a = abs(atan2(d.y, d.x) * 180 / .pi)
            if a > 90 { a = 180 - a }                       // 0 = horizontal, 90 = vertical
            if a <= tolerance { let ri = find(&pz, i), rj = find(&pz, j); pz[ri] = rj }       // même z
            else if a >= 90 - tolerance { let ri = find(&px, i), rj = find(&px, j); px[ri] = rj } // même x
        }
        var sx = [Int: (Double, Int)](), sz = [Int: (Double, Int)]()
        for i in 0..<n {
            let rx = find(&px, i), rz = find(&pz, i)
            sx[rx, default: (0, 0)].0 += p[i].x; sx[rx, default: (0, 0)].1 += 1
            sz[rz, default: (0, 0)].0 += p[i].y; sz[rz, default: (0, 0)].1 += 1
        }
        for i in 0..<n {
            let ax = sx[find(&px, i)]!, az = sz[find(&pz, i)]!
            p[i] = P(ax.0 / Double(ax.1), az.0 / Double(az.1))
        }
        let after = cornerAngles(p)
        let fixed = zip(before, after).filter { abs($0.0 - 90) > 0.05 && abs($0.1 - 90) < 0.01 }.count
        return (p, rot, fixed)
    }
}


// MARK: - Unités préférées

/// Unité d'affichage choisie dans les réglages. Pieds-pouces par défaut (chantier).
enum UnitPref: String, CaseIterable, Identifiable {
    case imperial = "Pieds-pouces", metric = "Mètres", mm = "Millimètres"
    var id: String { rawValue }
    static let key = "unites"
    static var current: UnitPref { UnitPref(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .imperial }
    var short: String { self == .imperial ? "pi" : (self == .metric ? "m" : "mm") }
}

// MARK: - Ossature de bois (charpente légère)

enum WasteRule: String, CaseIterable, Identifiable {
    case perTenFeet = "+1 / 10 pi", percent = "Pourcentage", none = "Aucune"
    var id: String { rawValue }
}

struct FramingOpening { var width: Double; var height: Double; var isDoor: Bool }   // mètres

struct FramingResult: Equatable {
    var baseStuds = 0, cornerStuds = 0, openingStuds = 0, removedStuds = 0, wasteStuds = 0, tStuds = 0
    var studs: Int { baseStuds + cornerStuds + openingStuds - removedStuds + tStuds + wasteStuds }
    var studLengthIn = 0.0
    var studLabel = ""
    var studStockFt = 0              // longueur à acheter (pi) en longueurs pleines, 0 si précoupé
    var cripples = 0
    var plateLinearFt = 0.0
    var platePieces = 0
    var plateWaste = 0
    var headers: [Double] = []         // longueur de chaque linteau (po), 2 plis chacun
    var wallFeet = 0.0
}

enum Framing {
    /// Longueurs de bois vendues (pi).
    static let stockLengths = [8, 10, 12, 14, 16, 18, 20]

    /// Pièces à acheter pour couvrir une lisse ou une sablière d'un mur : une pièce si le mur fait 16 pi ou moins,
    /// sinon des 16 pi et une pièce pour le reste.
    static func plateCuts(lengthFt l: Double) -> [Int] {
        guard l > 0.01 else { return [] }
        func fit(_ x: Double) -> Int { [8, 10, 12, 14, 16].first { Double($0) >= x - 1e-6 } ?? 16 }
        if l <= 16 + 1e-6 { return [fit(l)] }
        let full = Int(l / 16 + 1e-9)
        let rest = l - Double(full) * 16
        return Array(repeating: 16, count: full) + (rest > 0.05 ? [fit(rest)] : [])
    }

    /// Longueurs de montants vendues : précoupés (8, 9, 10 pi de mur) puis longueurs pleines.
    static let studStock: [(inches: Double, label: String)] = [
        (92.625, "92 ⅝″ (précoupé mur 8 pi)"), (104.625, "104 ⅝″ (précoupé mur 9 pi)"),
        (116.625, "116 ⅝″ (précoupé mur 10 pi)"), (144, "12 pi"), (168, "14 pi"), (192, "16 pi"), (240, "20 pi"),
    ]

    /// - walls : longueurs des murs (m) ; corners : nombre de coins ; spacing : entraxe (po) ;
    ///   plates : 3 = 1 lisse + 2 sablières ; plateStockFt : longueur des pièces de lisse.
    static func compute(walls: [Double], wallHeight: Double, spacing: Double = 16, corners: Int,
                        openings: [FramingOpening], waste: WasteRule = .perTenFeet, wastePct: Double = 10,
                        plates: Int = 3, plateStockFt: Double = 16,
                        fullLength: Bool = false, cutMarginIn: Double = 6) -> FramingResult {
        var r = FramingResult()
        // Tolérance : 32 pi en pouces donne 384,000000001 à cause des conversions
        r.baseStuds = walls.filter { $0 > 0.01 }.map { Int(ceil($0 / U.inch / spacing - 1e-6)) + 1 }.reduce(0, +)
        r.cornerStuds = 2 * max(0, corners)
        for o in openings {
            let wIn = o.width / U.inch
            let removed = Int(floor(wIn / spacing + 1e-6))
            r.removedStuds += removed
            r.openingStuds += 4                                   // 2 montants + 2 montants nains
            r.cripples += (removed + 1) * (o.isDoor ? 1 : 2)      // au-dessus (et au-dessous d'une fenêtre)
            r.headers.append(wIn + 3)
        }
        r.wallFeet = walls.reduce(0, +) / U.ft
        let needed = wallHeight / U.inch - 1.5 * Double(plates)
        if fullLength {
            // Règle de chantier : mur de 8 pi ou moins → 2x4 × 8 pi ;
            // au-dessus, première longueur vendue plus longue que le mur (9 pi → 10 pi, 10 pi → 12 pi)
            let hIn = wallHeight / U.inch
            let ft = hIn <= 96.5 ? 8 : (stockLengths.first { Double($0) * 12 > hIn + 0.5 } ?? stockLengths[stockLengths.count - 1])
            r.studStockFt = ft
            r.studLengthIn = Double(ft) * 12
            r.studLabel = "\(ft) pi"
        } else {
            let stock = studStock.first { $0.inches >= needed - 0.5 } ?? studStock[studStock.count - 1]
            r.studLengthIn = stock.inches
            r.studLabel = stock.label
        }
        r.plateLinearFt = r.wallFeet * Double(plates)
        r.platePieces = Int(ceil(r.plateLinearFt / plateStockFt - 1e-9))
        switch waste {
        case .perTenFeet:
            r.wasteStuds = Int(ceil(r.wallFeet / 10 - 1e-9))
            r.plateWaste = Int(ceil(r.plateLinearFt / plateStockFt / 10 - 1e-9))
        case .percent:
            let base = r.baseStuds + r.cornerStuds + r.openingStuds - r.removedStuds
            r.wasteStuds = Int(ceil(Double(base) * wastePct / 100 - 1e-9))
            r.plateWaste = Int(ceil(Double(r.platePieces) * wastePct / 100 - 1e-9))
        case .none: break
        }
        return r
    }
}


// MARK: - Pouces et échelles impériales

extension Fmt {
    static let eighths = ["", "⅛", "¼", "⅜", "½", "⅝", "¾", "⅞"]

    /// Pouces seulement, au 1/8 : 36″, 35 ½″ (portes, fenêtres, profondeurs).
    static func inches(_ m: Double) -> String {
        let e = Int((abs(m) / U.inch * 8).rounded())
        let i = e / 8, f = eighths[e % 8]
        return i == 0 && !f.isEmpty ? "\(f)″" : "\(i)\(f.isEmpty ? "" : " " + f)″"
    }

    /// Petite dimension (moins de 4 pi) : en pouces en impérial, sinon comme L().
    static func S(_ m: Double, _ u: UnitPref = .current) -> String {
        u == .imperial && abs(m) < 4 * U.ft ? inches(m) : L(m, u)
    }

    /// Dimension d'une ouverture : 36″ × 80″ · 0,91 × 2,03 m · 914 × 2 032 mm.
    static func opening(_ w: Double, _ h: Double, _ u: UnitPref = .current) -> String {
        switch u {
        case .imperial: return "\(inches(w)) × \(inches(h))"
        case .metric: return "\(num(w)) × \(num(h)) m"
        case .mm: return "\(num(w * 1000, 0)) × \(num(h * 1000, 0)) mm"
        }
    }
}

extension PlanScale {
    /// Échelles d'architecte impériales : (1:N, libellé).
    static let imperialScales: [(n: Int, label: String)] = [
        (12, "1″ = 1′-0″"), (16, "¾″ = 1′-0″"), (24, "½″ = 1′-0″"), (32, "⅜″ = 1′-0″"), (48, "¼″ = 1′-0″"),
        (64, "³⁄₁₆″ = 1′-0″"), (96, "⅛″ = 1′-0″"), (192, "¹⁄₁₆″ = 1′-0″"), (384, "¹⁄₃₂″ = 1′-0″"), (768, "¹⁄₆₄″ = 1′-0″"),
    ]

    static func best(width w: Double, height h: Double, boxW: Double, boxH: Double, imperial: Bool) -> Int {
        guard imperial else { return best(width: w, height: h, boxW: boxW, boxH: boxH) }
        for s in imperialScales where w * pointsPerMeter(s.n) <= boxW && h * pointsPerMeter(s.n) <= boxH { return s.n }
        return imperialScales[imperialScales.count - 1].n
    }

    static func label(_ n: Int, imperial: Bool) -> String {
        if imperial, let s = imperialScales.first(where: { $0.n == n }) { return "\(s.label)  (1:\(n))" }
        return "1:\(n)"
    }

    /// Barre d'échelle en pieds ronds (renvoie des mètres).
    static func barLength(drawingWidth w: Double, imperial: Bool) -> Double {
        guard imperial else { return barLength(drawingWidth: w) }
        let target = max(w / U.ft / 4, 1)
        let nice: [Double] = [1, 2, 4, 5, 8, 10, 16, 20, 25, 50, 100, 200]
        return (nice.last(where: { $0 <= target }) ?? 1) * U.ft
    }

    /// Grille en pieds ronds (renvoie des mètres), lignes à au moins ~14 points.
    static func gridStep(_ n: Int, imperial: Bool) -> Double {
        guard imperial else { return gridStep(n) }
        let ppm = pointsPerMeter(n)
        return ([0.5, 1, 2, 5, 10, 20, 50, 100].first(where: { $0 * U.ft * ppm >= 14 }) ?? 100) * U.ft
    }
}


// MARK: - Composition complète des murs et bon de commande

/// Type de mur (charpente légère, Partie 9).
enum WallType: String, CaseIterable, Identifiable, Codable {
    case exterior = "Extérieur porteur", interiorBearing = "Intérieur porteur", partition = "Cloison"
    var id: String { rawValue }
    var short: String { self == .exterior ? "Ext." : (self == .interiorBearing ? "Int. porteur" : "Cloison") }
    var bearing: Bool { self != .partition }
    /// Faces recouvertes de gypse : l'intérieur seulement pour un mur extérieur, les deux côtés sinon.
    var gypsumFaces: Int { self == .exterior ? 1 : 2 }
}

/// Charge supportée par les murs porteurs.
enum LoadCase: String, CaseIterable, Identifiable {
    case roof = "Toit seulement", roofOne = "Toit + 1 étage", roofTwo = "Toit + 2 étages"
    var id: String { rawValue }
    var level: Int { self == .roof ? 0 : (self == .roofOne ? 1 : 2) }
}

struct WallSpec { var length: Double; var type: WallType }   // m

struct AssemblyInput {
    var walls: [WallSpec]
    var heightIn: Double = 96
    var spacing: Double = 16
    var lumber = "2x4"
    var load: LoadCase = .roof
    var waste: WasteRule = .perTenFeet
    var wastePct: Double = 10
    var corners = 0
    var tJunctions = 0
    var openings: [FramingOpening] = []
    var partitionDoubleTop = true
    var blockingRow = false
    var gypsum4x12 = false
    var ceilingArea: Double = 0         // m², 0 = pas de plafond
    var sheathing = "OSB 7/16″"
    // Tableau officiel des linteaux (toit et plafond seulement)
    var species: LumberSpecies = .spf
    var snowKPa: Double = 2.5
    var supportedM: Double = 4.9         // longueur supportée (≈ moitié de la portée des fermes)
    var fullLengthStuds = true           // montants en longueurs pleines (sinon précoupés)
    var cutMarginIn: Double = 6          // marge de coupe des montants
}

struct OrderLine: Hashable {
    var category: String
    var item: String
    var qty: Int
    var unit: String
    var note: String = ""
}

struct HeaderPick: Hashable {
    var spanIn: Double
    var size: String            // ex. « 3-2x8 », « 2-2x10 », « LVL ou poutre (ingénieur) »
    var lengthIn: Double
    var stockFt: Int
    var plies = 2
    var member = ""             // ex. « 2x8 »
    var fromTable = false       // true : tiré du tableau officiel
    var maxSpanM: Double = 0
}

struct AssemblyResult {
    var framing: FramingResult
    var headers: [HeaderPick] = []
    var anchorBolts = 0
    var sillPieces = 0
    var blockingPieces = 0
    var sheathingSheets = 0
    var gypsumSheets = 0
    var insulationFt2 = 0.0
    var vaporRolls = 0
    var airRolls = 0
    var extNetFt2 = 0.0
    var plateStock: [Int: Int] = [:]     // longueur (pi) → nombre de pièces pour lisses et sablières
    var lines: [OrderLine] = []
}

enum Assembly {
    /// Dimension de linteau suggérée selon la portée et la charge.
    /// Valeur courante de chantier, à valider avec le tableau 9.23.12.3 du code ou un ingénieur.
    static func headerSize(spanIn: Double, wall: WallType, load: LoadCase) -> String {
        if wall == .partition { return "2x4 à plat (non porteur)" }
        var i = spanIn <= 36 ? 0 : (spanIn <= 48 ? 1 : (spanIn <= 72 ? 2 : (spanIn <= 96 ? 3 : 4)))
        i += load.level
        let sizes = ["2-2x6", "2-2x8", "2-2x10", "2-2x12"]
        return i < sizes.count ? sizes[i] : "LVL ou poutre (ingénieur)"
    }

    static func stockFeet(_ inches: Double) -> Int {
        [8, 10, 12, 14, 16, 20].first { Double($0) * 12 >= inches - 1e-6 } ?? 20
    }

    static func compute(_ a: AssemblyInput) -> AssemblyResult {
        let lengths = a.walls.map(\.length)
        var f = Framing.compute(walls: lengths, wallHeight: a.heightIn * U.inch, spacing: a.spacing, corners: a.corners,
                                openings: a.openings, waste: a.waste, wastePct: a.wastePct,
                                fullLength: a.fullLengthStuds, cutMarginIn: a.cutMarginIn)
        f.tStuds = 2 * max(0, a.tJunctions)
        // Lisses et sablières : 1 lisse + 2 sablières pour les murs porteurs ; cloison selon le réglage
        let bearingFt = a.walls.filter { $0.type.bearing }.reduce(0) { $0 + $1.length } / U.ft
        let partFt = a.walls.filter { !$0.type.bearing }.reduce(0) { $0 + $1.length } / U.ft
        f.plateLinearFt = bearingFt * 3 + partFt * (a.partitionDoubleTop ? 3 : 2)
        // Pièces à acheter, mur par mur (1 lisse + 2 sablières, ou 1 + 1 pour une cloison)
        var stock = [Int: Int]()
        for w in a.walls {
            let lines = w.type.bearing || a.partitionDoubleTop ? 3 : 2
            for ft in Framing.plateCuts(lengthFt: w.length / U.ft) { stock[ft, default: 0] += lines }
        }
        f.platePieces = stock.values.reduce(0, +)
        f.plateWaste = a.waste == .perTenFeet ? Int(ceil(f.plateLinearFt / 160 - 1e-9))
            : (a.waste == .percent ? Int(ceil(Double(f.platePieces) * a.wastePct / 100 - 1e-9)) : 0)
        if f.plateWaste > 0 { stock[16, default: 0] += f.plateWaste }

        var r = AssemblyResult(framing: f)
        r.plateStock = stock
        let hFt = a.heightIn / 12
        let ext = a.walls.filter { $0.type == .exterior }
        let extFt = ext.reduce(0) { $0 + $1.length } / U.ft
        let openFt2 = a.openings.reduce(0) { $0 + $1.width * $1.height } / U.ft2
        let mainType: WallType = ext.isEmpty ? (a.walls.first?.type ?? .partition) : .exterior

        // Linteaux (2 plis), un par ouverture, placés sur le type de mur principal
        // Tableau officiel (toit et plafond, 3 plis et plus) : seulement en mur de 2x6, où 3 plis entrent
        let tablePlies = a.lumber == "2x6" ? [3] : []
        r.headers = a.openings.map { o in
            let span = o.width / U.inch
            var h = HeaderPick(spanIn: span, size: headerSize(spanIn: span, wall: mainType, load: a.load),
                               lengthIn: span + 3, stockFt: stockFeet(span + 3))
            let parts = h.size.split(separator: "-")
            if parts.count == 2, let n = Int(parts[0]) { h.plies = n; h.member = String(parts[1]) }
            if mainType.bearing, a.load == .roof, !tablePlies.isEmpty,
               let p = HeaderTable.pick(spanM: o.width, species: a.species, snowKPa: a.snowKPa, supportedM: a.supportedM, plies: tablePlies) {
                h.plies = p.plies; h.member = HeaderTable.nominal(p.depth)
                h.size = "\(p.plies)-\(h.member)"; h.fromTable = true; h.maxSpanM = p.maxSpan
            }
            return h
        }
        // Lisse d'assise et boulons d'ancrage (murs extérieurs sur la fondation) : un boulon aux 8 pi + 1 par mur
        r.sillPieces = Int(ceil(extFt / 16 - 1e-9))
        r.anchorBolts = ext.reduce(0) { $0 + Int(ceil($1.length / U.ft / 8 - 1e-9)) + 1 }
        // Une rangée d'entremises à mi-hauteur
        let allFt = lengths.reduce(0, +) / U.ft
        r.blockingPieces = a.blockingRow ? Int(ceil(allFt / 16 - 1e-9)) : 0
        // Surfaces (pi²) ; ouvertures retirées des murs extérieurs
        let extGross = extFt * hFt
        r.extNetFt2 = max(0, extGross - (ext.isEmpty ? 0 : openFt2))
        r.sheathingSheets = Int(ceil(r.extNetFt2 * 1.10 / 32 - 1e-9))
        r.insulationFt2 = r.extNetFt2
        let gypFaces = a.walls.reduce(0) { $0 + $1.length / U.ft * hFt * Double($1.type.gypsumFaces) }
        let ceilingFt2 = a.ceilingArea / U.ft2
        let gypFt2 = max(0, gypFaces - openFt2 * (ext.isEmpty ? 2 : 1)) + ceilingFt2
        r.gypsumSheets = Int(ceil(gypFt2 * 1.10 / (a.gypsum4x12 ? 48 : 32) - 1e-9))
        r.vaporRolls = r.extNetFt2 + ceilingFt2 > 0 ? Int(ceil((r.extNetFt2 + ceilingFt2) * 1.10 / 1000 - 1e-9)) : 0
        r.airRolls = extGross > 0 ? Int(ceil(extGross * 1.10 / 900 - 1e-9)) : 0

        // Bon de commande
        var L = [OrderLine]()
        L.append(OrderLine(category: "Ossature", item: a.fullLengthStuds ? "Montants \(a.lumber) × \(f.studLabel)" : "Montants \(a.lumber) \(f.studLabel)",
                           qty: f.studs, unit: "mcx",
                           note: "Mur de \(Fmt.ftIn(a.heightIn * U.inch)), entraxe \(Fmt.num(a.spacing, 1))″, marge comprise"))
        if f.cripples > 0 {
            L.append(OrderLine(category: "Ossature", item: "Montants \(a.lumber) pour montants de remplissage",
                               qty: Int(ceil(Double(f.cripples) / 3)), unit: "mcx", note: "\(f.cripples) bouts courts"))
        }
        for (ft, n) in stock.sorted(by: { $0.key > $1.key }) {
            L.append(OrderLine(category: "Ossature", item: "Lisses et sablières \(a.lumber) × \(ft) pi", qty: n,
                               unit: "mcx", note: "Mur par mur, 1 lisse + sablière double"))
        }
        if r.blockingPieces > 0 {
            L.append(OrderLine(category: "Ossature", item: "Entremises \(a.lumber) 16 pi", qty: r.blockingPieces, unit: "mcx",
                               note: "1 rangée à mi-hauteur"))
        }
        let grouped = Dictionary(grouping: r.headers.filter { !$0.member.isEmpty }) { "\($0.member) \($0.stockFt) pi" }
        for (k, hs) in grouped.sorted(by: { $0.key < $1.key }) {
            let fromTable = hs.allSatisfy(\.fromTable)
            L.append(OrderLine(category: "Linteaux", item: k, qty: hs.reduce(0) { $0 + $1.plies }, unit: "mcx",
                               note: fromTable ? "Tableau 9.23.12.3 (toit et plafond)" : "À valider (9.23.12.3)"))
        }
        let lvl = r.headers.filter { $0.size.contains("LVL") }.count
        if lvl > 0 { L.append(OrderLine(category: "Linteaux", item: "LVL ou poutre", qty: lvl, unit: "u.", note: "Portée à faire calculer")) }
        if r.sillPieces > 0 {
            L.append(OrderLine(category: "Fondation", item: "Lisse d'assise \(a.lumber) traité 16 pi", qty: r.sillPieces, unit: "mcx",
                               note: "Avec membrane d'étanchéité"))
            L.append(OrderLine(category: "Fondation", item: "Boulons d'ancrage ½″", qty: r.anchorBolts, unit: "u.",
                               note: "Aux 8 pi max, à valider (9.23.6)"))
        }
        if r.sheathingSheets > 0 {
            L.append(OrderLine(category: "Revêtements", item: "\(a.sheathing) 4×8", qty: r.sheathingSheets, unit: "feuilles", note: "Murs extérieurs, +10 %"))
        }
        if r.gypsumSheets > 0 {
            L.append(OrderLine(category: "Revêtements", item: "Gypse ½″ \(a.gypsum4x12 ? "4×12" : "4×8")", qty: r.gypsumSheets,
                               unit: "feuilles", note: ceilingFt2 > 0 ? "Murs et plafond, +10 %" : "Murs, +10 %"))
        }
        if r.insulationFt2 > 0 {
            L.append(OrderLine(category: "Isolation", item: "Isolant murs \(a.lumber == "2x6" ? "R-24 (2x6)" : "R-14 (2x4)")",
                               qty: Int(ceil(r.insulationFt2)), unit: "pi²", note: "Valeur RSI à valider (efficacité énergétique)"))
        }
        if r.vaporRolls > 0 {
            L.append(OrderLine(category: "Isolation", item: "Pare-vapeur polyéthylène 6 mil 10×100 pi", qty: r.vaporRolls, unit: "rouleaux"))
        }
        if r.airRolls > 0 {
            L.append(OrderLine(category: "Isolation", item: "Pare-air 9×100 pi", qty: r.airRolls, unit: "rouleaux"))
        }
        r.lines = L
        return r
    }
}


// MARK: - Tableau officiel : linteaux composés (toit et plafond seulement)

/// Essence de bois de construction (qualité n° 1 ou n° 2).
enum LumberSpecies: String, CaseIterable, Identifiable {
    case spf = "Épinette–pin–sapin (S-P-F)", hemFir = "Pruche–sapin (Hem-Fir)", dfl = "Douglas–mélèze (D.Fir-L)"
    var id: String { rawValue }
}

/// « Portées maximales des poutres faîtières et des linteaux composés ne supportant que les charges du toit
/// et du plafond, Qualité n° 1 ou n° 2 » — paragraphes 9.23.4.2. 4) et 9.23.12.3. 1), Code de construction du Québec.
/// Portées en mètres pour une charge de neige spécifiée de 1,0 / 1,5 / 2,0 / 2,5 / 3,0 kPa.
enum HeaderTable {
    static let snowLoads: [Double] = [1.0, 1.5, 2.0, 2.5, 3.0]
    /// (plis, hauteur en mm du 38×…, portées par charge de neige)
    typealias Row = (plies: Int, depth: Int, spans: [Double])
    static let rows: [LumberSpecies: [Row]] = [
        .dfl: [
            (3, 184, [2.65, 2.28, 2.03, 1.85, 1.71]), (4, 184, [3.06, 2.64, 2.35, 2.14, 1.97]), (5, 184, [3.43, 2.95, 2.62, 2.39, 2.21]),
            (3, 235, [3.25, 2.79, 2.49, 2.26, 2.09]), (4, 235, [3.75, 3.22, 2.87, 2.61, 2.41]), (5, 235, [4.19, 3.60, 3.21, 2.92, 2.70]),
            (3, 286, [3.77, 3.24, 2.88, 2.62, 2.43]), (4, 286, [4.35, 3.74, 3.33, 3.03, 2.80]), (5, 286, [4.86, 4.18, 3.72, 3.39, 3.13]),
        ],
        .hemFir: [
            (3, 184, [2.78, 2.39, 2.13, 1.94, 1.79]), (4, 184, [3.21, 2.76, 2.46, 2.24, 2.07]), (5, 184, [3.59, 3.09, 2.75, 2.50, 2.31]),
            (3, 235, [3.40, 2.93, 2.61, 2.37, 2.19]), (4, 235, [3.93, 3.38, 3.01, 2.74, 2.53]), (5, 235, [4.39, 3.78, 3.36, 3.06, 2.83]),
            (3, 286, [3.95, 3.40, 3.02, 2.75, 2.54]), (4, 286, [4.56, 3.92, 3.49, 3.18, 2.94]), (5, 286, [5.10, 4.38, 3.90, 3.55, 3.28]),
        ],
        .spf: [
            (3, 184, [2.88, 2.48, 2.21, 2.01, 1.86]), (4, 184, [3.30, 2.86, 2.55, 2.32, 2.14]), (5, 184, [3.55, 3.10, 2.82, 2.59, 2.40]),
            (3, 235, [3.53, 3.03, 2.70, 2.46, 2.27]), (4, 235, [4.07, 3.50, 3.12, 2.84, 2.62]), (5, 235, [4.54, 3.91, 3.49, 3.17, 2.93]),
            (3, 286, [4.09, 3.52, 3.13, 2.85, 2.63]), (4, 286, [4.72, 4.06, 3.62, 3.29, 3.04]), (5, 286, [5.28, 4.54, 4.04, 3.68, 3.40]),
        ],
    ]

    /// Note (1) : portées calculées pour une longueur supportée de 4,9 m au plus ; +5 % jusqu'à 4,3 m,
    /// +10 % jusqu'à 3,7 m, +25 % jusqu'à 2,4 m. Au-delà de 4,9 m, le tableau ne s'applique pas.
    static func supportedFactor(_ supportedM: Double) -> Double? {
        if supportedM <= 2.4 { return 1.25 }
        if supportedM <= 3.7 { return 1.10 }
        if supportedM <= 4.3 { return 1.05 }
        if supportedM <= 4.9 { return 1.0 }
        return nil
    }

    static func nominal(_ depth: Int) -> String { depth == 184 ? "2x8" : (depth == 235 ? "2x10" : "2x12") }

    struct Pick: Equatable { var plies: Int; var depth: Int; var maxSpan: Double
        var label: String { "\(plies) - 38×\(depth) (\(plies) × \(HeaderTable.nominal(depth)))" } }

    /// Plus petit linteau (le moins haut, puis le moins de plis) dont la portée permise couvre l'ouverture.
    /// Renvoie nil si la charge de neige ou la longueur supportée sort du tableau, ou si aucune ligne ne suffit.
    static func pick(spanM: Double, species: LumberSpecies, snowKPa: Double, supportedM: Double, plies: [Int] = [3, 4, 5]) -> Pick? {
        guard let col = snowLoads.firstIndex(where: { $0 >= snowKPa - 1e-9 }), let f = supportedFactor(supportedM) else { return nil }
        for r in (rows[species] ?? []).filter({ plies.contains($0.plies) })
            .sorted(by: { ($0.depth, $0.plies) < ($1.depth, $1.plies) }) {
            let maxS = r.spans[col] * f
            if maxS >= spanM - 1e-9 { return Pick(plies: r.plies, depth: r.depth, maxSpan: maxS) }
        }
        return nil
    }
}


// MARK: - Qualité de la prise de données (jauge)

struct QualityInput {
    var tracking = 0              // 0 normal, 1 limité, 2 indisponible
    var distance: Double?         // m entre la caméra et le point visé
    var jitterMM: Double = 0      // tremblement des dernières lectures
    var speed: Double = 0         // m/s de déplacement de l'iPhone
    var lux: Double?              // éclairage estimé (environ 1000 = normal)
    var confidence: Int?          // LiDAR : 0 faible, 1 moyenne, 2 élevée
    var lidar = false
    var hasTarget = true
}

struct QualityResult: Equatable {
    var score: Int               // 0 à 100
    var hint: String             // conseil le plus utile
    var sigma: Double            // précision estimée d'un point (m, 1 écart type)
    var level: String { score >= 80 ? "Optimale" : (score >= 55 ? "Acceptable" : "À améliorer") }
}

enum Quality {
    /// Précision typique d'un point : quelques mm + une part proportionnelle à la distance, plus le tremblement.
    /// Ordres de grandeur prudents, à confirmer par vos tests au ruban.
    static func sigma(distance d: Double, jitterMM: Double, lidar: Bool) -> Double {
        (lidar ? 0.004 + 0.006 * d : 0.006 + 0.012 * d) + jitterMM / 1000
    }

    static func evaluate(_ q: QualityInput) -> QualityResult {
        var score = 100.0
        var penalties: [(Double, String)] = []
        func pen(_ v: Double, _ hint: String) { if v > 0 { score -= v; penalties.append((v, hint)) } }
        if !q.hasTarget { return QualityResult(score: 0, hint: "Visez une surface (sol, mur, tas)", sigma: 0.05) }
        if q.tracking == 2 { return QualityResult(score: 0, hint: "Suivi indisponible : bougez lentement", sigma: 0.05) }
        if q.tracking == 1 { pen(45, "Suivi limité : bougez lentement, éclairez la scène") }
        let d = q.distance ?? 1
        if d > 1.5 { pen(min(50, (d - 1.5) * 22), "Approchez-vous : \(Fmt.ftIn(d))") }
        if q.jitterMM > 3 { pen(min(30, (q.jitterMM - 3) * 4), "Tenez l'iPhone immobile") }
        if q.speed > 0.35 { pen(min(25, (q.speed - 0.35) * 50), "Bougez plus lentement") }
        if let l = q.lux, l < 350 { pen(min(20, (350 - l) / 15), "Plus de lumière") }
        if let c = q.confidence { pen(c == 0 ? 25 : (c == 1 ? 8 : 0), "Le LiDAR voit mal ce point : changez d'angle") }
        if !q.lidar { pen(8, "Sans LiDAR : restez près des points") }
        let s = max(0, min(100, Int(score.rounded())))
        let hint = s >= 80 ? "Conditions optimales" : (penalties.max { $0.0 < $1.0 }?.1 ?? "")
        return QualityResult(score: s, hint: hint, sigma: sigma(distance: d, jitterMM: q.jitterMM, lidar: q.lidar))
    }

    /// Incertitude approximative d'une aire mesurée par des coins d'incertitude sigma :
    /// propagation sur la boîte englobante (σA ≈ √2·σ·√(L² + W²)).
    static func areaSigma(_ p: [SIMD2<Double>], sigma: Double) -> Double {
        guard p.count >= 3, let x0 = p.map(\.x).min(), let x1 = p.map(\.x).max(),
              let y0 = p.map(\.y).min(), let y1 = p.map(\.y).max() else { return 0 }
        return sqrt(2) * sigma * hypot(x1 - x0, y1 - y0)
    }
}
