import SwiftUI

/// Bilan de matériel d'un projet : tonnes par matériau et par famille, grand total.
struct MaterialLedgerView: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    @State private var adding = false

    var body: some View {
        if let r = store.project(projectID) {
            let p = r.project
            let loads = (p.loads ?? []).sorted { $0.date > $1.date }
            let totalVol = loads.reduce(0) { $0 + $1.volume }
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Fmt.num(p.loadsTonnes, 1)) t").font(.system(size: 40, weight: .bold)).monospacedDigit()
                        Text(totalVol > 0 ? "Volume connu : \(Fmt.V(totalVol))" : "Total de toutes les entrées")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    Button { adding = true } label: {
                        Label("Ajouter une entrée (billet de pesée)", systemImage: "plus.circle.fill").font(.headline)
                    }
                    .disabled(p.isDone)
                }

                ForEach(materialGroups, id: \.self) { g in
                    let inGroup = loads.filter { $0.group == g }
                    if !inGroup.isEmpty {
                        Section {
                            let byMat = Dictionary(grouping: inGroup, by: \.material).sorted { $0.key < $1.key }
                            ForEach(byMat, id: \.key) { mat, ls in
                                LabeledContent {
                                    Text("\(Fmt.num(ls.reduce(0) { $0 + $1.tonnes }, 1)) t").monospacedDigit().fontWeight(.semibold)
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(mat)
                                        Text("\(ls.count) entrée\(ls.count > 1 ? "s" : "")").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                Text(g)
                                Spacer()
                                Text("\(Fmt.num(inGroup.reduce(0) { $0 + $1.tonnes }, 1)) t").monospacedDigit()
                            }
                        } footer: {
                            if let m = materials.first(where: { $0.group == g && $0.id != 0 }) {
                                Text("Précision d'une estimation à partir d'un volume : \(m.precision.lowercased()).")
                            }
                        }
                    }
                }

                Section("Entrées (\(loads.count))") {
                    if loads.isEmpty {
                        Text("Aucune entrée. Ajoutez un billet de pesée, ou utilisez « Ajouter au bilan » après un scan de tas.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(loads) { l in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(l.material).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(Fmt.num(l.tonnes, 2)) t").monospacedDigit().fontWeight(.semibold)
                            }
                            Text([l.date.formatted(date: .abbreviated, time: .shortened),
                                  l.source == "scan" ? "scan" : (l.source == "saisie" ? "saisie" : "billet"),
                                  l.volume > 0 ? Fmt.V(l.volume) : nil,
                                  l.note.isEmpty ? nil : l.note, l.author.map { "par \($0)" }].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { idx in store.deleteLoads(projectID: projectID, ids: idx.map { loads[$0].id }) }
                }
            }
            .navigationTitle("Bilan de matériel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ShareLink(item: summary(p)) { Label("Partager", systemImage: "square.and.arrow.up") }
            }
            .sheet(isPresented: $adding) { LoadForm(store: store, projectID: projectID) }
        } else {
            Text("Projet supprimé.").foregroundStyle(.secondary)
        }
    }

    private func summary(_ p: Project) -> String {
        var lines = ["Bilan de matériel – projet \(p.number) \(p.name)"]
        for g in materialGroups {
            let ls = (p.loads ?? []).filter { $0.group == g }
            guard !ls.isEmpty else { continue }
            lines.append("")
            lines.append("\(g) : \(Fmt.num(ls.reduce(0) { $0 + $1.tonnes }, 1)) t")
            for (mat, x) in Dictionary(grouping: ls, by: \.material).sorted(by: { $0.key < $1.key }) {
                lines.append("  \(mat) : \(Fmt.num(x.reduce(0) { $0 + $1.tonnes }, 1)) t (\(x.count))")
            }
        }
        lines.append("")
        lines.append("TOTAL : \(Fmt.num(p.loadsTonnes, 1)) t")
        return lines.joined(separator: "\n")
    }
}

/// Nouvelle entrée : poids d'un billet de pesée, ou volume converti en tonnes.
struct LoadForm: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    @State private var materialID = 11
    @State private var byWeight = true
    @State private var tonnes = ""
    @State private var volume = ""
    @State private var humidity = 1
    @State private var note = ""
    @Environment(\.dismiss) private var dismiss

    private let imperial = UnitPref.current == .imperial
    private var material: Material { materials[materialID] }
    private func num(_ s: String) -> Double? {
        guard let v = Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)), v > 0 else { return nil }
        return v
    }
    private var volumeM3: Double? { num(volume).map { imperial ? $0 * U.yd3 : $0 } }
    private var result: (t: Double, v: Double)? {
        if byWeight { return num(tonnes).map { ($0, 0) } }
        guard let v = volumeM3 else { return nil }
        return (v * material.density(humidity), v)
    }

    var body: some View {
        NavigationStack {
            KeyboardForm {
                Section("Matériau") {
                    Picker("Matériau", selection: $materialID) {
                        ForEach(materialGroups, id: \.self) { g in
                            ForEach(materials.filter { $0.group == g && $0.id != 0 }) { m in
                                Text("\(m.name) · \(g)").tag(m.id)
                            }
                        }
                    }
                    LabeledContent("Précision de l'estimation", value: material.precision)
                        .font(.caption)
                }
                Section {
                    Picker("Selon", selection: $byWeight) {
                        Text("Poids (billet)").tag(true)
                        Text("Volume").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if byWeight {
                        HStack {
                            Text("Poids")
                            Spacer()
                            TextField("17", text: $tonnes).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                            Text("t").foregroundStyle(.secondary)
                        }
                    } else {
                        HStack {
                            Text("Volume")
                            Spacer()
                            TextField("0", text: $volume).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                            Text(imperial ? "vg³" : "m³").foregroundStyle(.secondary)
                        }
                        Picker("Humidité", selection: $humidity) {
                            ForEach(humidityLevels.indices, id: \.self) { Text(humidityLevels[$0]).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        if let r = result {
                            LabeledContent("Poids estimé", value: "≈ \(Fmt.num(r.t, 1)) t")
                        }
                    }
                    TextField("Note (fournisseur, n° de billet…)", text: $note)
                } header: { Text("Quantité") }
            }
            .navigationTitle("Nouvelle entrée")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter") {
                        guard let r = result else { return }
                        store.addLoad(MaterialLoad(material: material.name, group: material.group, tonnes: r.t, volume: r.v,
                                                   note: note, source: byWeight ? "billet" : "saisie"), to: projectID)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(result == nil)
                }
            }
        }
    }
}
