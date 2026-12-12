import SwiftUI

// MARK: - Plan à l'échelle (page Lettre 8,5 × 11 po, en points PDF)

struct PlanPage: View {
    let measure: SavedMeasure
    let client: Client?
    let project: Project?

    static let size = CGSize(width: 612, height: 792)
    static let box = CGSize(width: 540, height: 500)

    private var extent: (w: Double, h: Double) {
        guard let p = measure.outline, p.count >= 2 else { return (1, 1) }
        let xs = p.map(\.x), zs = p.map(\.z)
        return (max((xs.max() ?? 0) - (xs.min() ?? 0), 0.01), max((zs.max() ?? 0) - (zs.min() ?? 0), 0.01))
    }
    /// Échelle choisie en gardant une marge de 40 points de chaque côté pour les cotes.
    private var scaleN: Int {
        PlanScale.best(width: extent.w, height: extent.h, boxW: Self.box.width - 80, boxH: Self.box.height - 80)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan à l'échelle").font(.system(size: 16, weight: .bold))
                    Text(measure.name).font(.system(size: 12, weight: .semibold))
                    Text(measure.date.formatted(date: .long, time: .shortened)).font(.system(size: 9))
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

            PlanDrawing(measure: measure, n: scaleN)
                .frame(width: Self.box.width, height: Self.box.height)
                .overlay(Rectangle().stroke(Color.black, lineWidth: 0.5))

            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Échelle 1:\(scaleN)").font(.system(size: 12, weight: .bold))
                    ScaleBar(n: scaleN, length: PlanScale.barLength(drawingWidth: extent.w))
                    Text("Imprimer à 100 % (taille réelle), papier Lettre.").font(.system(size: 7))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Aire : \(Fmt.num(measure.area)) m² (\(Fmt.num(measure.area / U.ft2, 1)) pi²)")
                    Text("Périmètre : \(Fmt.num(measure.perimeter)) m (\(Fmt.num(measure.perimeter / U.ft, 1)) pi)")
                    if measure.depth > 0 {
                        Text("\(measure.kind == "scan" ? "Hauteur moyenne" : "Profondeur moyenne") : \(Fmt.len(measure.depth, imperial: false))")
                    }
                    if let h = measure.maxHeight { Text("Hauteur maximale : \(Fmt.len(h, imperial: false))") }
                    if measure.volume > 0 {
                        Text("Volume : \(Fmt.num(measure.volume)) m³ (\(Fmt.yd3(measure.volume)))").fontWeight(.semibold)
                    }
                    if !measure.material.isEmpty {
                        Text("\(measure.material)\(measure.tonnes > 0 ? " · ≈ \(Fmt.num(measure.tonnes, 1)) t" : "")")
                    }
                }
                .font(.system(size: 9))
            }
            Spacer(minLength: 0)
            Text("Mesures prises avec Métré AR (ARKit/LiDAR). Précision de l'ordre de quelques centimètres : vérifier les cotes critiques au ruban.")
                .font(.system(size: 7)).foregroundStyle(.gray)
        }
        .padding(36)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(.black)
        .environment(\.colorScheme, .light)
    }
}

struct PlanDrawing: View {
    let measure: SavedMeasure
    let n: Int

