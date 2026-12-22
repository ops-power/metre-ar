import SwiftUI

// MARK: - Options et types de plans

enum PlanUnits: String, CaseIterable, Identifiable {
    case metric = "Métrique", imperial = "Impérial", both = "Les deux", mm = "mm"
    var id: String { rawValue }

    func len(_ m: Double) -> String {
        switch self {
        case .metric: return "\(Fmt.num(m)) m"
        case .imperial: return Fmt.len(m, imperial: true)
        case .both: return "\(Fmt.num(m)) m (\(Fmt.len(m, imperial: true)))"
        case .mm: return "\(Fmt.num(m * 1000, 0)) mm"
        }
    }
    var pref: UnitPref { self == .imperial ? .imperial : (self == .mm ? .mm : .metric) }
    var isImperial: Bool { self == .imperial }
    func opening(_ w: Double, _ h: Double) -> String {
        self == .both ? "\(Fmt.opening(w, h, .imperial)) (\(Fmt.opening(w, h, .metric)))" : Fmt.opening(w, h, pref)
    }
    func small(_ m: Double) -> String { self == .both ? "\(Fmt.S(m, .imperial)) (\(Fmt.S(m, .metric)))" : Fmt.S(m, pref) }

    func area(_ a: Double) -> String {
        switch self {
        case .metric: return "\(Fmt.num(a)) m²"
        case .imperial: return "\(Fmt.num(a / U.ft2, 1)) pi²"
        case .both: return "\(Fmt.num(a)) m² (\(Fmt.num(a / U.ft2, 1)) pi²)"
        case .mm: return "\(Fmt.num(a)) m²"
        }
    }
    func vol(_ v: Double) -> String {
        switch self {
        case .metric: return "\(Fmt.num(v)) m³"
        case .imperial: return Fmt.yd3(v)
        case .both: return "\(Fmt.num(v)) m³ (\(Fmt.yd3(v)))"
        case .mm: return "\(Fmt.num(v)) m³"
        }
    }
}

struct PlanOptions: Hashable {
    var units: PlanUnits = {
        switch UnitPref.current {
        case .imperial: return .imperial
        case .metric: return .metric
        case .mm: return .mm
        }
    }()
    var grid = true
}

enum PlanKind: String, CaseIterable, Identifiable {
    case cote = "Plan coté"
    case excavation = "Plan d'excavation"
    case overview = "Plan d'ensemble"
    case quantities = "Bordereau de quantités"
    case photos = "Rapport photos"
    case report = "Rapport complet"
    var id: String { rawValue }

    var perMeasure: Bool { self == .cote || self == .excavation }
    var icon: String {
        switch self {
        case .cote: return "square.dashed"
        case .excavation: return "arrow.down.to.line"
        case .overview: return "square.grid.2x2"
        case .quantities: return "tablecells"
        case .photos: return "photo.on.rectangle"
        case .report: return "doc.richtext"
        }
    }
    var detail: String {
        switch self {
        case .cote: return "Une mesure : contour à l'échelle, cotes de chaque côté et aire."
        case .excavation: return "Une mesure : contour, points de profondeur numérotés, tableau des profondeurs et volume."
        case .overview: return "Toutes les mesures du projet à la même échelle, sur une ou plusieurs pages."
        case .quantities: return "Tableau de toutes les mesures avec aires, profondeurs, volumes, commande et tonnes."
        case .photos: return "Photos du chantier par étape : avant, en cours et terminé, 6 par page avec leur date."
        case .report: return "Page de garde, plan d'ensemble, chaque plan, bordereau de quantités et photos, dans un seul PDF."
        }
    }
}

func kindLabel(_ m: SavedMeasure) -> String {
    switch m.kind {
    case "scan": return "Scan tas"
    case "hauteur": return "Hauteurs"
    case "manuel": return "Saisie"
    case "piece": return "Pièce 3D"
    default: return "Surface"
    }
}

// MARK: - Cadre commun d'une page (Lettre 8,5 × 11 po)

struct PageFrame<Content: View>: View {
    let title: String
    let subtitle: String
    let client: Client?
    let project: Project?
    let page: Int
    let pages: Int
    let content: Content

    static var size: CGSize { CGSize(width: 612, height: 792) }

    init(title: String, subtitle: String = "", client: Client?, project: Project?, page: Int, pages: Int,
         @ViewBuilder content: () -> Content) {
        self.title = title; self.subtitle = subtitle; self.client = client; self.project = project
        self.page = page; self.pages = pages; self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .bold))
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size: 11, weight: .semibold)) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    if let project {
                        Text("Projet \(project.number) – \(project.name)").font(.system(size: 10, weight: .semibold))
                        if !project.site.isEmpty { Text(project.site) }
                    }
                    if let client {
                        Text(client.name).font(.system(size: 9, weight: .semibold))
                        if !client.phone.isEmpty { Text(client.phone) }
                        if !client.email.isEmpty { Text(client.email) }
                    }
                }
                .font(.system(size: 9))
                .multilineTextAlignment(.trailing)
            }
            Rectangle().frame(height: 1)
            content
            Spacer(minLength: 0)
            HStack {
                Text("Métré AR · \(Date.now.formatted(date: .long, time: .omitted))")
                Spacer()
                Text("Page \(page) / \(pages)")
            }
            .font(.system(size: 7))
            .foregroundStyle(.gray)
        }
        .padding(36)
        .frame(width: 612, height: 792, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
    }
}

