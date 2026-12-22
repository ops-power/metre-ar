import SwiftUI

/// Texte modifiable d'une longueur selon l'unité : 12' 6.5 (pieds-pouces), 36.5 (pouces), 2,44 (m), 2440 (mm).
func editText(_ m: Double, short: Bool = false, _ u: UnitPref = .current) -> String {
    switch u {
    case .imperial:
        let eighths = (m / U.inch * 8).rounded() / 8
        if short { return Fmt.num(eighths, 3).replacingOccurrences(of: ",", with: ".") }
        let ft = Int(eighths / 12), inch = eighths - Double(ft) * 12
        return "\(ft)' \(Fmt.num(inch, 3).replacingOccurrences(of: ",", with: "."))"
    case .metric: return Fmt.num(m, 3)
    case .mm: return Fmt.num(m * 1000, 0).replacingOccurrences(of: "\u{202F}", with: "").replacingOccurrences(of: "\u{00A0}", with: "")
    }
}

/// Fiche d'un mur touché dans la vue 3D : mesures, ouvertures et ossature de ce mur seulement, avec correction.
struct WallDetailSheet: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let measure: SavedMeasure
    let index: Int
    var onEditOpening: (Opening) -> Void = { _ in }
    @State private var lengthText = ""
    @State private var heightText = ""
    @AppStorage("entraxe") private var spacing: Double = 16
    @AppStorage("bois") private var lumber = "2x4"
    @AppStorage("charge") private var loadRaw = LoadCase.roof.rawValue
    @AppStorage("essence") private var speciesRaw = LumberSpecies.spf.rawValue
    @AppStorage("neigeKPa") private var snowKPa: Double = 2.5
    @AppStorage("porteeFermesPi") private var trussSpanFt: Double = 32
    @AppStorage("montantsPleins") private var fullLength = true
    @AppStorage("margeCoupe") private var cutMargin: Double = 6
    @Environment(\.dismiss) private var dismiss

    private let u = UnitPref.current
    private var segs: [WallSeg] { RoomScene.segments(measure) }
    private var seg: WallSeg? { index < segs.count ? segs[index] : nil }
    private var height: Double { seg.map { $0.height > 0.5 ? $0.height : (measure.wallHeight ?? 8 * U.ft) } ?? 8 * U.ft }
    private var openings: [Opening] { (measure.openings ?? []).filter { RoomScene.wallIndex(for: $0, in: segs) == index } }

    var body: some View {
        NavigationStack {
            if let s = seg {
                let gross = s.length * height
                let net = max(0, gross - openings.reduce(0) { $0 + $1.width * $1.height })
                let a = Assembly.compute(AssemblyInput(
                    walls: [WallSpec(length: s.length, type: .exterior)], heightIn: (height / U.inch).rounded(), spacing: spacing,
                    lumber: lumber, load: LoadCase(rawValue: loadRaw) ?? .roof, corners: 0,
                    openings: openings.map { FramingOpening(width: $0.width, height: $0.height, isDoor: $0.type == "porte") },
                    species: LumberSpecies(rawValue: speciesRaw) ?? .spf, snowKPa: snowKPa, supportedM: trussSpanFt * U.ft / 2,
                    fullLengthStuds: fullLength, cutMarginIn: cutMargin))
                KeyboardForm {
                    Section {
                        LabeledContent("Longueur", value: Fmt.L(s.length)).font(.title3.weight(.semibold))
                        LabeledContent("Hauteur", value: Fmt.L(height))
                        LabeledContent("Surface brute", value: Fmt.A(gross))
                        LabeledContent("Surface nette (sans ouvertures)", value: Fmt.A(net))
                    }
                    Section("Portes et fenêtres de ce mur (\(openings.count))") {
                        if openings.isEmpty { Text("Aucune.").foregroundStyle(.secondary) }
                        ForEach(openings) { o in
                            Button { onEditOpening(o) } label: {
                                LabeledContent(o.label, value: Fmt.opening(o.width, o.height) + (o.sill > 0.05 ? " · allège \(Fmt.S(o.sill))" : ""))
                            }
                            .foregroundStyle(.primary)
                        }
                    }
                    Section("Ossature de ce mur") {
                        LabeledContent("Montants", value: "\(a.framing.studs) × \(lumber) × \(a.framing.studLabel)")
                        LabeledContent("Lisse + sablières", value: a.plateStock.sorted { $0.key > $1.key }
                            .map { "\($0.value) × \($0.key) pi" }.joined(separator: " + "))
                        ForEach(Array(zip(openings, a.headers).enumerated()), id: \.offset) { _, p in
                            LabeledContent("Linteau \(p.0.label.lowercased()) \(Fmt.inches(p.0.width))",
                                           value: "\(p.1.size)\(p.1.fromTable ? " ✓" : "")")
                        }
                        if a.sheathingSheets > 0 { LabeledContent("\("Revêtement 4×8")", value: "\(a.sheathingSheets) feuilles") }
                        LabeledContent("Gypse (une face)", value: "\(a.gypsumSheets) feuilles")
                    }
                    Section {
                        LabeledContent("Longueur") {
                            TextField("", text: $lengthText).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                        }
                        LabeledContent("Hauteur") {
                            TextField("", text: $heightText).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                        }
                        Button("Enregistrer la correction", action: save)
                            .disabled(parseLen(lengthText, u) == nil || parseLen(heightText, u) == nil)
                    } header: { Text("Corriger ce mur") } footer: {
                        Text(u == .imperial ? "Pieds-pouces, ex. 12' 6.5. " : "")
                            + Text(measure.walls?.isEmpty == false ? "Le mur est allongé ou raccourci à partir de son premier coin."
                                   : "Le coin suivant est déplacé le long du mur ; l'aire est recalculée. La hauteur s'applique à tous les murs du contour.")
                    }
                }
                .navigationTitle("Mur \(index + 1)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
                .onAppear { lengthText = editText(s.length); heightText = editText(height) }
            } else {
                Text("Mur introuvable.")
            }
        }
    }

    private func save() {
        guard let s = seg, let newLen = parseLen(lengthText, u), let newH = parseLen(heightText, u), newLen > 0.05 else { return }
        var m = measure
        let len = max(s.length, 1e-6)
        let ux = (s.x2 - s.x1) / len, uz = (s.z2 - s.z1) / len
        if var walls = m.walls, !walls.isEmpty {
            walls[index].x2 = s.x1 + ux * newLen
            walls[index].z2 = s.z1 + uz * newLen
            walls[index].height = newH
            m.walls = walls
        } else if var pts = m.outline, pts.count >= 3 {
            let j = (index + 1) % pts.count
            pts[j] = PlanPoint(x: s.x1 + ux * newLen, z: s.z1 + uz * newLen)
            m.outline = pts
            let p2 = pts.map { SIMD2($0.x, $0.z) }
            let newArea = Geo2.area(p2)
            let ratio = m.area > 0 ? newArea / m.area : 1
            m.area = newArea
            m.perimeter = Geo2.perimeter(p2)
            m.volume *= ratio; m.order *= ratio; m.tonnes *= ratio
            m.wallHeight = newH
        }
        store.update(measure: m, in: projectID)
        dismiss()
    }
}