    var body: some View {
        Canvas { ctx, size in
            guard let pts = measure.outline, pts.count >= 2 else {
                ctx.draw(Text("Pas de contour enregistré pour cette mesure.").font(.system(size: 10)),
                         at: CGPoint(x: size.width / 2, y: size.height / 2))
                return
            }
            let xs = pts.map(\.x), zs = pts.map(\.z)
            let minX = xs.min() ?? 0, maxX = xs.max() ?? 0, minZ = zs.min() ?? 0, maxZ = zs.max() ?? 0
            let ppm = PlanScale.pointsPerMeter(n)
            let ox = (size.width - (maxX - minX) * ppm) / 2 - minX * ppm
            let oz = (size.height - (maxZ - minZ) * ppm) / 2 - minZ * ppm
            func P(_ x: Double, _ z: Double) -> CGPoint { CGPoint(x: ox + x * ppm, y: oz + z * ppm) }

            // Grille
            let step = PlanScale.gridStep(n)
            var grid = Path()
            var gx = ceil(-ox / ppm / step) * step
            while P(gx, 0).x <= size.width { grid.move(to: CGPoint(x: P(gx, 0).x, y: 0)); grid.addLine(to: CGPoint(x: P(gx, 0).x, y: size.height)); gx += step }
            var gz = ceil(-oz / ppm / step) * step
            while P(0, gz).y <= size.height { grid.move(to: CGPoint(x: 0, y: P(0, gz).y)); grid.addLine(to: CGPoint(x: size.width, y: P(0, gz).y)); gz += step }
            ctx.stroke(grid, with: .color(.gray.opacity(0.25)), lineWidth: 0.4)
            ctx.draw(Text("Grille : \(Fmt.num(step)) m").font(.system(size: 7)).foregroundColor(.gray),
                     at: CGPoint(x: 6, y: 8), anchor: .leading)

            // Contour
            var poly = Path()
            poly.move(to: P(pts[0].x, pts[0].z))
            for p in pts.dropFirst() { poly.addLine(to: P(p.x, p.z)) }
            if pts.count >= 3 { poly.closeSubpath() }
            ctx.fill(poly, with: .color(Color(red: 1, green: 0.93, blue: 0.55)))
            ctx.stroke(poly, with: .color(.black), lineWidth: 1.5)

            func label(_ s: String, at p: CGPoint, bold: Bool = false, color: Color = .black) {
                let t = ctx.resolve(Text(s).font(.system(size: 8, weight: bold ? .bold : .semibold)).foregroundColor(color))
                let sz = t.measure(in: size)
                ctx.fill(Path(CGRect(x: p.x - sz.width / 2 - 2, y: p.y - sz.height / 2 - 1, width: sz.width + 4, height: sz.height + 2)),
                         with: .color(.white))
                ctx.draw(t, at: p)
            }

            // Cotes de chaque côté, décalées vers l'extérieur
            let cx = xs.reduce(0, +) / Double(xs.count), cz = zs.reduce(0, +) / Double(zs.count)
            let cnt = pts.count
            let detailed = cnt <= 16 // un cercle (48 points) n'affiche pas une cote par segment
            if !detailed {
                let dia = (maxX - minX + maxZ - minZ) / 2
                label("⌀ \(Fmt.num(dia)) m", at: CGPoint(x: P(cx, cz).x, y: P(cx, maxZ).y + 14))
            }
            for i in 0..<(cnt >= 3 ? cnt : cnt - 1) where detailed {
                let a = pts[i], b = pts[(i + 1) % cnt]
                let len = hypot(b.x - a.x, b.z - a.z)
                let mx = (a.x + b.x) / 2, mz = (a.z + b.z) / 2
                var dx = mx - cx, dz = mz - cz
                let dl = max(hypot(dx, dz), 1e-9); dx /= dl; dz /= dl
                let m = P(mx, mz)
                label("\(Fmt.num(len)) m", at: CGPoint(x: m.x + dx * 14, y: m.y + dz * 14))
            }
            // Sommets A, B, C…
            for (i, p) in pts.enumerated() where detailed {
                let q = P(p.x, p.z)
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - 2.5, y: q.y - 2.5, width: 5, height: 5)), with: .color(.black))
                var dx = p.x - cx, dz = p.z - cz
                let dl = max(hypot(dx, dz), 1e-9); dx /= dl; dz /= dl
                let letter = i < 26 ? String(UnicodeScalar(65 + i)!) : "\(i + 1)"
                ctx.draw(Text(letter).font(.system(size: 8, weight: .bold)), at: CGPoint(x: q.x + dx * 9, y: q.y + dz * 9))
            }
            // Points de profondeur
            for d in measure.depthMarks ?? [] {
                let q = P(d.x, d.z)
                ctx.fill(Path(ellipseIn: CGRect(x: q.x - 3, y: q.y - 3, width: 6, height: 6)), with: .color(.blue))
                label("p. \(Fmt.len(d.d, imperial: false))", at: CGPoint(x: q.x, y: q.y - 9), color: .blue)
            }
            // Aire au centre
            label("\(Fmt.num(measure.area)) m²", at: P(cx, cz), bold: true)
        }
    }
}

struct ScaleBar: View {
    let n: Int
    let length: Double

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
                Text("\(Fmt.num(length)) m")
            }
            .font(.system(size: 7))
            .frame(width: max(w, 40))
        }
    }
}

// MARK: - Export PDF

enum PlanPDF {
    /// Crée un PDF (une page par plan) dans le dossier temporaire et renvoie son adresse.
    @MainActor
    static func make(pages: [PlanPage], fileName: String) -> URL? {
        let safe = fileName.replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
        var box = CGRect(origin: .zero, size: PlanPage.size)
        guard !pages.isEmpty, let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        for page in pages {
            let r = ImageRenderer(content: page)
            r.proposedSize = ProposedViewSize(PlanPage.size)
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

/// Aperçu du plan à l'écran, avec partage du PDF.
struct PlanScreen: View {
    let measure: SavedMeasure
    let client: Client?
    let project: Project?
    @State private var url: URL?

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / PlanPage.size.width, 1.5)
            ScrollView([.vertical, .horizontal]) {
                PlanPage(measure: measure, client: client, project: project)
                    .scaleEffect(s, anchor: .topLeading)
                    .frame(width: PlanPage.size.width * s, height: PlanPage.size.height * s, alignment: .topLeading)
                    .shadow(radius: 3)
            }
        }
        .background(Color(.systemGray5))
        .navigationTitle(measure.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let url {
                ShareLink(item: url) { Label("Plan PDF", systemImage: "square.and.arrow.up") }
            }
        }
        .task {
            url = PlanPDF.make(pages: [PlanPage(measure: measure, client: client, project: project)],
                               fileName: "Plan-\(project?.number ?? "mesure")-\(measure.name).pdf")
        }
    }
}
