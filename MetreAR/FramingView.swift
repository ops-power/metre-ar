import SwiftUI

/// Mur à inclure dans le calcul d'ossature.
struct WallItem: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var length: Double      // m
    var include = true
    var type: WallType = .exterior
}

/// Lecture d'une longueur tapée en pieds : « 32 », « 32,5 », « 32'6 » ou « 32' 6 1/2 ».
func parseFeet(_ s: String) -> Double? {
    let t = s.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "\"", with: "")
        .replacingOccurrences(of: "″", with: "").replacingOccurrences(of: "′", with: "'").trimmingCharacters(in: .whitespaces)
    if t.isEmpty { return nil }
    let parts = t.split(separator: "'", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    guard let ft = Double(parts[0].isEmpty ? "0" : parts[0]) else { return nil }
    var inches = 0.0
    if parts.count > 1, !parts[1].isEmpty {
        for piece in parts[1].split(separator: " ") {
            if piece.contains("/") {
                let f = piece.split(separator: "/")
                if f.count == 2, let a = Double(f[0]), let b = Double(f[1]), b != 0 { inches += a / b }
            } else if let v = Double(piece) { inches += v }
        }
    }
    let total = ft * U.ft + inches * U.inch
    return total > 0 ? total : nil
}

/// Longueur tapée selon l'unité → mètres. Impérial : pouces, ou pieds-pouces avec ′ (ex. 6'8).
func parseLen(_ s: String, _ u: UnitPref) -> Double? {
    let t = s.trimmingCharacters(in: .whitespaces)
    if u == .imperial {
        if t.contains("'") || t.contains("′") { return parseFeet(t) }
        var inches = 0.0
        for piece in t.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "\"", with: "").split(separator: " ") {
            if piece.contains("/") {
                let f = piece.split(separator: "/")
                if f.count == 2, let a = Double(f[0]), let b = Double(f[1]), b != 0 { inches += a / b }
            } else if let v = Double(piece) { inches += v } else { return nil }
        }
        return t.isEmpty ? nil : inches * U.inch
    }
    guard let v = Double(t.replacingOccurrences(of: ",", with: ".")) else { return nil }
    return u == .mm ? v / 1000 : v
}

/// Ossature et matériaux : montants, lisses, linteaux, ancrages, revêtements, isolation, bon de commande.
struct FramingView: View {
    let title: String
    let closed: Bool                      // contour fermé : un coin à chaque mur
    let openings: [Opening]
    let floorArea: Double                 // m², pour le gypse du plafond
    let client: Client?
    let project: Project?
    @State private var walls: [WallItem]
    @State private var heightIn: Double
    @AppStorage("entraxe") private var spacing: Double = 16
    @AppStorage("bois") private var lumber = "2x4"
    @AppStorage("marge") private var wasteRaw = WasteRule.perTenFeet.rawValue
    @AppStorage("margePct") private var wastePct: Double = 10
    @AppStorage("charge") private var loadRaw = LoadCase.roof.rawValue
    @AppStorage("cloisonDouble") private var partitionDouble = true
    @AppStorage("entremises") private var blockingRow = false
    @AppStorage("gypse4x12") private var gypsum4x12 = false
    @AppStorage("revetement") private var sheathing = "OSB 7/16″"
    @AppStorage("essence") private var speciesRaw = LumberSpecies.spf.rawValue
    @AppStorage("neigeKPa") private var snowKPa: Double = 2.5
    @AppStorage("porteeFermesPi") private var trussSpanFt: Double = 32
    @AppStorage("montantsPleins") private var fullLength = true
    @AppStorage("margeCoupe") private var cutMargin: Double = 6
    @State private var includeCeiling = false
    @State private var tJunctions = 0
    @State private var newWall = ""
    @State private var pdfURL: URL?

    init(title: String, walls: [WallItem], closed: Bool, wallHeight: Double?, openings: [Opening],
         floorArea: Double = 0, client: Client? = nil, project: Project? = nil) {
        self.title = title
        self.closed = closed
        self.openings = openings
        self.floorArea = floorArea
        self.client = client
        self.project = project
        _walls = State(initialValue: walls)
        _heightIn = State(initialValue: ((wallHeight ?? 8 * U.ft) / U.inch).rounded())
    }

