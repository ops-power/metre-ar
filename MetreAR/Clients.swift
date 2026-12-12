import SwiftUI

// MARK: - Données

/// Point du contour vu en plan (mètres, relatif au premier point posé).
struct PlanPoint: Codable, Hashable { var x: Double; var z: Double }
/// Point de profondeur vu en plan, avec sa profondeur (m).
struct DepthMark: Codable, Hashable { var x: Double; var z: Double; var d: Double }

struct SavedMeasure: Identifiable, Codable {
    var id = UUID()
    var name: String
    var date: Date
    var area: Double
    var perimeter: Double
    var depth: Double          // profondeur moyenne, ou hauteur moyenne d'un tas
    var volume: Double
    var order: Double
    var material: String
    var tonnes: Double
    var photo: String?
    // Ajouts pour le plan à l'échelle (absents des anciennes mesures)
    var kind: String?          // "contour" ou "scan"
    var outline: [PlanPoint]?
    var depthMarks: [DepthMark]?
    var maxHeight: Double?
}

/// Plan importé (PDF ou image) rangé dans un projet.
struct ImportedPlan: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var fileName: String       // fichier dans Documents/plans/
    var isPDF: Bool
    var date = Date()
}

struct Project: Identifiable, Codable {
    var id = UUID()
    var number: String
    var name: String
    var site: String           // adresse du chantier
    var created = Date()
    var measures: [SavedMeasure] = []
    var plans: [ImportedPlan]? = nil   // optionnel : absent des projets créés avant l'import

    var totalArea: Double { measures.map(\.area).reduce(0, +) }
    var totalVolume: Double { measures.map(\.volume).reduce(0, +) }
    var totalOrder: Double { measures.map(\.order).reduce(0, +) }
    var totalTonnes: Double { measures.map(\.tonnes).reduce(0, +) }
}

struct Client: Identifiable, Codable {
    var id = UUID()
    var name: String
    var address = ""
    var phone = ""
    var email = ""
    var notes = ""
    var created = Date()
    var projects: [Project] = []
}

// MARK: - Stockage (Documents/clients.json + photos JPEG)

@MainActor
final class ClientStore: ObservableObject {
    @Published var clients: [Client] = [] { didSet { persist() } }
    @Published var activeProjectID: UUID? {
        didSet { UserDefaults.standard.set(activeProjectID?.uuidString, forKey: "activeProject") }
    }

    private let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var file: URL { dir.appendingPathComponent("clients.json") }

    init() {
        if let d = try? Data(contentsOf: file), let v = try? JSONDecoder().decode([Client].self, from: d) {
            clients = v
        } else {
            migrateLegacy()
        }
        if let s = UserDefaults.standard.string(forKey: "activeProject"), let id = UUID(uuidString: s),
           locate(id) != nil {
            activeProjectID = id
        }
    }

    /// Reprend les mesures de l'ancienne version (projet.json) dans un dossier « Mesures non classées ».
    private func migrateLegacy() {
        let old = dir.appendingPathComponent("projet.json")
        guard let d = try? Data(contentsOf: old),
              let items = try? JSONDecoder().decode([SavedMeasure].self, from: d), !items.isEmpty else { return }
        clients = [Client(name: "Mesures non classées",
                          projects: [Project(number: "000", name: "Général", site: "", measures: items)])]
    }

    private func persist() {
        if let d = try? JSONEncoder().encode(clients) { try? d.write(to: file, options: .atomic) }
    }

    // MARK: Recherche d'un projet

    func locate(_ projectID: UUID?) -> (c: Int, p: Int)? {
        guard let projectID else { return nil }
        for (ci, c) in clients.enumerated() {
            if let pi = c.projects.firstIndex(where: { $0.id == projectID }) { return (ci, pi) }
        }
        return nil
    }

    func client(_ id: UUID) -> Client? { clients.first { $0.id == id } }

    func project(_ id: UUID?) -> (client: Client, project: Project)? {
        guard let l = locate(id) else { return nil }
        return (clients[l.c], clients[l.c].projects[l.p])
    }

    /// Tous les projets, triés du plus récent au plus ancien.
    var allProjects: [(client: Client, project: Project)] {
        clients.flatMap { c in c.projects.map { (c, $0) } }.sorted { $0.project.created > $1.project.created }
    }