// MARK: - Plan d'une mesure (coté ou excavation)

struct MeasurePlanPage: View {
    let measure: SavedMeasure
    let client: Client?
    let project: Project?
    var options = PlanOptions()
    var excavation = false
    var page = 1
    var pages = 1

    private var box: CGSize {
        let extra = (excavation ? 1 : 0) + ((measure.openings ?? []).isEmpty ? 0 : 1)
        return CGSize(width: 540, height: extra == 0 ? 500 : (extra == 1 ? 430 : 370))
    }
    private var extent: (w: Double, h: Double) { outlineExtent(measure) }
    private var scaleN: Int {
        PlanScale.best(width: extent.w, height: extent.h, boxW: box.width - 80, boxH: box.height - 80, imperial: options.units.isImperial)
    }
    private var marks: [DepthMark] { measure.depthMarks ?? [] }

    var body: some View {
        PageFrame(title: excavation ? "Plan d'excavation" : "Plan coté", subtitle: measure.name,
                  client: client, project: project, page: page, pages: pages) {
            PlanDrawing(measure: measure, n: scaleN, options: options, showDepths: excavation)
                .frame(width: box.width, height: box.height)
                .overlay(Rectangle().stroke(Color.black, lineWidth: 0.5))

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Échelle \(PlanScale.label(scaleN, imperial: options.units.isImperial))").font(.system(size: 12, weight: .bold))
                    ScaleBar(n: scaleN, length: PlanScale.barLength(drawingWidth: extent.w, imperial: options.units.isImperial),
                             imperial: options.units.isImperial)
                    Text("Imprimer à 100 % (taille réelle), papier Lettre.").font(.system(size: 7))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Aire : \(options.units.area(measure.area))")
                    Text("Périmètre : \(options.units.len(measure.perimeter))")
                    if measure.depth > 0 {
                        Text("\(measure.kind == "scan" ? "Hauteur moyenne" : "Profondeur moyenne") : \(options.units.len(measure.depth))")
                    }
                    if let h = measure.maxHeight { Text("Hauteur maximale : \(options.units.len(h))") }
                    if measure.volume > 0 { Text("Volume : \(options.units.vol(measure.volume))").fontWeight(.semibold) }
                    if !measure.material.isEmpty {
                        Text("\(measure.material)\(measure.tonnes > 0 ? " · ≈ \(Fmt.num(measure.tonnes, 1)) t" : "")")
                    }
                }
                .font(.system(size: 9))
            }

            if let ops = measure.openings, !ops.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Portes, fenêtres et ouvertures\(measure.wallHeight.map { " · murs de \(options.units.len($0))" } ?? "")")
                        .font(.system(size: 10, weight: .bold))
                    let lines = ops.enumerated().map { i, o -> String in
                        let n = ops[..<i].filter { $0.type == o.type }.count + 1
                        return "\(o.prefix)\(n) \(o.label) : \(options.units.opening(o.width, o.height))" + (o.sill > 0.05 ? ", allège \(options.units.small(o.sill))" : "")
                    }
                    ForEach(0..<Int(ceil(Double(lines.count) / 2)), id: \.self) { r in
                        HStack(spacing: 12) {
                            ForEach(r * 2..<min(lines.count, r * 2 + 2), id: \.self) { Text(lines[$0]).frame(width: 260, alignment: .leading) }
                        }
                    }
                    .font(.system(size: 8))
                    Text("Murs nets (sans ouvertures) : \(options.units.area(measure.netWallArea))").font(.system(size: 8, weight: .semibold))
                }
            }
            if excavation {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Points de profondeur").font(.system(size: 10, weight: .bold))
                    if marks.isEmpty {
                        Text("Aucun point de profondeur enregistré pour cette mesure.").font(.system(size: 8))
                    } else {
                        let cols = 4
                        ForEach(0..<Int(ceil(Double(marks.count) / Double(cols))), id: \.self) { r in
                            HStack(spacing: 12) {
                                ForEach(r * cols..<min(marks.count, (r + 1) * cols), id: \.self) { i in
                                    Text("P\(i + 1) : \(options.units.small(marks[i].d))").frame(width: 120, alignment: .leading)
                                }
                            }
                        }
                        .font(.system(size: 8))
                        Text("Moyenne : \(options.units.len(marks.map(\.d).reduce(0, +) / Double(marks.count)))  ·  Maximum : \(options.units.len(marks.map(\.d).max() ?? 0))")
                            .font(.system(size: 8, weight: .semibold))
                    }
                }
            }
            Text("Mesures prises avec Métré AR (ARKit/LiDAR)."
                 + (measure.quality.map { " Indice de confiance : \($0) %." } ?? "")
                 + (measure.sigma.map { " Précision estimée : ± \(Fmt.S($0, options.units.pref)) par point." } ?? " Précision de l'ordre de ½ à 1 po.")
                 + " Vérifier les cotes critiques au ruban.")
                .font(.system(size: 7)).foregroundStyle(.gray)
        }
    }
}