    /// À partir d'une mesure : un mur par côté du contour (lettres du plan coté), ou les murs réels d'un scan.
    init(measure m: SavedMeasure, client: Client? = nil, project: Project? = nil) {
        let p = m.outline ?? []
        let n = p.count
        let closed = n >= 3
        let count = closed ? n : max(0, n - 1)
        var walls = (0..<count).map { i -> WallItem in
            let a = p[i], b = p[(i + 1) % n]
            func L(_ k: Int) -> String { k < 26 ? String(UnicodeScalar(65 + k)!) : "\(k + 1)" }
            return WallItem(name: "Mur \(L(i))–\(L((i + 1) % n))", length: hypot(b.x - a.x, b.z - a.z))
        }
        if let ws = m.walls, !ws.isEmpty {   // pièce scannée : murs réels, cloisons comprises
            walls = ws.enumerated().map { WallItem(name: "Mur \($0.offset + 1)", length: $0.element.length) }
        }
        self.init(title: m.name, walls: walls, closed: closed, wallHeight: m.wallHeight, openings: m.openings ?? [],
                  floorArea: closed ? m.area : 0, client: client, project: project)
    }

    private var waste: WasteRule { WasteRule(rawValue: wasteRaw) ?? .perTenFeet }
    private var load: LoadCase { LoadCase(rawValue: loadRaw) ?? .roof }
    private var included: [WallItem] { walls.filter(\.include) }
    private var corners: Int { closed && included.count == walls.count ? walls.count : max(0, included.count - 1) }
    private var input: AssemblyInput {
        AssemblyInput(walls: included.map { WallSpec(length: $0.length, type: $0.type) }, heightIn: heightIn, spacing: spacing,
                      lumber: lumber, load: load, waste: waste, wastePct: wastePct, corners: corners, tJunctions: tJunctions,
                      openings: openings.map { FramingOpening(width: $0.width, height: $0.height, isDoor: $0.type == "porte") },
                      partitionDoubleTop: partitionDouble, blockingRow: blockingRow, gypsum4x12: gypsum4x12,
                      ceilingArea: includeCeiling ? floorArea : 0, sheathing: sheathing,
                      species: LumberSpecies(rawValue: speciesRaw) ?? .spf, snowKPa: snowKPa,
                      supportedM: trussSpanFt * U.ft / 2, fullLengthStuds: fullLength, cutMarginIn: cutMargin)
    }

