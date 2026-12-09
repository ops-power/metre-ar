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
    static func depths(contour: [SIMD3<Float>], bottoms: [SIMD3<Float>]) -> [Double] {
        guard let r = meanHeight(contour) else { return [] }
        return bottoms.map { Double(abs(r - $0.y)) }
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
    let density: Double // t/m³, valeurs moyennes à confirmer avec le fournisseur
}

let materials: [Material] = [
    Material(id: 0, name: "Aucun", density: 0),
    Material(id: 1, name: "Béton", density: 2.4),
    Material(id: 2, name: "Gravier / pierre concassée", density: 1.6),
    Material(id: 3, name: "Sable", density: 1.6),
    Material(id: 4, name: "Terre / remblai", density: 1.5),
    Material(id: 5, name: "Terre végétale", density: 1.2),
    Material(id: 6, name: "Asphalte", density: 2.3),
    Material(id: 7, name: "Paillis", density: 0.4),
]

enum Fmt {
    static let fr = Locale(identifier: "fr_CA")

    static func num(_ x: Double, _ d: Int = 2) -> String {
        x.formatted(.number.precision(.fractionLength(0...d)).locale(fr))
    }

    static func len(_ m: Double, imperial: Bool) -> String {
        if !imperial { return m < 1 ? "\(num(m * 100, 1)) cm" : "\(num(m)) m" }
        let totalIn = m / U.inch
        if totalIn < 12 { return "\(num(totalIn, 1))″" }
        var ft = Int(totalIn / 12)
        var inch = (totalIn - Double(ft) * 12).rounded()
        if inch >= 12 { ft += 1; inch = 0 }
        return "\(ft)′ \(Int(inch))″"
    }

    static func area(_ a: Double, imperial: Bool) -> String {
        imperial ? "\(num(a / U.ft2, 1)) pi²" : "\(num(a)) m²"
    }

    static func vol(_ v: Double, imperial: Bool) -> String {
        imperial ? "\(num(v / U.ft3, 1)) pi³" : "\(num(v, 3)) m³"
    }

    static func yd3(_ v: Double) -> String { "\(num(v / U.yd3)) vg³" }
}