/// Contour et points de profondeur tournés pour que les murs principaux soient droits sur la page.
func orientedGeometry(_ m: SavedMeasure) -> (pts: [PlanPoint], marks: [DepthMark], openings: [Opening], walls: [WallSeg]) {
    let marks = m.depthMarks ?? [], ops = m.openings ?? [], ws = m.walls ?? []
    guard let o = m.outline, o.count >= 2, !m.isCircle else { return (m.outline ?? [], marks, ops, ws) }
    let a = -Geo2.dominantAngle(o.map { SIMD2($0.x, $0.z) })
    guard abs(a) > 0.002 else { return (o, marks, ops, ws) }
    func r(_ x: Double, _ z: Double) -> SIMD2<Double> { Geo2.rotate([SIMD2(x, z)], by: a)[0] }
    return (o.map { let q = r($0.x, $0.z); return PlanPoint(x: q.x, z: q.y) },
            marks.map { let q = r($0.x, $0.z); return DepthMark(x: q.x, z: q.y, d: $0.d) },
            ops.map { var n = $0; let q = r($0.x, $0.z); n.x = q.x; n.z = q.y; n.angle = $0.angle + a; return n },
            ws.map { w in
                let p1 = r(w.x1, w.z1), p2 = r(w.x2, w.z2)
                return WallSeg(x1: p1.x, z1: p1.y, x2: p2.x, z2: p2.y, height: w.height)
            })
}

func outlineExtent(_ m: SavedMeasure) -> (w: Double, h: Double) {
    let p = orientedGeometry(m).pts
    guard p.count >= 2 else { return (1, 1) }
    let xs = p.map(\.x), zs = p.map(\.z)
    return (max((xs.max() ?? 0) - (xs.min() ?? 0), 0.01), max((zs.max() ?? 0) - (zs.min() ?? 0), 0.01))
}

// MARK: - Dessin à l'échelle

struct PlanDrawing: View {
    let measure: SavedMeasure
    let n: Int
    var options = PlanOptions()
    var showDepths = false
    var compact = false

