import SwiftUI

/// Mur à inclure dans le calcul d'ossature.
struct WallItem: Identifiable, Hashable {
    var id = UUID()
    var name: String
    var length: Double      // m
    var include = true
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

/// Calcul du bois d'ossature : montants, bouts courts, lisses et sablières, linteaux, marge.
struct FramingView: View {
    let title: String
    let closed: Bool                      // contour fermé : un coin à chaque mur
    @State private var walls: [WallItem]
    @State private var heightIn: Double
    let openings: [Opening]
    @AppStorage("entraxe") private var spacing: Double = 16
    @AppStorage("bois") private var lumber = "2x4"
    @AppStorage("marge") private var wasteRaw = WasteRule.perTenFeet.rawValue
    @AppStorage("margePct") private var wastePct: Double = 10
    @State private var newWall = ""

    init(title: String, walls: [WallItem], closed: Bool, wallHeight: Double?, openings: [Opening]) {
        self.title = title
        self.closed = closed
        self.openings = openings
        _walls = State(initialValue: walls)
        _heightIn = State(initialValue: ((wallHeight ?? 8 * U.ft) / U.inch).rounded())
    }

    /// Ossature à partir d'une mesure : un mur par côté du contour, lettres comme sur le plan coté.
    init(measure m: SavedMeasure) {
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
        self.init(title: m.name, walls: walls, closed: closed, wallHeight: m.wallHeight, openings: m.openings ?? [])
    }

    private var waste: WasteRule { WasteRule(rawValue: wasteRaw) ?? .perTenFeet }
    private var included: [WallItem] { walls.filter(\.include) }
    private var corners: Int { closed && included.count == walls.count ? walls.count : max(0, included.count - 1) }
    private var result: FramingResult {
        Framing.compute(walls: included.map(\.length), wallHeight: heightIn * U.inch, spacing: spacing, corners: corners,
                        openings: openings.map { FramingOpening(width: $0.width, height: $0.height, isDoor: $0.type == "porte") },
                        waste: waste, wastePct: wastePct)
    }

    var body: some View {
        let r = result
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(r.studs) montants \(lumber)").font(.title2.weight(.bold))
                    Text(r.studLabel).foregroundStyle(.secondary)
                    Text("+ \(r.platePieces + r.plateWaste) × \(lumber) de 16 pi pour lisses et sablières").font(.subheadline)
                    if !r.headers.isEmpty {
                        Text("+ \(r.headers.count) linteau\(r.headers.count > 1 ? "x" : "") (2 plis)").font(.subheadline)
                    }
                }
                .padding(.vertical, 4)
            } header: { Text("À commander") } footer: {
                Text("Estimation pour \(Fmt.ftIn(r.wallFeet * U.ft)) de murs (\(included.count) mur\(included.count > 1 ? "s" : "")). Vérifiez les exigences de votre plan et du code du bâtiment.")
            }

            Section("Réglages") {
                Picker("Entraxe", selection: $spacing) {
                    Text("12″").tag(12.0); Text("16″").tag(16.0); Text("19,2″").tag(19.2); Text("24″").tag(24.0)
                }
                .pickerStyle(.segmented)
                Picker("Bois", selection: $lumber) {
                    Text("2x4").tag("2x4"); Text("2x6").tag("2x6")
                }
                .pickerStyle(.segmented)
                Stepper(value: $heightIn, in: 72...240, step: 1) {
                    LabeledContent("Hauteur des murs", value: Fmt.ftIn(heightIn * U.inch))
                }
                Picker("Marge", selection: $wasteRaw) {
                    ForEach(WasteRule.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                if waste == .percent {
                    Stepper("Marge : \(Int(wastePct)) %", value: $wastePct, in: 0...30, step: 5)
                }
            }

            Section("Détail des montants") {
                LabeledContent("Le long des murs", value: "\(r.baseStuds)")
                if r.cornerStuds > 0 { LabeledContent("Coins (\(corners) × 2)", value: "+ \(r.cornerStuds)") }
                if !openings.isEmpty {
                    LabeledContent("Ouvertures (\(openings.count) × 4)", value: "+ \(r.openingStuds)")
                    LabeledContent("Retirés dans les ouvertures", value: "− \(r.removedStuds)")
                }
                if r.wasteStuds > 0 { LabeledContent("Marge (\(waste.rawValue))", value: "+ \(r.wasteStuds)") }
                LabeledContent("Total", value: "\(r.studs)").fontWeight(.semibold)
                if r.cripples > 0 {
                    LabeledContent("Bouts courts (cripples)", value: "\(r.cripples) ≈ \(Int(ceil(Double(r.cripples) / 3))) montant(s) à couper")
                }
            }

            Section("Lisses et sablières") {
                LabeledContent("1 lisse + 2 sablières", value: "\(Fmt.num(r.plateLinearFt, 0)) pi linéaires")
                LabeledContent("Pièces de 16 pi", value: "\(r.platePieces)" + (r.plateWaste > 0 ? " + \(r.plateWaste) marge" : ""))
            }

            if !r.headers.isEmpty {
                Section("Linteaux (2 plis, largeur + 3″)") {
                    ForEach(Array(openings.enumerated()), id: \.offset) { i, o in
                        LabeledContent("\(o.label) \(Fmt.ftIn(o.width))", value: "2 × \(Fmt.ftIn(r.headers[i] * U.inch))")
                    }
                    Text("Dimension du linteau (2x8, 2x10, 2x12) selon la portée et la charge : à valider avec le plan.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Murs (\(included.count)/\(walls.count))") {
                ForEach($walls) { $w in
                    Toggle(isOn: $w.include) {
                        LabeledContent(w.name, value: Fmt.ftIn(w.length))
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
        }
        .navigationTitle("Ossature · \(title)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ShareLink(item: summary(r)) { Label("Partager", systemImage: "square.and.arrow.up") }
        }
    }

    private func summary(_ r: FramingResult) -> String {
        var l = ["Ossature – \(title)",
                 "Murs : \(Fmt.ftIn(r.wallFeet * U.ft)) · hauteur \(Fmt.ftIn(heightIn * U.inch)) · \(lumber) à \(Fmt.num(spacing, 1))″ c/c",
                 "Montants : \(r.studs) × \(r.studLabel)",
                 "Lisses et sablières : \(r.platePieces + r.plateWaste) × 16 pi"]
        if r.cripples > 0 { l.append("Bouts courts : \(r.cripples)") }
        for (i, o) in openings.enumerated() { l.append("Linteau \(o.label) \(Fmt.ftIn(o.width)) : 2 × \(Fmt.ftIn(r.headers[i] * U.inch))") }
        l.append("Marge : \(waste == .percent ? "\(Int(wastePct)) %" : waste.rawValue)")
        return l.joined(separator: "\n")
    }
}

/// Réglages de l'app : unités et valeurs par défaut de l'ossature.
struct SettingsView: View {
    @AppStorage(UnitPref.key) private var unitsRaw = UnitPref.imperial.rawValue
    @AppStorage("entraxe") private var spacing: Double = 16
    @AppStorage("bois") private var lumber = "2x4"
    @AppStorage("marge") private var wasteRaw = WasteRule.perTenFeet.rawValue
    @AppStorage("monNom") private var myName = ""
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