    var body: some View {
        let a = Assembly.compute(input)
        let r = a.framing
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(r.studs) × \(lumber) × \(r.studLabel)").font(.title2.weight(.bold))
                    Text("Montants pour murs de \(Fmt.ftIn(heightIn * U.inch))").foregroundStyle(.secondary)
                    Text(a.plateStock.sorted { $0.key > $1.key }.map { "\($0.value) × \(lumber) × \($0.key) pi" }.joined(separator: " · "))
                        .font(.subheadline)
                    Text("\(a.sheathingSheets) \(sheathing) · \(a.gypsumSheets) gypse").font(.subheadline).foregroundStyle(.secondary)
                        .font(.subheadline)
                }
                .padding(.vertical, 4)
                if let pdfURL {
                    ShareLink(item: pdfURL) { Label("Bon de commande (PDF)", systemImage: "doc.text").font(.headline) }
                }
                ShareLink(item: summary(a)) { Label("Liste en texte (texto, courriel)", systemImage: "square.and.arrow.up") }
            } header: { Text("À commander") } footer: {
                Text("Estimation pour \(Fmt.ftIn(r.wallFeet * U.ft)) de murs (\(included.count) mur\(included.count > 1 ? "s" : "")). Valeurs courantes de chantier : à valider avec le plan et le Code de construction du Québec.")
            }

            Section("Murs (\(included.count)/\(walls.count))") {
                ForEach($walls) { $w in
                    HStack {
                        Toggle(isOn: $w.include) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(w.name)
                                Text(Fmt.ftIn(w.length)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Menu {
                            Picker("Type", selection: $w.type) { ForEach(WallType.allCases) { Text($0.rawValue).tag($0) } }
                        } label: {
                            Text(w.type.short).font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                    }
                }
                .onDelete { walls.remove(atOffsets: $0) }
                HStack {
                    TextField("Ajouter un mur, ex. 32 ou 12'6", text: $newWall).keyboardType(.numbersAndPunctuation)
                    Button("Ajouter") {
                        if let l = parseFeet(newWall) {
                            walls.append(WallItem(name: "Mur \(walls.count + 1)", length: l))
                            newWall = ""
                        }
                    }
                    .disabled(parseFeet(newWall) == nil)
                }
            }

            Section("Réglages") {
                Picker("Entraxe", selection: $spacing) {
                    Text("12″").tag(12.0); Text("16″").tag(16.0); Text("19,2″").tag(19.2); Text("24″").tag(24.0)
                }
                .pickerStyle(.segmented)
                Picker("Bois", selection: $lumber) { Text("2x4").tag("2x4"); Text("2x6").tag("2x6") }
                    .pickerStyle(.segmented)
                Picker("Montants", selection: $fullLength) {
                    Text("Longueurs pleines").tag(true); Text("Précoupés").tag(false)
                }
                .pickerStyle(.segmented)
                if fullLength {
                    Stepper(value: $cutMargin, in: 0...24, step: 1) {
                        LabeledContent("Marge de coupe", value: Fmt.inches(cutMargin * U.inch))
                    }
                }
                Stepper(value: $heightIn, in: 72...240, step: 1) {
                    LabeledContent("Hauteur des murs", value: Fmt.ftIn(heightIn * U.inch))
                }
                Picker("Charge des murs porteurs", selection: $loadRaw) {
                    ForEach(LoadCase.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Stepper("Jonctions en T : \(tJunctions)", value: $tJunctions, in: 0...40)
                Toggle("Sablière double sur les cloisons", isOn: $partitionDouble)
                Toggle("Rangée d'entremises à mi-hauteur", isOn: $blockingRow)
                Picker("Marge", selection: $wasteRaw) {
                    ForEach(WasteRule.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                if waste == .percent {
                    Stepper("Marge : \(Int(wastePct)) %", value: $wastePct, in: 0...30, step: 5)
                }
            }

            Section("Composition des montants") {
                LabeledContent("Le long des murs", value: "\(r.baseStuds)")
                if r.cornerStuds > 0 { LabeledContent("Poteaux de coin (\(corners) × 2)", value: "+ \(r.cornerStuds)") }
                if r.tStuds > 0 { LabeledContent("Jonctions en T (\(tJunctions) × 2)", value: "+ \(r.tStuds)") }
                if !openings.isEmpty {
                    LabeledContent("Ouvertures : pleine hauteur + nains (\(openings.count) × 4)", value: "+ \(r.openingStuds)")
                    LabeledContent("Retirés dans les ouvertures", value: "− \(r.removedStuds)")
                }
                if r.wasteStuds > 0 { LabeledContent("Marge (\(waste.rawValue))", value: "+ \(r.wasteStuds)") }
                LabeledContent("Total", value: "\(r.studs)").fontWeight(.semibold)
                if r.cripples > 0 { LabeledContent("Montants de remplissage (bouts courts)", value: "\(r.cripples)") }
                ForEach(a.plateStock.sorted { $0.key > $1.key }, id: \.key) { ft, n in
                    LabeledContent("Lisses et sablières \(lumber) × \(ft) pi", value: "\(n)")
                }
                if a.blockingPieces > 0 { LabeledContent("Entremises", value: "\(a.blockingPieces) × 16 pi") }
                if a.sillPieces > 0 {
                    LabeledContent("Lisse d'assise (traité)", value: "\(a.sillPieces) × 16 pi")
                    LabeledContent("Boulons d'ancrage ½″", value: "\(a.anchorBolts)")
                }
            }

            if !a.headers.isEmpty {
                Section {
                    Picker("Essence", selection: $speciesRaw) {
                        ForEach(LumberSpecies.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    Picker("Charge de neige spécifiée", selection: $snowKPa) {
                        ForEach(HeaderTable.snowLoads, id: \.self) { Text("\(Fmt.num($0, 1)) kPa").tag($0) }
                    }
                    Stepper(value: $trussSpanFt, in: 8...60, step: 1) {
                        LabeledContent("Portée des fermes de toit", value: "\(Fmt.num(trussSpanFt, 0)) pi")
                    }
                    ForEach(Array(zip(openings, a.headers).enumerated()), id: \.offset) { _, pair in
                        LabeledContent {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("\(pair.1.size) · \(Fmt.ftIn(pair.1.lengthIn * U.inch))").fontWeight(.semibold)
                                Text(pair.1.fromTable ? "Tableau officiel · portée max \(Fmt.L(pair.1.maxSpanM))" : "À valider")
                                    .font(.caption2).foregroundStyle(pair.1.fromTable ? .green : .orange)
                            }
                        } label: {
                            Text("\(pair.0.label) \(Fmt.inches(pair.0.width))")
                        }
                    }
                } header: { Text("Linteaux (largeur + 3″)") } footer: {
                    Text(headerNote(a))
                }
            }

            Section {
                Picker("Revêtement intermédiaire", selection: $sheathing) {
                    Text("OSB 7/16″").tag("OSB 7/16″"); Text("Contreplaqué ½″").tag("Contreplaqué ½″")
                }
                LabeledContent("Feuilles 4×8 (murs extérieurs)", value: "\(a.sheathingSheets)")
                Picker("Format du gypse", selection: $gypsum4x12) { Text("4×8").tag(false); Text("4×12").tag(true) }
                    .pickerStyle(.segmented)
                if floorArea > 0 { Toggle("Gypse au plafond (\(Fmt.A(floorArea)))", isOn: $includeCeiling) }
                LabeledContent("Feuilles de gypse ½″", value: "\(a.gypsumSheets)")
                LabeledContent("Isolant des murs extérieurs", value: "\(Fmt.num(a.insulationFt2, 0)) pi²")
                LabeledContent("Pare-vapeur 6 mil (10×100 pi)", value: "\(a.vaporRolls) rouleau(x)")
                LabeledContent("Pare-air (9×100 pi)", value: "\(a.airRolls) rouleau(x)")
            } header: { Text("Revêtements et isolation") } footer: {
                Text("Ouvertures retirées, +10 % de pertes. Murs extérieurs : gypse sur une face ; murs intérieurs et cloisons : deux faces.")
            }

            Section("Références au code (à valider)") {
                ref("9.23.10.1", "Dimension et espacement des montants selon la charge et la hauteur")
                ref("9.23.11.3", "Sablière double, joints décalés")
                ref("9.23.12.3", "Portée des linteaux selon la charge")
                ref("9.23.6", "Ancrage de la lisse d'assise à la fondation")
                ref("9.10.16", "Coupe-feu dans les vides de construction")
                Text("Code de construction du Québec, Chapitre I – Bâtiment (Partie 9). Les valeurs de l'app sont des pratiques courantes, pas les tableaux officiels.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Ossature · \(title)")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: a.lines) {
            let pages = OrderPDF.pages(lines: a.lines, title: title, client: client, project: project,
                                       subtitle: "\(Fmt.ftIn(r.wallFeet * U.ft)) de murs · \(lumber) à \(Fmt.num(spacing, 1))″ · \(Fmt.ftIn(heightIn * U.inch))")
            pdfURL = PlanPDF.make(pages: pages, fileName: "Bon-de-commande-\(project?.number ?? title).pdf")
        }
    }

    private func headerNote(_ a: AssemblyResult) -> String {
        if a.headers.allSatisfy(\.fromTable) {
            return "Tableau « Portées maximales des poutres faîtières et des linteaux composés ne supportant que les charges du toit et du plafond, qualité n° 1 ou n° 2 » (9.23.4.2. 4) et 9.23.12.3. 1)). Longueur supportée : \(Fmt.num(trussSpanFt / 2, 0)) pi (moitié de la portée des fermes), note (1) appliquée. Charge de neige : celle de votre municipalité."
        }
        if lumber == "2x4" {
            return "En mur de 2x4, seuls 2 plis entrent : le tableau officiel reçu commence à 3 plis. Suggestion courante, à valider (tableau des linteaux 2 plis requis)."
        }
        if load != .roof {
            return "Les linteaux qui supportent un plancher demandent un autre tableau de l'annexe A. Suggestion courante, à valider."
        }
        return "Ouverture, neige ou longueur supportée hors du tableau officiel : suggestion courante, à valider ou à faire calculer."
    }

    private func ref(_ art: String, _ text: String) -> some View {
        HStack(alignment: .top) {
            Text(art).font(.caption.monospacedDigit().weight(.semibold)).frame(width: 70, alignment: .leading)
            Text(text).font(.caption)
        }
    }

    private func summary(_ a: AssemblyResult) -> String {
        var l = ["Bon de commande – \(title)",
                 "Murs : \(Fmt.ftIn(a.framing.wallFeet * U.ft)) · hauteur \(Fmt.ftIn(heightIn * U.inch)) · \(lumber) à \(Fmt.num(spacing, 1))″ c/c"]
        for line in a.lines { l.append("• \(line.item) : \(line.qty) \(line.unit)\(line.note.isEmpty ? "" : " (\(line.note))")") }
        return l.joined(separator: "\n")
    }
}

/// Bon de commande en PDF (Lettre), réparti par catégorie.
enum OrderPDF {
    @MainActor
    static func pages(lines: [OrderLine], title: String, client: Client?, project: Project?, subtitle: String) -> [AnyView] {
        let per = 26
        let chunks = stride(from: 0, to: max(lines.count, 1), by: per).map { Array(lines[$0..<min(lines.count, $0 + per)]) }
        return chunks.enumerated().map { i, chunk in
            AnyView(PageFrame(title: "Bon de commande", subtitle: "\(title) · \(subtitle)", client: client, project: project,
                              page: i + 1, pages: chunks.count) {
                VStack(alignment: .leading, spacing: 0) {
                    row(["Catégorie", "Article", "Qté", "Unité", "Note"], bold: true)
                    Rectangle().frame(height: 0.8)
                    ForEach(Array(chunk.enumerated()), id: \.offset) { k, l in
                        row([l.category, l.item, "\(l.qty)", l.unit, l.note]).background(k % 2 == 1 ? Color.gray.opacity(0.08) : .clear)
                    }
                    Text("Quantités estimées selon les pratiques courantes de charpente ; à valider avec le plan et le Code de construction du Québec (Partie 9).")
                        .font(.system(size: 7)).foregroundStyle(.gray).padding(.top, 8)
                }
            })
        }
    }

    private static let widths: [CGFloat] = [70, 200, 40, 50, 156]
    private static func row(_ c: [String], bold: Bool = false) -> some View {
        HStack(spacing: 0) {
            ForEach(c.indices, id: \.self) { i in
                Text(c[i]).font(.system(size: 8, weight: bold ? .bold : .regular)).lineLimit(2)
                    .frame(width: widths[i], alignment: i == 2 ? .trailing : .leading).padding(.horizontal, 3)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Réglages de l'app : unités et valeurs par défaut de l'ossature.
struct SettingsView: View {
    @AppStorage(UnitPref.key) private var unitsRaw = UnitPref.imperial.rawValue
    @AppStorage("entraxe") private var spacing: Double = 16
    @AppStorage("bois") private var lumber = "2x4"
    @AppStorage("marge") private var wasteRaw = WasteRule.perTenFeet.rawValue
    @AppStorage("monNom") private var myName = ""
    @AppStorage("montantsPleins") private var fullLength = true
    @AppStorage("margeCoupe") private var cutMargin: Double = 6
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Votre nom (ex. Marc)", text: $myName)
                } header: { Text("Vous") } footer: {
                    Text("Votre nom accompagne les mesures, photos et entrées que vous ajoutez, pour savoir qui a fait quoi quand un projet est partagé.")
                }
                Section {
                    Picker("Unités", selection: $unitsRaw) {
                        ForEach(UnitPref.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: { Text("Unités") } footer: {
                    Text("Pieds-pouces au 1/8″ pour le chantier ; mètres ou millimètres pour le bureau. Changeable aussi pendant une mesure.")
                }
                Section("Ossature par défaut") {
                    Picker("Entraxe", selection: $spacing) {
                        Text("12″").tag(12.0); Text("16″").tag(16.0); Text("19,2″").tag(19.2); Text("24″").tag(24.0)
                    }
                    Picker("Bois", selection: $lumber) { Text("2x4").tag("2x4"); Text("2x6").tag("2x6") }
                    Picker("Montants", selection: $fullLength) { Text("Longueurs pleines").tag(true); Text("Précoupés").tag(false) }
                    if fullLength {
                        Stepper("Marge de coupe : \(Fmt.inches(cutMargin * U.inch))", value: $cutMargin, in: 0...24, step: 1)
                    }
                    Picker("Marge", selection: $wasteRaw) {
                        ForEach(WasteRule.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                }
            }
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}
