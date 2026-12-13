import SwiftUI

func mapsURL(_ address: String) -> URL? {
    URL(string: "http://maps.apple.com/?q=" + (address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""))
}

// MARK: - Liste des clients + recherche

struct ClientsView: View {
    @ObservedObject var store: ClientStore
    @State private var query = ""
    @State private var editing: Client?
    @State private var quickTask: MeasureTask?
    @State private var quickRoom = false

    var body: some View {
        NavigationStack {
            List {
                let r = store.search(query)
                if query.isEmpty, let a = store.project(store.activeProjectID) {
                    Section("Projet actif") {
                        NavigationLink { ProjectDetailView(store: store, projectID: a.project.id) } label: {
                            ProjectRow(client: a.client, project: a.project)
                        }
                    }
                }
                if query.isEmpty, !store.ongoingProjects.isEmpty {
                    Section("Projets en cours (\(store.ongoingProjects.count))") {
                        ForEach(store.ongoingProjects.filter { $0.project.id != store.activeProjectID }.prefix(8), id: \.project.id) { item in
                            NavigationLink { ProjectDetailView(store: store, projectID: item.project.id) } label: {
                                ProjectRow(client: item.client, project: item.project)
                            }
                        }
                    }
                }
                if !r.projects.isEmpty {
                    Section("Projets trouvés") {
                        ForEach(r.projects, id: \.project.id) { item in
                            NavigationLink { ProjectDetailView(store: store, projectID: item.project.id) } label: {
                                ProjectRow(client: item.client, project: item.project)
                            }
                        }
                    }
                }
                Section(query.isEmpty ? "Clients" : "Clients trouvés") {
                    if r.clients.isEmpty {
                        Text(query.isEmpty ? "Aucun client. Touchez l'icône en haut à droite pour en créer un." : "Aucun résultat.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(r.clients) { c in
                        NavigationLink { ClientDetailView(store: store, clientID: c.id) } label: { ClientRow(client: c) }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Nom, adresse, courriel, n° de projet…")
            .navigationTitle("Clients")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AddMeasureMenu(compact: true, pick: { quickTask = $0 }, room: { quickRoom = true })
                        .accessibilityLabel("Mesure rapide, sans projet")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button { editing = Client(name: "") } label: { Image(systemName: "person.badge.plus") }
                        .accessibilityLabel("Nouveau client")
                }
            }
            .sheet(item: $editing) { c in ClientForm(client: c) { store.save(client: $0) } }
            .fullScreenCover(item: $quickTask) { MeasureView(task: $0, store: store, projectID: store.activeProjectID) }
            .fullScreenCover(isPresented: $quickRoom) { RoomScanView(store: store, projectID: store.activeProjectID) }
        }
    }
}

/// Bouton + : choisir quoi mesurer. Rien n'est activé avant ce choix.
struct AddMeasureMenu: View {
    var compact = false
    let pick: (MeasureTask) -> Void
    var manual: (() -> Void)?
    var room: (() -> Void)?

    var body: some View {
        Menu {
            Button { pick(.surface) } label: { Label("Surface et profondeur", systemImage: "square.dashed") }
            Button { pick(.height) } label: { Label("Hauteurs", systemImage: "arrow.up.and.down") }
            Button { pick(.scan) } label: { Label("Scanner un tas (LiDAR)", systemImage: "cube.transparent") }
            if let room {
                Button { room() } label: { Label("Scanner une pièce en 3D (portes, fenêtres)", systemImage: "house") }
            }
            if let manual {
                Divider()
                Button { manual() } label: { Label("Saisie manuelle (sans caméra)", systemImage: "keyboard") }
            }
        } label: {
            if compact {
                Image(systemName: "ruler")
            } else {
                Label("Ajouter une mesure ou un volume", systemImage: "plus.circle.fill").font(.headline)
            }
        }
    }
}

struct ClientRow: View {
    let client: Client
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(client.name).font(.headline)
            if !client.address.isEmpty { Text(client.address).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            Text("\(client.projects.count) projet\(client.projects.count > 1 ? "s" : "")\(client.phone.isEmpty ? "" : " · \(client.phone)")")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ProjectRow: View {
    let client: Client
    let project: Project
    var showClient = true
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("\(project.number) · \(project.name)").font(.headline)
                if project.isDone {
                    Label("Terminé", systemImage: "checkmark.seal.fill").labelStyle(.titleAndIcon)
                        .font(.caption2.weight(.semibold)).foregroundStyle(.green)
                }
            }
            Text([showClient ? client.name : nil, project.site.isEmpty ? nil : project.site].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text("\(project.measures.count) mesure\(project.measures.count > 1 ? "s" : "") · \(Fmt.num(project.totalVolume)) m³")
                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

// MARK: - Fiche client

struct ClientForm: View {
    @State private var client: Client
    let onSave: (Client) -> Void
    @Environment(\.dismiss) private var dismiss

    init(client: Client, onSave: @escaping (Client) -> Void) {
        _client = State(initialValue: client)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Client") {
                    TextField("Nom ou entreprise", text: $client.name)
                    TextField("Adresse", text: $client.address, axis: .vertical)
                }
                Section("Contact") {
                    TextField("Téléphone", text: $client.phone).keyboardType(.phonePad)
                    TextField("Courriel", text: $client.email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                Section("Notes") {
                    TextField("Notes (accès au terrain, préférences…)", text: $client.notes, axis: .vertical).lineLimit(3...8)
                }
            }
            .navigationTitle(client.name.isEmpty ? "Nouveau client" : client.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { onSave(client); dismiss() }
                        .disabled(client.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct ClientDetailView: View {
    @ObservedObject var store: ClientStore
    let clientID: UUID
    @State private var editing: Client?
    @State private var newProject = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let c = store.client(clientID) {
            List {
                Section("Coordonnées") {
                    if !c.address.isEmpty, let u = mapsURL(c.address) {
                        Link(destination: u) { Label(c.address, systemImage: "mappin.and.ellipse") }
                    }
                    if !c.phone.isEmpty, let u = URL(string: "tel:" + c.phone.filter { "0123456789+".contains($0) }) {
                        Link(destination: u) { Label(c.phone, systemImage: "phone") }
                    }
                    if !c.email.isEmpty, let u = URL(string: "mailto:" + c.email) {
                        Link(destination: u) { Label(c.email, systemImage: "envelope") }
                    }
                    if !c.notes.isEmpty { Text(c.notes).foregroundStyle(.secondary) }
                    if c.address.isEmpty && c.phone.isEmpty && c.email.isEmpty {
                        Text("Aucune coordonnée. Touchez Modifier.").foregroundStyle(.secondary)
                    }
                }
                Section("Plans") {
                    NavigationLink { PlansView(store: store, clientID: c.id, projectID: c.projects.first?.id) } label: {
                        Label("Plans et PDF", systemImage: "doc.richtext")
                    }
                    .disabled(c.projects.isEmpty)
                }
                Section("Projets") {
                    ForEach(c.projects) { p in
                        NavigationLink { ProjectDetailView(store: store, projectID: p.id) } label: {
                            ProjectRow(client: c, project: p, showClient: false)
                        }
                    }
                    .onDelete { idx in for i in idx { store.delete(projectID: c.projects[i].id) } }
                    Button { newProject = true } label: { Label("Nouveau projet", systemImage: "plus") }
                }
                Section {
                    Button("Supprimer ce client", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle(c.name)
            .toolbar { Button("Modifier") { editing = c } }
            .sheet(item: $editing) { ClientForm(client: $0) { store.save(client: $0) } }
            .sheet(isPresented: $newProject) { ProjectForm(store: store, clientID: c.id, site: c.address) }
            .confirmationDialog("Supprimer \(c.name) et tous ses projets ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { dismiss(); store.delete(clientID: c.id) }
            }
        } else {
            Text("Client supprimé.").foregroundStyle(.secondary)
        }
    }
}

// MARK: - Projets

struct ProjectForm: View {
    @ObservedObject var store: ClientStore
    let clientID: UUID
    @State private var number: String
    @State private var name = ""
    @State private var site: String
    @State private var makeActive = true
    @Environment(\.dismiss) private var dismiss

    init(store: ClientStore, clientID: UUID, site: String) {
        _store = ObservedObject(wrappedValue: store)
        self.clientID = clientID
        _site = State(initialValue: site)
        _number = State(initialValue: store.nextProjectNumber())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Projet") {
                    TextField("Numéro de projet", text: $number)
                    TextField("Nom (ex. Fondation garage)", text: $name)
                    TextField("Adresse du chantier", text: $site, axis: .vertical)
                }
                Toggle("Utiliser pour les nouvelles mesures", isOn: $makeActive)
            }
            .navigationTitle("Nouveau projet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Créer") {
                        let id = store.addProject(clientID: clientID, number: number.trimmingCharacters(in: .whitespaces),
                                                  name: name.isEmpty ? "Projet" : name, site: site)
                        if makeActive { store.activeProjectID = id }
                        dismiss()
                    }
                    .disabled(number.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct ProjectEditForm: View {
    @ObservedObject var store: ClientStore
    @State private var project: Project
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(store: ClientStore, project: Project) {
        _store = ObservedObject(wrappedValue: store)
        _project = State(initialValue: project)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Projet") {
                    TextField("Numéro de projet", text: $project.number)
                    TextField("Nom", text: $project.name)
                    TextField("Adresse du chantier", text: $project.site, axis: .vertical)
                }
                Section { Button("Supprimer ce projet", role: .destructive) { confirmDelete = true } }
            }
            .navigationTitle("Modifier le projet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer") { store.update(project: project); dismiss() } }
            }
            .confirmationDialog("Supprimer ce projet et ses mesures ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { store.delete(projectID: project.id); dismiss() }
            }
        }
    }
}

struct ProjectDetailView: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    @State private var editing = false
    @State private var task: MeasureTask?
    @State private var manualEntry = false
    @State private var confirmFinish = false
    @State private var roomScan = false

    var body: some View {
        if let r = store.project(projectID) {
            let c = r.client, p = r.project
            List {
                Section {
                    LabeledContent("Numéro", value: p.number)
                    LabeledContent("Client", value: c.name)
                    if !p.site.isEmpty, let u = mapsURL(p.site) {
                        Link(destination: u) { Label(p.site, systemImage: "mappin.and.ellipse") }
                    }
                    if let done = p.completedAt {
                        Label("Projet terminé le \(done.formatted(date: .long, time: .omitted))", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    } else if store.activeProjectID == p.id {
                        Label("Projet actif : les nouvelles mesures vont ici", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button { store.activeProjectID = p.id } label: {
                            Label("Utiliser pour les nouvelles mesures", systemImage: "scope")
                        }
                    }
                }
                Section("Mesures") {
                    if p.isDone {
                        Text("Projet terminé : rouvrez-le pour ajouter des mesures.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        AddMeasureMenu(pick: { task = $0 }, manual: { manualEntry = true }, room: { roomScan = true })
                    }
                    if p.measures.isEmpty {
                        Text("Aucune mesure. Activez ce projet, mesurez, puis « Enregistrer » dans Résultats.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(p.measures) { m in
                        NavigationLink { PlanScreen(store: store, projectID: p.id, measureID: m.id) } label: {
                            MeasureRow(m: m, image: store.image(m.photo))
                        }
                    }
                    .onDelete { store.deleteMeasures(projectID: p.id, at: $0) }
                }
                Section("Photos du projet") {
                    NavigationLink {
                        ProjectPhotosView(store: store, projectID: p.id, stage: p.isDone ? .done : .progress)
                    } label: {
                        ProjectPhotosRow(store: store, project: p)
                    }
                }
                ImportedPlansSection(store: store, projectID: p.id)
                if !p.measures.isEmpty {
                    Section("Total") {
                        LabeledContent("Aire", value: "\(Fmt.num(p.totalArea)) m²")
                        LabeledContent("Volume", value: "\(Fmt.num(p.totalVolume)) m³")
                        LabeledContent("À commander", value: "\(Fmt.num(p.totalOrder)) m³ · \(Fmt.yd3(p.totalOrder))")
                        if p.totalTonnes > 0 { LabeledContent("Poids approx.", value: "\(Fmt.num(p.totalTonnes, 1)) t") }
                    }
                    .monospacedDigit()
                }
                Section {
                    if p.isDone {
                        Button { store.setDone(false, projectID: p.id) } label: {
                            Label("Rouvrir le projet", systemImage: "arrow.uturn.backward.circle")
                        }
                    } else {
                        Button { confirmFinish = true } label: {
                            Label("Terminer le projet en cours", systemImage: "checkmark.seal.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.green)
                        .listRowBackground(Color.clear)
                    }
                } footer: {
                    if !p.isDone {
                        Text("Le projet sera marqué terminé avec la date du jour. Vous pourrez encore y ajouter des photos et le rouvrir au besoin.")
                    }
                }
            }
            .navigationTitle(p.number)
            .confirmationDialog("Terminer le projet \(p.number) ?", isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("Terminer le projet") { store.setDone(true, projectID: p.id) }
                Button("Annuler", role: .cancel) {}
            } message: {
                Text(p.photos(.done).isEmpty
                     ? "Aucune photo « Terminé » pour l'instant : pensez à photographier le résultat final."
                     : "\(p.photos(.done).count) photo(s) du résultat final enregistrée(s).")
            }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    NavigationLink { PlansView(store: store, clientID: c.id, projectID: p.id) } label: {
                        Label("Plans", systemImage: "doc.richtext")
                    }
                    ShareLink(item: store.summary(p.id)) { Label("Résumé", systemImage: "square.and.arrow.up") }
                    Button("Modifier") { editing = true }
                }
            }
            .sheet(isPresented: $editing) { ProjectEditForm(store: store, project: p) }
            .sheet(isPresented: $manualEntry) { ManualMeasureForm(store: store, projectID: p.id) }
            .fullScreenCover(item: $task) { MeasureView(task: $0, store: store, projectID: p.id) }
            .fullScreenCover(isPresented: $roomScan) { RoomScanView(store: store, projectID: p.id) }
        } else {
            Text("Projet supprimé.").foregroundStyle(.secondary)
        }
    }
}

struct MeasureRow: View {
    let m: SavedMeasure
    let image: UIImage?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(.headline)
                Text([m.material.isEmpty ? nil : m.material, m.date.formatted(date: .abbreviated, time: .shortened)]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if m.kind == "hauteur" {
                    Text((m.depthMarks ?? []).map { Fmt.len($0.d, imperial: false) }.joined(separator: " · "))
                        .font(.subheadline).monospacedDigit()
                } else if m.volume == 0 {
                    Text("Aire \(Fmt.num(m.area)) m² · périmètre \(Fmt.num(m.perimeter)) m")
                        .font(.subheadline).monospacedDigit()
                    if let ops = m.openings, !ops.isEmpty {
                        Text("\(ops.filter { $0.type == "porte" }.count) porte(s) · \(ops.filter { $0.type == "fenetre" }.count) fenêtre(s)\(m.wallHeight.map { " · murs \(Fmt.num($0)) m" } ?? "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else if m.tonnes == 0 && m.order == m.volume {
                    Text("\(Fmt.num(m.area)) m² × \(Fmt.num(m.depth * 100, 1)) cm = \(Fmt.num(m.volume)) m³ · \(Fmt.yd3(m.volume))")
                        .font(.subheadline).monospacedDigit()
                } else {
                Text("\(Fmt.num(m.area)) m² × \(Fmt.num(m.depth * 100, 1)) cm = \(Fmt.num(m.volume)) m³")
                    .font(.subheadline).monospacedDigit()
                Text("Commande \(Fmt.num(m.order)) m³ · \(Fmt.yd3(m.order))" + (m.tonnes > 0 ? " · ≈ \(Fmt.num(m.tonnes, 1)) t" : ""))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                }
                if m.outline?.isEmpty == false {
                    Label("Plan à l'échelle", systemImage: "square.dashed").font(.caption2).foregroundStyle(.blue)
                }
            }
        }
    }
}
