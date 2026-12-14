import SwiftUI

func mapsURL(_ address: String) -> URL? {
    URL(string: "http://maps.apple.com/?q=" + (address.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""))
}

// MARK: - Répertoire des clients (ouvert depuis l'accueil)

struct ClientsDirectory: View {
    @ObservedObject var store: ClientStore
    @State private var query = ""
    @State private var editing: Client?

    var body: some View {
        let r = store.search(query)
        List {
            if r.clients.isEmpty {
                Text(query.isEmpty ? "Aucun client. Touchez + pour en créer un." : "Aucun résultat.").foregroundStyle(.secondary)
            }
            ForEach(r.clients) { c in
                NavigationLink { ClientDetailView(store: store, clientID: c.id) } label: { ClientRow(client: c) }
            }
        }
        .searchable(text: $query, prompt: "Nom, adresse, téléphone, courriel…")
        .navigationTitle("Clients")
        .toolbar {
            Button { editing = Client(name: "") } label: { Image(systemName: "person.badge.plus") }
                .accessibilityLabel("Nouveau client")
        }
        .sheet(item: $editing) { c in ClientForm(client: c) { store.save(client: $0) } }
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
                        NavigationLink { ProjectHub(store: store, projectID: p.id) } label: {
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