    var body: some View {
        Canvas { ctx, size in
            let geo = orientedGeometry(measure)
            let pts = geo.pts
            guard pts.count >= 2 else {
                ctx.draw(Text("Pas de contour pour cette mesure.").font(.system(size: compact ? 7 : 10)),
                         at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }
            let fs: CGFloat = compact ? 6 : 8
            let xs = pts.map(\.x), zs = pts.map(\.z)
            let minX = xs.min() ?? 0, maxX = xs.max() ?? 0, minZ = zs.min() ?? 0, maxZ = zs.max() ?? 0
            let ppm = PlanScale.pointsPerMeter(n)
            let ox = (size.width - (maxX - minX) * ppm) / 2 - minX * ppm
            let oz = (size.height - (maxZ - minZ) * ppm) / 2 - minZ * ppm
            func P(_ x: Double, _ z: Double) -> CGPoint { CGPoint(x: ox + x * ppm, y: oz + z * ppm) }

            if options.grid {
                let step = PlanScale.gridStep(n, imperial: options.units.isImperial)
                var grid = Path()
                var gx = ceil(-ox / ppm / step) * step
                while P(gx, 0).x <= size.width { grid.move(to: CGPoint(x: P(gx, 0).x, y: 0)); grid.addLine(to: CGPoint(x: P(gx, 0).x, y: size.height)); gx += step }
                var gz = ceil(-oz / ppm / step) * step
                while P(0, gz).y <= size.height { grid.move(to: CGPoint(x: 0, y: P(0, gz).y)); grid.addLine(to: CGPoint(x: size.width, y: P(0, gz).y)); gz += step }
                ctx.stroke(grid, with: .color(.gray.opacity(0.25)), lineWidth: 0.4)
                if !compact {
                    ctx.draw(Text("Grille : \(options.units.isImperial ? Fmt.ftIn(step) : "\(Fmt.num(step)) m")")
                                .font(.system(size: 7)).foregroundColor(.gray),
                             at: CGPoint(x: 6, y: 8), anchor: .leading)
                }
            }

            var poly = Path()
            poly.move(to: P(pts[0].x, pts[0].z))
            for p in pts.dropFirst() { poly.addLine(to: P(p.x, p.z)) }
            if pts.count >= 3 { poly.closeSubpath() }
            ctx.fill(poly, with: .color(Color(red: 1, green: 0.93, blue: 0.55)))
            ctx.stroke(poly, with: .color(.black), lineWidth: compact ? 1 : 1.5)
            // Murs réels du scan (cloisons intérieures comprises), en trait épais
            for w in geo.walls {
                var wp = Path()
                wp.move(to: P(w.x1, w.z1)); wp.addLine(to: P(w.x2, w.z2))
                ctx.stroke(wp, with: .color(Color(white: 0.25)), lineWidth: compact ? 2 : 3.5)
            }

            func label(_ s: String, at p: CGPoint, bold: Bool = false, color: Color = .black) {
                let t = ctx.resolve(Text(s).font(.system(size: fs, weight: bold ? .bold : .semibold)).foregroundColor(color))
                let sz = t.measure(in: size)
                ctx.fill(Path(CGRect(x: p.x - sz.width / 2 - 2, y: p.y - sz.height / 2 - 1, width: sz.width + 4, height: sz.height + 2)),
                         with: .color(.white))
                ctx.draw(t, at: p)
            }

            let cx = xs.reduce(0, +) / Double(xs.count), cz = zs.reduce(0, +) / Double(zs.count)
            let cnt = pts.count
            let detailed = !measure.isCircle // un cercle n'affiche pas une cote par segment
            if !detailed {
                label("⌀ \(options.units.len((maxX - minX + maxZ - minZ) / 2))", at: CGPoint(x: P(cx, cz).x, y: P(cx, maxZ).y + 12))
            }
            for i in 0..<(cnt >= 3 ? cnt : cnt - 1) where detailed {
                let a = pts[i], b = pts[(i + 1) % cnt]
                let mx = (a.x + b.x) / 2, mz = (a.z + b.z) / 2
                var dx = mx - cx, dz = mz - cz
                let dl = max(hypot(dx, dz), 1e-9); dx /= dl; dz /= dl
                let m = P(mx, mz)
                label(options.units.len(hypot(b.x - a.x, b.z - a.z)), at: CGPoint(x: m.x + dx * (compact ? 9 : 14), y: m.y + dz * (compact ? 9 : 14)))
            }
            if !compact {
                for (i, p) in pts.enumerated() where detailed {
                    let q = P(p.x, p.z)
                    ctx.fill(Path(ellipseIn: CGRect(x: q.x - 2.5, y: q.y - 2.5, width: 5, height: 5)), with: .color(.black))
                    var dx = p.x - cx, dz = p.z - cz
                    let dl = max(hypot(dx, dz), 1e-9); dx /= dl; dz /= dl
                    let letter = i < 26 ? String(UnicodeScalar(65 + i)!) : "\(i + 1)"
                    ctx.draw(Text(letter).font(.system(size: 8, weight: .bold)), at: CGPoint(x: q.x + dx * 9, y: q.y + dz * 9))
                }
            }
            // Portes (brun), fenêtres (bleu double trait), ouvertures (orange pointillé)
            var opCount = [String: Int]()
            for o in geo.openings {
                opCount[o.type, default: 0] += 1
                let c = P(o.x, o.z)
                let dx = cos(o.angle), dz = sin(o.angle)
                let half = o.width / 2 * ppm
                let p1 = CGPoint(x: c.x - dx * half, y: c.y - dz * half), p2 = CGPoint(x: c.x + dx * half, y: c.y + dz * half)
                var gap = Path(); gap.move(to: p1); gap.addLine(to: p2)
                ctx.stroke(gap, with: .color(.white), lineWidth: compact ? 3 : 5)
                switch o.type {
                case "porte":
                    ctx.stroke(gap, with: .color(Color(red: 0.55, green: 0.34, blue: 0.18)), lineWidth: compact ? 1.2 : 2)
                    var arc = Path()
                    arc.addArc(center: p1, radius: o.width * ppm, startAngle: .radians(atan2(dz, dx)),
                               endAngle: .radians(atan2(dz, dx) - .pi / 2), clockwise: true)
                    ctx.stroke(arc, with: .color(Color(red: 0.55, green: 0.34, blue: 0.18).opacity(0.6)), lineWidth: 0.6)
                case "fenetre":
                    for off in [-1.5, 1.5] {
                        var l = Path()
                        l.move(to: CGPoint(x: p1.x - dz * off, y: p1.y + dx * off)); l.addLine(to: CGPoint(x: p2.x - dz * off, y: p2.y + dx * off))
                        ctx.stroke(l, with: .color(.blue), lineWidth: 0.8)
                    }
                default:
                    ctx.stroke(gap, with: .color(.orange), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2]))
                }
                if !compact {
                    var ox = c.x - P(cx, cz).x, oz = c.y - P(cx, cz).y
                    let ol = max(hypot(ox, oz), 1e-9); ox /= ol; oz /= ol
                    label("\(o.prefix)\(opCount[o.type]!) \(options.units.opening(o.width, o.height))",
                          at: CGPoint(x: c.x - ox * 14, y: c.y - oz * 14),
                          color: o.type == "fenetre" ? .blue : (o.type == "porte" ? Color(red: 0.45, green: 0.25, blue: 0.1) : .orange))
                }
            }
            if showDepths {
                for (i, d) in geo.marks.enumerated() {
                    let q = P(d.x, d.z)
                    ctx.fill(Path(ellipseIn: CGRect(x: q.x - 3, y: q.y - 3, width: 6, height: 6)), with: .color(.blue))
                    label("P\(i + 1) \(options.units.small(d.d))", at: CGPoint(x: q.x, y: q.y - 9), color: .blue)
                }
            }
            label(options.units.area(measure.area), at: P(cx, cz), bold: true)
        }
    }
}

struct ScaleBar: View {
    let n: Int
    let length: Double
    var imperial = false