    func label(_ id: UUID?) -> String {
        guard let r = project(id) else { return "Aucun projet" }
        return "\(r.project.number) · \(r.project.name) (\(r.client.name))"
    }

    // MARK: Barre de recherche

    func search(_ query: String) -> (clients: [Client], projects: [(client: Client, project: Project)]) {
        let q = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return (clients, []) }
        func has(_ s: String) -> Bool {
            s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current).contains(q)
        }
        let cs = clients.filter { has($0.name) || has($0.address) || has($0.email) || has($0.phone) || has($0.notes) }
        let ps = allProjects.filter { has($0.project.number) || has($0.project.name) || has($0.project.site) }
        return (cs, ps)
    }

    // MARK: Modifications

    func save(client: Client) {
        if let i = clients.firstIndex(where: { $0.id == client.id }) { clients[i] = client } else { clients.append(client) }
        clients.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func delete(clientID: UUID) {
        guard let i = clients.firstIndex(where: { $0.id == clientID }) else { return }
        for p in clients[i].projects { p.measures.forEach(removePhoto); removePlans(p) }
        if let a = locate(activeProjectID), a.c == i { activeProjectID = nil }
        clients.remove(at: i)
    }

    /// Prochain numéro de projet : AAAA-NNN (ex. 2026-004).
    func nextProjectNumber() -> String {
        let year = Calendar.current.component(.year, from: .now)
        let prefix = "\(year)-"
        let used = allProjects.compactMap { Int($0.project.number.replacingOccurrences(of: prefix, with: "")) }
        return prefix + String(format: "%03d", (used.max() ?? 0) + 1)
    }

    @discardableResult
    func addProject(clientID: UUID, number: String, name: String, site: String) -> UUID? {
        guard let i = clients.firstIndex(where: { $0.id == clientID }) else { return nil }
        let p = Project(number: number, name: name, site: site)
        clients[i].projects.insert(p, at: 0)
        return p.id
    }

    func update(project: Project) {
        guard let l = locate(project.id) else { return }
        clients[l.c].projects[l.p] = project
    }

    func delete(projectID: UUID) {
        guard let l = locate(projectID) else { return }
        clients[l.c].projects[l.p].measures.forEach(removePhoto)
        removePlans(clients[l.c].projects[l.p])
        if activeProjectID == projectID { activeProjectID = nil }
        clients[l.c].projects.remove(at: l.p)
    }

    /// Ajoute une mesure au projet actif, ou au dossier « Mesures non classées ».
    func add(_ m: SavedMeasure) {
        if let l = locate(activeProjectID) {
            clients[l.c].projects[l.p].measures.append(m)
            return
        }
        var c = clients.first { $0.name == "Mesures non classées" } ?? Client(name: "Mesures non classées")
        if c.projects.isEmpty { c.projects = [Project(number: "000", name: "Général", site: "")] }
        c.projects[0].measures.append(m)
        save(client: c)
    }

    func add(_ m: SavedMeasure, to projectID: UUID) {
        guard let l = locate(projectID) else { add(m); return }
        clients[l.c].projects[l.p].measures.append(m)
    }

        func deleteMeasures(projectID: UUID, at offsets: IndexSet) {
        guard let l = locate(projectID) else { return }
        offsets.map { clients[l.c].projects[l.p].measures[$0] }.forEach(removePhoto)
        clients[l.c].projects[l.p].measures.remove(atOffsets: offsets)
    }

    // MARK: Plans importés

    var plansDir: URL {
        let d = dir.appendingPathComponent("plans", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    func url(of plan: ImportedPlan) -> URL { plansDir.appendingPathComponent(plan.fileName) }

    /// Copie un fichier choisi (PDF ou image) dans l'app et l'ajoute au projet.
    @discardableResult
    func importPlan(from source: URL, to projectID: UUID) -> Bool {
        guard let l = locate(projectID) else { return false }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let ext = source.pathExtension.lowercased()
        let file = UUID().uuidString + "." + (ext.isEmpty ? "pdf" : ext)
        do {
            try FileManager.default.copyItem(at: source, to: plansDir.appendingPathComponent(file))
        } catch { return false }
        let plan = ImportedPlan(name: source.deletingPathExtension().lastPathComponent, fileName: file, isPDF: ext == "pdf")
        clients[l.c].projects[l.p].plans = (clients[l.c].projects[l.p].plans ?? []) + [plan]
        return true
    }

    /// Ajoute une photo (photothèque) comme plan, en JPEG.
    @discardableResult
    func importPlanImage(_ data: Data, name: String, to projectID: UUID) -> Bool {
        guard let l = locate(projectID), let img = UIImage(data: data), let jpg = img.jpegData(compressionQuality: 0.9) else { return false }
        let file = UUID().uuidString + ".jpg"
        do { try jpg.write(to: plansDir.appendingPathComponent(file)) } catch { return false }
        let plan = ImportedPlan(name: name, fileName: file, isPDF: false)
        clients[l.c].projects[l.p].plans = (clients[l.c].projects[l.p].plans ?? []) + [plan]
        return true
    }

    func rename(plan: ImportedPlan, to name: String, in projectID: UUID) {
        guard let l = locate(projectID), let i = clients[l.c].projects[l.p].plans?.firstIndex(where: { $0.id == plan.id }) else { return }
        clients[l.c].projects[l.p].plans?[i].name = name
    }

    func delete(plan: ImportedPlan, in projectID: UUID) {
        guard let l = locate(projectID) else { return }
        try? FileManager.default.removeItem(at: url(of: plan))
        clients[l.c].projects[l.p].plans?.removeAll { $0.id == plan.id }
    }

    private func removePlans(_ p: Project) {
        for plan in p.plans ?? [] { try? FileManager.default.removeItem(at: url(of: plan)) }
    }

    // MARK: Photos

    func savePhoto(_ img: UIImage) -> String? {
        guard let d = img.jpegData(compressionQuality: 0.7) else { return nil }
        let name = UUID().uuidString + ".jpg"
        do { try d.write(to: dir.appendingPathComponent(name)); return name } catch { return nil }
    }

    func image(_ name: String?) -> UIImage? {
        guard let name else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(name).path)
    }

    private func removePhoto(_ m: SavedMeasure) {
        if let p = m.photo { try? FileManager.default.removeItem(at: dir.appendingPathComponent(p)) }
    }

    // MARK: Résumé à partager

    func summary(_ projectID: UUID) -> String {
        guard let r = project(projectID) else { return "" }
        let c = r.client, p = r.project
        var lines = ["Projet \(p.number) – \(p.name)", "Client : \(c.name)"]
        if !p.site.isEmpty { lines.append("Chantier : \(p.site)") }
        if !c.phone.isEmpty { lines.append("Tél. : \(c.phone)") }
        if !c.email.isEmpty { lines.append("Courriel : \(c.email)") }
        lines.append("")
        lines += p.measures.map { (m: SavedMeasure) -> String in
            if m.kind == "hauteur" {
                return "\(m.name) : " + (m.depthMarks ?? []).map { Fmt.len($0.d, imperial: false) }.joined(separator: ", ")
            }
            if m.volume == 0 {
                return "\(m.name) : aire \(Fmt.num(m.area)) m², périmètre \(Fmt.num(m.perimeter)) m"
            }
            var t = "\(m.name)\(m.material.isEmpty ? "" : " (\(m.material))") : aire \(Fmt.num(m.area)) m², prof./haut. \(Fmt.num(m.depth * 100, 1)) cm, volume \(Fmt.num(m.volume)) m³"
            if m.order != m.volume { t += ", commande \(Fmt.num(m.order)) m³ (\(Fmt.yd3(m.order)))" }
            if m.tonnes > 0 { t += ", ≈ \(Fmt.num(m.tonnes, 1)) t" }
            return t
        }
        lines.append("TOTAL : \(Fmt.num(p.totalVolume)) m³, commande \(Fmt.num(p.totalOrder)) m³ (\(Fmt.yd3(p.totalOrder)))"
                     + (p.totalTonnes > 0 ? ", ≈ \(Fmt.num(p.totalTonnes, 1)) t" : ""))
        return lines.joined(separator: "\n")
    }
}