/// Modifier une porte, une fenêtre ou une ouverture mal prise par le scan.
struct OpeningEditSheet: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let measure: SavedMeasure
    let opening: Opening
    @State private var type = "porte"
    @State private var width = ""
    @State private var height = ""
    @State private var sill = ""
    @Environment(\.dismiss) private var dismiss
    private let u = UnitPref.current

    var body: some View {
        NavigationStack {
            KeyboardForm {
                Picker("Type", selection: $type) {
                    Text("Porte").tag("porte"); Text("Fenêtre").tag("fenetre"); Text("Ouverture").tag("ouverture")
                }
                .pickerStyle(.segmented)
                Section {
                    field("Largeur", $width)
                    field("Hauteur", $height)
                    field(type == "fenetre" ? "Allège (bas de la fenêtre)" : "Seuil", $sill)
                } header: { Text("Dimensions") } footer: {
                    Text("Mesuré par le scan : \(Fmt.opening(opening.width, opening.height)). " + (u == .imperial ? "En pouces (ex. 35.5) ou pieds-pouces (6' 8)." : ""))
                }
                Section {
                    Button("Supprimer cette ouverture", role: .destructive) {
                        var m = measure
                        m.openings?.removeAll { $0.id == opening.id }
                        store.update(measure: m, in: projectID)
                        dismiss()
                    }
                }
            }
            .navigationTitle(opening.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save).fontWeight(.semibold)
                        .disabled(parseLen(width, u) == nil || parseLen(height, u) == nil)
                }
            }
            .onAppear {
                type = opening.type
                width = editText(opening.width, short: true); height = editText(opening.height, short: true)
                sill = editText(opening.sill, short: true)
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        LabeledContent(label) {
            HStack {
                TextField("", text: text).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                Text(u == .imperial ? "po" : u.short).foregroundStyle(.secondary)
            }
        }
    }

    private func save() {
        guard let w = parseLen(width, u), let h = parseLen(height, u) else { return }
        var m = measure
        if let i = m.openings?.firstIndex(where: { $0.id == opening.id }) {
            m.openings?[i].type = type
            m.openings?[i].width = w
            m.openings?[i].height = h
            m.openings?[i].sill = max(0, parseLen(sill, u) ?? 0)
        }
        store.update(measure: m, in: projectID)
        dismiss()
    }
}


/// Formulaire avec une barre « OK » au-dessus du clavier (le clavier numérique de l'iPhone n'a pas de touche OK)
/// et fermeture du clavier en faisant défiler.
struct KeyboardForm<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        Form { content }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") { hideKeyboard() }.fontWeight(.semibold)
                }
            }
    }
}

func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