    var body: some View {
        let w = length * PlanScale.pointsPerMeter(n)
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { i in
                    Rectangle().fill(i % 2 == 0 ? Color.black : Color.white).frame(width: w / 4, height: 5)
                }
            }
            .overlay(Rectangle().stroke(Color.black, lineWidth: 0.5))
            HStack {
                Text("0")
                Spacer(minLength: 2)
                Text(imperial ? "\(Fmt.num(length / U.ft, 0)) pi" : "\(Fmt.num(length)) m")
            }
            .font(.system(size: 7))
            .frame(width: max(w, 40))
        }
    }
}

// MARK: - Plan d'ensemble

struct OverviewPage: View {
    let client: Client?
    let project: Project
    let measures: [SavedMeasure]
    let first: Int
    let n: Int
    let barLength: Double
    let options: PlanOptions
    let page: Int
    let pages: Int

    static func layout(_ count: Int) -> (cols: Int, rows: Int) {
        let cols = count <= 1 ? 1 : (count <= 4 ? 2 : 3)
        return (cols, Int(ceil(Double(count) / Double(cols))))
    }
    static func cell(_ count: Int) -> CGSize {
        let l = layout(count)
        return CGSize(width: (540 - CGFloat(l.cols - 1) * 8) / CGFloat(l.cols),
                      height: (590 - CGFloat(l.rows - 1) * 8) / CGFloat(l.rows))
    }

    var body: some View {
        let l = Self.layout(measures.count)
        let c = Self.cell(measures.count)
        PageFrame(title: "Plan d'ensemble", subtitle: "\(measures.count) mesure\(measures.count > 1 ? "s" : "") à la même échelle",
                  client: client, project: project, page: page, pages: pages) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<l.rows, id: \.self) { r in
                    HStack(spacing: 8) {
                        ForEach(r * l.cols..<min(measures.count, (r + 1) * l.cols), id: \.self) { i in
                            let m = measures[i]
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(first + i). \(m.name)").font(.system(size: 8, weight: .bold)).lineLimit(1)
                                PlanDrawing(measure: m, n: n, options: options, compact: true)
                                    .frame(width: c.width, height: c.height - 26)
                                    .overlay(Rectangle().stroke(Color.black, lineWidth: 0.5))
                                Text([options.units.area(m.area), m.volume > 0 ? options.units.vol(m.volume) : nil]
                                        .compactMap { $0 }.joined(separator: " · "))
                                    .font(.system(size: 7))
                            }
                            .frame(width: c.width, height: c.height, alignment: .topLeading)
                        }
                    }
                }
            }
            HStack(alignment: .bottom, spacing: 16) {
                Text("Échelle commune \(PlanScale.label(n, imperial: options.units.isImperial))").font(.system(size: 12, weight: .bold))
                ScaleBar(n: n, length: barLength, imperial: options.units.isImperial)
                Spacer()
                Text("Chaque mesure est dessinée séparément : leur position relative sur le terrain n'est pas représentée.")
                    .font(.system(size: 7)).multilineTextAlignment(.trailing).frame(width: 220, alignment: .trailing)
            }
        }
    }
}

// MARK: - Bordereau de quantités

struct QuantitiesPage: View {
    let client: Client?
    let project: Project
    let rows: [SavedMeasure]
    let first: Int
    let showTotals: Bool
    let options: PlanOptions
    let page: Int
    let pages: Int

    private let widths: [CGFloat] = [22, 116, 52, 72, 70, 70, 62, 44]

    var body: some View {
        PageFrame(title: "Bordereau de quantités", subtitle: "\(project.measures.count) mesure\(project.measures.count > 1 ? "s" : "")",
                  client: client, project: project, page: page, pages: pages) {
            VStack(alignment: .leading, spacing: 0) {
                line(["#", "Mesure", "Type", "Aire", "Prof. / haut.", "Volume", "Commande", "Tonnes"], bold: true)
                Rectangle().frame(height: 0.8)
                ForEach(Array(rows.enumerated()), id: \.offset) { i, m in
                    line(["\(first + i)", m.name, kindLabel(m),
                          m.area > 0 ? options.units.area(m.area) : "–",
                          m.depth > 0 ? options.units.small(m.depth) : "–",
                          m.volume > 0 ? options.units.vol(m.volume) : "–",
                          m.order > 0 && m.order != m.volume ? options.units.vol(m.order) : (m.volume > 0 ? "=" : "–"),
                          m.tonnes > 0 ? Fmt.num(m.tonnes, 1) : "–"])
                        .background(i % 2 == 1 ? Color.gray.opacity(0.08) : Color.clear)
                    if !m.material.isEmpty {
                        Text(m.material).font(.system(size: 6.5)).foregroundStyle(.gray).padding(.leading, widths[0] + 4)
                    }
                }
                if showTotals {
                    Rectangle().frame(height: 0.8).padding(.top, 2)
                    line(["", "TOTAL", "",
                          options.units.area(project.totalArea), "",
                          options.units.vol(project.totalVolume),
                          options.units.vol(project.totalOrder),
                          project.totalTonnes > 0 ? Fmt.num(project.totalTonnes, 1) : "–"], bold: true)
                    Text("« = » : commande égale au volume mesuré (aucun foisonnement). Masses volumiques approximatives, à confirmer avec le fournisseur.")
                        .font(.system(size: 7)).foregroundStyle(.gray).padding(.top, 6)
                }
            }
        }
    }

    private func line(_ cells: [String], bold: Bool = false) -> some View {
        HStack(spacing: 0) {
            ForEach(cells.indices, id: \.self) { i in
                Text(cells[i])
                    .font(.system(size: 8, weight: bold ? .bold : .regular))
                    .lineLimit(2)
                    .frame(width: widths[i], alignment: i >= 3 ? .trailing : .leading)
                    .padding(.horizontal, 2)
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Photos du chantier

struct PhotosPage: View {
    let client: Client?
    let project: Project
    let stage: PhotoStage
    let items: [ProjectPhoto]
    let load: (ProjectPhoto) -> UIImage?   // chargée seulement quand la page est dessinée
    let page: Int
    let pages: Int

    var body: some View {
        PageFrame(title: "Photos du chantier", subtitle: stage.rawValue, client: client, project: project, page: page, pages: pages) {
            VStack(spacing: 10) {
                ForEach(0..<3, id: \.self) { r in
                    HStack(spacing: 10) {
                        ForEach(0..<2, id: \.self) { c in
                            let i = r * 2 + c
                            if i < items.count {
                                VStack(alignment: .leading, spacing: 3) {
                                    Group {
                                        if let img = load(items[i]) {
                                            Image(uiImage: img).resizable().scaledToFill()
                                        } else {
                                            Color.gray.opacity(0.15)
                                        }
                                    }
                                    .frame(width: 265, height: 190)
                                    .clipped()
                                    .overlay(Rectangle().stroke(Color.black.opacity(0.3), lineWidth: 0.5))
                                    Text(items[i].date.formatted(date: .long, time: .shortened)).font(.system(size: 8))
                                }
                            } else {
                                Color.clear.frame(width: 265, height: 200)
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Page de garde du rapport

struct CoverPage: View {
    let client: Client
    let project: Project
    let options: PlanOptions
    let contents: [String]
    let page: Int
    let pages: Int

    var body: some View {
        PageFrame(title: "Rapport de métré", subtitle: "Projet \(project.number) – \(project.name)",
                  client: nil, project: nil, page: page, pages: pages) {
            VStack(alignment: .leading, spacing: 18) {
                block("Client", [client.name, client.address, client.phone, client.email])
                block("Chantier", [project.site.isEmpty ? client.address : project.site,
                                   "Projet créé le \(project.created.formatted(date: .long, time: .omitted))",
                                   project.completedAt.map { "Terminé le \($0.formatted(date: .long, time: .omitted))" } ?? "En cours"])
                block("Résumé", [
                    "\(project.measures.count) mesure\(project.measures.count > 1 ? "s" : "")",
                    "Aire totale : \(options.units.area(project.totalArea))",
                    "Volume total : \(options.units.vol(project.totalVolume))",
                    project.totalOrder != project.totalVolume ? "À commander : \(options.units.vol(project.totalOrder))" : "",
                    project.totalTonnes > 0 ? "Poids approximatif : \(Fmt.num(project.totalTonnes, 1)) t" : "",
                ])
                block("Contenu", contents)
                if !client.notes.isEmpty { block("Notes", [client.notes]) }
            }
            .padding(.top, 20)
        }
    }

    private func block(_ title: String, _ lines: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 12, weight: .bold))
            ForEach(lines.filter { !$0.isEmpty }, id: \.self) { Text($0).font(.system(size: 10)) }
        }
    }
}

// MARK: - Construction des documents

@MainActor
enum PlanDocs {
    static func drawable(_ p: Project) -> [SavedMeasure] { p.measures.filter { ($0.outline?.count ?? 0) >= 2 } }

    static func pages(kind: PlanKind, client: Client, project: Project, measureID: UUID?, options: PlanOptions,
                      photo: @escaping (ProjectPhoto) -> UIImage? = { _ in nil }) -> [AnyView] {
        var makers: [(Int, Int) -> AnyView] = []
        let draw = drawable(project)

        func measurePage(_ m: SavedMeasure, excavation: Bool) {
            makers.append { p, t in
                AnyView(MeasurePlanPage(measure: m, client: client, project: project, options: options,
                                        excavation: excavation, page: p, pages: t))
            }
        }
        func overview() {
            guard !draw.isEmpty else { return }
            let per = 9
            let cell = OverviewPage.cell(min(per, draw.count))
            let maxW = draw.map { outlineExtent($0).w }.max() ?? 1
            let maxH = draw.map { outlineExtent($0).h }.max() ?? 1
            let imp = options.units.isImperial
            let n = PlanScale.best(width: maxW, height: maxH, boxW: cell.width - 30, boxH: cell.height - 56, imperial: imp)
            let bar = PlanScale.barLength(drawingWidth: maxW, imperial: imp)
            for start in stride(from: 0, to: draw.count, by: per) {
                let chunk = Array(draw[start..<min(draw.count, start + per)])
                makers.append { p, t in
                    AnyView(OverviewPage(client: client, project: project, measures: chunk, first: start + 1, n: n, barLength: bar,
                                         options: options, page: p, pages: t))
                }
            }
        }
        func quantities() {
            let per = 24
            let all = project.measures
            if all.isEmpty { return }
            for start in stride(from: 0, to: all.count, by: per) {
                let chunk = Array(all[start..<min(all.count, start + per)])
                let last = start + per >= all.count
                makers.append { p, t in
                    AnyView(QuantitiesPage(client: client, project: project, rows: chunk, first: start + 1,
                                           showTotals: last, options: options, page: p, pages: t))
                }
            }
        }

        func photoPages() {
            for stage in PhotoStage.allCases {
                let list = project.photos(stage)
                for start in stride(from: 0, to: list.count, by: 6) {
                    let chunk = Array(list[start..<min(list.count, start + 6)])
                    makers.append { p, t in
                        AnyView(PhotosPage(client: client, project: project, stage: stage, items: chunk, load: photo, page: p, pages: t))
                    }
                }
            }
        }

        switch kind {
        case .photos:
            photoPages()
        case .cote:
            draw.filter { $0.id == measureID }.forEach { measurePage($0, excavation: false) }
        case .excavation:
            draw.filter { $0.id == measureID }.forEach { measurePage($0, excavation: true) }
        case .overview:
            overview()
        case .quantities:
            quantities()
        case .report:
            var contents = [String]()
            if !draw.isEmpty { contents.append("Plan d'ensemble") }
            contents += draw.map { "\(($0.depthMarks ?? []).isEmpty ? "Plan coté" : "Plan d'excavation") : \($0.name)" }
            if !project.measures.isEmpty { contents.append("Bordereau de quantités") }
            if !(project.photos ?? []).isEmpty { contents.append("Photos du chantier (\((project.photos ?? []).count))") }
            makers.append { p, t in
                AnyView(CoverPage(client: client, project: project, options: options, contents: contents, page: p, pages: t))
            }
            overview()
            draw.forEach { measurePage($0, excavation: !($0.depthMarks ?? []).isEmpty) }
            quantities()
            photoPages()
        }
        let total = makers.count
        return makers.enumerated().map { $0.element($0.offset + 1, total) }
    }
}

// MARK: - Export PDF

enum PlanPDF {
    /// Crée un PDF (une page par vue) dans le dossier temporaire et renvoie son adresse.
    @MainActor
    static func make(pages: [AnyView], fileName: String) -> URL? {
        let safe = fileName.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard !pages.isEmpty, let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        for page in pages {
            let r = ImageRenderer(content: page)
            r.proposedSize = ProposedViewSize(width: 612, height: 792)
            r.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return url
    }
}

// MARK: - Aperçu d'une mesure (depuis la liste d'un projet)

struct PlanScreen: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let measureID: UUID
    @State private var url: URL?
    @State private var confirmSquare = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let r = store.project(projectID), let m = r.project.measures.first(where: { $0.id == measureID }) {
            let page = AnyView(MeasurePlanPage(measure: m, client: r.client, project: r.project,
                                               excavation: !(m.depthMarks ?? []).isEmpty && m.kind != "hauteur"))
            Group {
                if let url {
                    PDFKitView(url: url, version: "\(m.area)-\(m.openings?.count ?? 0)-\(m.wallHeight ?? 0)-\(m.outline?.count ?? 0)")
                        .overlay(alignment: .bottom) {
                            Text("Pincez pour zoomer · touchez deux fois pour agrandir")
                                .font(.caption2).padding(6).background(.ultraThinMaterial, in: Capsule()).padding(10)
                        }
                } else {
                    ProgressView("Préparation du plan…").frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(Color(.systemGray5))
            .navigationTitle(m.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if m.canShow3D {
                        NavigationLink { Room3DView(store: store, projectID: projectID, measureID: measureID) } label: {
                            Label("3D", systemImage: "cube")
                        }
                    }
                    if (m.outline?.count ?? 0) >= 2 && !m.isCircle && m.kind != "scan" && m.kind != "hauteur" {
                        NavigationLink { FramingView(measure: m, client: r.client, project: r.project) } label: { Label("Bois", systemImage: "hammer") }
                    }
                    if m.canSquare {
                        Button { confirmSquare = true } label: { Label("Équerrer", systemImage: "square.on.square.dashed") }
                    }
                    if let url { ShareLink(item: url) { Label("Plan PDF", systemImage: "square.and.arrow.up") } }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                }
            }
            .confirmationDialog("Supprimer « \(m.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer la mesure", role: .destructive) {
                    if let i = r.project.measures.firstIndex(where: { $0.id == m.id }) {
                        dismiss()
                        store.deleteMeasures(projectID: projectID, at: IndexSet(integer: i))
                    }
                }
            } message: { Text("La mesure, son plan et sa vue 3D seront supprimés.") }
            .task(id: "\(m.area)-\(m.openings?.count ?? 0)-\(m.wallHeight ?? 0)") {
                url = PlanPDF.make(pages: [page], fileName: "Plan-\(r.project.number)-\(m.name).pdf")
            }
            .confirmationDialog("Équerrer ce contour ?", isPresented: $confirmSquare, titleVisibility: .visible) {
                let sq = m.squared()
                Button(sq.fixed == 0 ? "Nettoyer et orienter" : "Équerrer \(sq.fixed) coin\(sq.fixed > 1 ? "s" : "")") {
                    store.update(measure: sq.measure, in: projectID)
                }
                Button("Annuler", role: .cancel) {}
            } message: {
                let sq = m.squared()
                Text("Les côtés à moins de 8° de l'équerre sont redressés à 90° ; les côtés en biais sont conservés. Aire : \(Fmt.A(m.area)) → \(Fmt.A(sq.measure.area)).")
            }
        } else {
            Text("Mesure supprimée.").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Espace « Plans » d'un client

struct PlansView: View {
    @ObservedObject var store: ClientStore
    let clientID: UUID
    @State private var projectID: UUID?
    @State private var kind: PlanKind = .report
    @State private var measureID: UUID?
    @State private var options = PlanOptions()
    @State private var url: URL?
    let lockProject: Bool

    init(store: ClientStore, clientID: UUID, projectID: UUID?, lockProject: Bool = false) {
        _store = ObservedObject(wrappedValue: store)
        self.clientID = clientID
        _projectID = State(initialValue: projectID)
        self.lockProject = lockProject
    }

    private struct Key: Hashable {
        let project: UUID?, kind: PlanKind, measure: UUID?, options: PlanOptions, count: Int, photos: Int
    }

    var body: some View {
        if let client = store.client(clientID) {
            let project = client.projects.first { $0.id == projectID } ?? client.projects.first
            let draw = project.map(PlanDocs.drawable) ?? []
            let pages = project.map {
                PlanDocs.pages(kind: kind, client: client, project: $0, measureID: measureID, options: options) { ph in
                    UIImage(contentsOfFile: store.photoURL(ph).path)?.preparingThumbnail(of: CGSize(width: 1000, height: 1000))
                }
            } ?? []
            KeyboardForm {
                if client.projects.isEmpty {
                    Text("Ce client n'a pas encore de projet. Créez un projet et ajoutez des mesures.").foregroundStyle(.secondary)
                } else {
                    if !lockProject {
                        Section("Projet") {
                            Picker("Projet", selection: $projectID) {
                                ForEach(client.projects) { Text("\($0.number) · \($0.name)").tag(Optional($0.id)) }
                            }
                        }
                    }
                    if let project { ImportedPlansSection(store: store, projectID: project.id) }
                    Section {
                        Picker("Type de plan", selection: $kind) {
                            ForEach(PlanKind.allCases) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } header: { Text("Créer un plan à partir des mesures") } footer: { Text(kind.detail) }

                    if kind.perMeasure {
                        Section("Mesure") {
                            if draw.isEmpty {
                                Text("Aucune mesure avec contour dans ce projet.").foregroundStyle(.secondary)
                            } else {
                                Picker("Mesure", selection: $measureID) {
                                    ForEach(draw) { Text($0.name).tag(Optional($0.id)) }
                                }
                            }
                        }
                    }
                    Section("Options") {
                        Picker("Unités", selection: $options.units) {
                            ForEach(PlanUnits.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        Toggle("Grille", isOn: $options.grid)
                    }
                    Section {
                        if pages.isEmpty {
                            Text("Rien à afficher pour ce choix : ajoutez des mesures au projet.").foregroundStyle(.secondary)
                        } else {
                            if let url {
                                ShareLink(item: url) {
                                    Label("Exporter le PDF (\(pages.count) page\(pages.count > 1 ? "s" : ""))", systemImage: "square.and.arrow.up")
                                        .font(.headline)
                                }
                            } else {
                                ProgressView("Préparation du PDF…")
                            }
                            ScrollView(.horizontal) {
                                HStack(spacing: 12) {
                                    ForEach(Array(pages.prefix(4).enumerated()), id: \.offset) { _, pg in
                                        pg.scaleEffect(0.42, anchor: .topLeading)
                                            .frame(width: 612 * 0.42, height: 792 * 0.42, alignment: .topLeading)
                                            .shadow(radius: 2)
                                    }
                                }
                                .padding(.vertical, 6)
                            }
                            if pages.count > 4 {
                                Text("+ \(pages.count - 4) autres pages dans le PDF").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } header: { Text("Aperçu et PDF") } footer: {
                        Text("Pour garder l'échelle sur papier : imprimer à 100 % (taille réelle), papier Lettre.")
                    }
                }
            }
            .navigationTitle("Plans")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if let url { ShareLink(item: url) { Label("PDF", systemImage: "square.and.arrow.up") } }
            }
            .onAppear {
                if projectID == nil { projectID = client.projects.first?.id }
                if measureID == nil { measureID = draw.first?.id }
            }
            .onChange(of: projectID) { measureID = (store.client(clientID)?.projects.first { $0.id == projectID }).map(PlanDocs.drawable)?.first?.id }
            .task(id: Key(project: project?.id, kind: kind, measure: measureID, options: options, count: project?.measures.count ?? 0, photos: project?.photos?.count ?? 0)) {
                url = nil
                guard let project, !pages.isEmpty else { return }
                url = PlanPDF.make(pages: pages, fileName: "\(kind.rawValue)-\(project.number).pdf")
            }
        } else {
            Text("Client supprimé.").foregroundStyle(.secondary)
        }
    }
}
