import SwiftUI

// MARK: - Données

/// Point du contour vu en plan (mètres, relatif au premier point posé).
struct PlanPoint: Codable, Hashable { var x: Double; var z: Double }
/// Point de profondeur vu en plan, avec sa profondeur (m).
struct DepthMark: Codable, Hashable { var x: Double; var z: Double; var d: Double }

/// Porte, fenêtre ou ouverture dans un mur (coordonnées du contour enregistré, en mètres).
struct Opening: Identifiable, Codable, Hashable {
    var id = UUID()
    var type: String          // "porte", "fenetre" ou "ouverture"
    var x: Double             // centre, vu en plan
    var z: Double
    var angle: Double         // direction du mur (radians, vue en plan)
    var width: Double
    var height: Double
    var sill: Double          // hauteur du bas de l'ouverture au-dessus du plancher

    var label: String { type == "porte" ? "Porte" : (type == "fenetre" ? "Fenêtre" : "Ouverture") }
    var prefix: String { type == "porte" ? "Po" : (type == "fenetre" ? "F" : "O") }
}

/// Mur réel détecté par le scan (cloisons intérieures comprises), en coordonnées du contour.
struct WallSeg: Codable, Hashable {
    var x1: Double, z1: Double, x2: Double, z2: Double
    var height: Double
    var length: Double { hypot(x2 - x1, z2 - z1) }
}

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
    // Pièce en 3D
    var wallHeight: Double?
    var openings: [Opening]?
    var roomFile: String?      // modèle USDZ de RoomPlan (Documents/)
    var walls: [WallSeg]?      // murs réels du scan de pièce
    var author: String?        // qui a pris la mesure
    var quality: Int?          // indice de confiance (0 à 100) au moment de la prise
    var sigma: Double?         // précision estimée d'un point (m)
}

/// Plan importé (PDF ou image) rangé dans un projet.
struct ImportedPlan: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var fileName: String       // fichier dans Documents/plans/
    var isPDF: Bool
    var date = Date()
}

/// Étape d'une photo de chantier.
enum PhotoStage: String, Codable, CaseIterable, Identifiable {
    case before = "Avant", progress = "En cours", done = "Terminé"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .before: return "camera"
        case .progress: return "hammer"
        case .done: return "checkmark.seal"
        }
    }
}

struct ProjectPhoto: Identifiable, Codable, Hashable {
    var id = UUID()
    var fileName: String
    var stage: PhotoStage
    var date = Date()
    var author: String?
}

extension SavedMeasure {
    var isCircle: Bool { kind == "manuel" && (outline?.count ?? 0) >= 40 }
    var canSquare: Bool { (outline?.count ?? 0) >= 3 && !isCircle && kind != "scan" && kind != "hauteur" && kind != "piece" }
    var canShow3D: Bool { (outline?.count ?? 0) >= 3 && !isCircle && kind != "scan" && kind != "hauteur" }

    /// Surface de murs nette : périmètre × hauteur, moins les ouvertures.
    var netWallArea: Double {
        let h = wallHeight ?? 8 * U.ft
        return max(0, perimeter * h - (openings ?? []).reduce(0) { $0 + $1.width * $1.height })
    }

    /// Version équerrée de la mesure : contour nettoyé, orienté, côtés presque droits à 90°.
    /// Aire et périmètre recalculés ; volume, commande et tonnes ajustés dans la même proportion.
    func squared() -> (measure: SavedMeasure, fixed: Int) {
        let p2 = (outline ?? []).map { SIMD2($0.x, $0.z) }
        let r = Geo2.square(Geo2.clean(p2))
        var m = self
        m.outline = r.points.map { PlanPoint(x: $0.x, z: $0.y) }
        m.depthMarks = depthMarks?.map { d in
            let q = Geo2.rotate([SIMD2(d.x, d.z)], by: r.rotation)[0]
            return DepthMark(x: q.x, z: q.y, d: d.d)
        }
        m.openings = openings?.map { o in
            var n = o
            let q = Geo2.rotate([SIMD2(o.x, o.z)], by: r.rotation)[0]
            n.x = q.x; n.z = q.y; n.angle = o.angle + r.rotation
            return n
        }
        let newArea = Geo2.area(r.points)
        let ratio = area > 0 ? newArea / area : 1
        m.area = newArea
        m.perimeter = Geo2.perimeter(r.points)
        m.volume *= ratio; m.order *= ratio; m.tonnes *= ratio
        return (m, r.fixed)
    }
}

/// Entrée du bilan de matériel : seulement le matériau, le poids et le volume (pas le scan).
struct MaterialLoad: Identifiable, Codable, Hashable {
    var id = UUID()
    var date = Date()
    var material: String       // nom du matériau (ex. « 0-¾″ (MG-20) »)
    var group: String          // famille (Agrégats, Terres…)
    var tonnes: Double
    var volume: Double         // m³ (0 si inconnu)
    var note: String = ""      // fournisseur, n° de billet…
    var source: String = "billet"   // "scan", "saisie" ou "billet"
    var author: String?
}

struct Project: Identifiable, Codable {
    var id = UUID()
    var number: String
    var name: String
    var site: String           // adresse du chantier
    var created = Date()
    var measures: [SavedMeasure] = []
    var plans: [ImportedPlan]? = nil   // optionnel : absent des projets créés avant l'import
    var photos: [ProjectPhoto]? = nil
    var completedAt: Date? = nil       // date de fin ; nil = projet en cours
    var loads: [MaterialLoad]? = nil   // bilan de matériel
    var participants: [String]? = nil  // personnes ayant travaillé sur le projet

    /// Tous les noms connus : participants déclarés et auteurs des mesures, photos et entrées.
    var people: [String] {
        let names = (participants ?? []) + measures.compactMap(\.author) + (photos ?? []).compactMap(\.author)
            + (loads ?? []).compactMap(\.author)
        var seen = Set<String>()
        return names.filter { !$0.isEmpty && seen.insert($0).inserted }
    }
    var loadsTonnes: Double { (loads ?? []).reduce(0) { $0 + $1.tonnes } }

    var isDone: Bool { completedAt != nil }
    func photos(_ stage: PhotoStage) -> [ProjectPhoto] { (photos ?? []).filter { $0.stage == stage } }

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
    /// Nom de la personne qui utilise cet appareil (Réglages).
    static var myName: String? {
        let n = UserDefaults.standard.string(forKey: "monNom")?.trimmingCharacters(in: .whitespaces) ?? ""
        return n.isEmpty ? nil : n
    }

    func add(_ m: SavedMeasure) {
        var m = m
        if m.author == nil { m.author = Self.myName }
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
        var m = m
        if m.author == nil { m.author = Self.myName }
        guard let l = locate(projectID) else { add(m); return }
        clients[l.c].projects[l.p].measures.append(m)
    }

        // MARK: Partage avec un participant (fichier .metre, sans cloud)

    /// Écrit un fichier .metre : le client, ce projet et tous ses fichiers (photos, plans, modèles 3D).
    func exportPackage(projectID: UUID) -> URL? {
        guard let r = project(projectID) else { return nil }
        var client = r.client
        client.projects = [r.project]
        var files = [String: Data]()
        func take(_ name: String?, _ url: URL) { if let name, files[name] == nil, let d = try? Data(contentsOf: url) { files[name] = d } }
        for m in r.project.measures {
            take(m.photo, dir.appendingPathComponent(m.photo ?? ""))
            take(m.roomFile, dir.appendingPathComponent(m.roomFile ?? ""))
        }
        for ph in r.project.photos ?? [] { take(ph.fileName, dir.appendingPathComponent(ph.fileName)) }
        for pl in r.project.plans ?? [] { take("plans/" + pl.fileName, url(of: pl)) }
        let pkg = ProjectPackage(exportedBy: Self.myName ?? "", client: client, files: files)
        let safe = "Projet-\(r.project.number)".replacingOccurrences(of: "/", with: "-")
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).metre")
        guard let data = try? JSONEncoder().encode(pkg), (try? data.write(to: out, options: .atomic)) != nil else { return nil }
        return out
    }

    /// Importe un fichier .metre : ajoute le client et le projet, ou fusionne avec ceux déjà présents
    /// (seuls les éléments nouveaux sont ajoutés ; rien n'est supprimé). Renvoie un résumé.
    func importPackage(from url: URL) -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              let pkg = try? JSONDecoder().decode(ProjectPackage.self, from: data),
              let incoming = pkg.client.projects.first else {
            return "Ce fichier n'est pas un projet Métré AR valide."
        }
        for (name, d) in pkg.files {
            let target = name.hasPrefix("plans/") ? plansDir.appendingPathComponent(String(name.dropFirst(6)))
                                                 : dir.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: target.path) { try? d.write(to: target) }
        }
        let who = pkg.exportedBy.isEmpty ? "" : " de \(pkg.exportedBy)"
        if let l = locate(incoming.id) {
            var p = clients[l.c].projects[l.p]
            let m = incoming.measures.filter { x in !p.measures.contains { $0.id == x.id } }
            let ph = (incoming.photos ?? []).filter { x in !(p.photos ?? []).contains { $0.id == x.id } }
            let pl = (incoming.plans ?? []).filter { x in !(p.plans ?? []).contains { $0.id == x.id } }
            let ld = (incoming.loads ?? []).filter { x in !(p.loads ?? []).contains { $0.id == x.id } }
            p.measures += m
            p.photos = (p.photos ?? []) + ph
            p.plans = (p.plans ?? []) + pl
            p.loads = (p.loads ?? []) + ld
            var people = Set(p.participants ?? [])
            people.formUnion(incoming.participants ?? [])
            if !pkg.exportedBy.isEmpty { people.insert(pkg.exportedBy) }
            p.participants = people.sorted()
            clients[l.c].projects[l.p] = p
            let total = m.count + ph.count + pl.count + ld.count
            return total == 0 ? "Projet \(p.number)\(who) : déjà à jour, rien de nouveau."
                : "Projet \(p.number)\(who) : \(m.count) mesure(s), \(ph.count) photo(s), \(pl.count) plan(s) et \(ld.count) entrée(s) de matériel ajoutés."
        }
        var p = incoming
        if !pkg.exportedBy.isEmpty { p.participants = Array(Set((p.participants ?? []) + [pkg.exportedBy])).sorted() }
        if let i = clients.firstIndex(where: { $0.id == pkg.client.id || $0.name.lowercased() == pkg.client.name.lowercased() }) {
            clients[i].projects.insert(p, at: 0)
        } else {
            var c = pkg.client
            c.projects = [p]
            save(client: c)
        }
        return "Nouveau projet \(p.number) – \(p.name)\(who) ajouté."
    }

    // MARK: Bilan de matériel

    /// Ajoute une entrée au bilan du projet (ou au dossier « Mesures non classées »).
    func addLoad(_ load: MaterialLoad, to projectID: UUID?) {
        var load = load
        if load.author == nil { load.author = Self.myName }
        if let l = locate(projectID) {
            clients[l.c].projects[l.p].loads = (clients[l.c].projects[l.p].loads ?? []) + [load]
            return
        }
        var c = clients.first { $0.name == "Mesures non classées" } ?? Client(name: "Mesures non classées")
        if c.projects.isEmpty { c.projects = [Project(number: "000", name: "Général", site: "")] }
        c.projects[0].loads = (c.projects[0].loads ?? []) + [load]
        save(client: c)
    }

    func deleteLoads(projectID: UUID, ids: [UUID]) {
        guard let l = locate(projectID) else { return }
        clients[l.c].projects[l.p].loads?.removeAll { ids.contains($0.id) }
    }

    func update(measure: SavedMeasure, in projectID: UUID) {
        guard let l = locate(projectID), let i = clients[l.c].projects[l.p].measures.firstIndex(where: { $0.id == measure.id }) else { return }
        clients[l.c].projects[l.p].measures[i] = measure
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
        for ph in p.photos ?? [] { try? FileManager.default.removeItem(at: dir.appendingPathComponent(ph.fileName)) }
    }

    // MARK: Photos de chantier

    /// Ajoute une photo de chantier (réduite à 2400 px de côté pour économiser l'espace).
    func addPhoto(_ img: UIImage, stage: PhotoStage, to projectID: UUID) {
        guard let l = locate(projectID) else { return }
        let side = max(img.size.width, img.size.height)
        let small = side > 2400
            ? (img.preparingThumbnail(of: CGSize(width: img.size.width * 2400 / side, height: img.size.height * 2400 / side)) ?? img)
            : img
        guard let name = savePhoto(small) else { return }
        clients[l.c].projects[l.p].photos = (clients[l.c].projects[l.p].photos ?? []) + [ProjectPhoto(fileName: name, stage: stage, author: Self.myName)]
    }

    func move(photo: ProjectPhoto, to stage: PhotoStage, in projectID: UUID) {
        guard let l = locate(projectID), let i = clients[l.c].projects[l.p].photos?.firstIndex(where: { $0.id == photo.id }) else { return }
        clients[l.c].projects[l.p].photos?[i].stage = stage
    }

    func delete(photo: ProjectPhoto, in projectID: UUID) {
        guard let l = locate(projectID) else { return }
        try? FileManager.default.removeItem(at: dir.appendingPathComponent(photo.fileName))
        clients[l.c].projects[l.p].photos?.removeAll { $0.id == photo.id }
    }

    func photoURL(_ photo: ProjectPhoto) -> URL { dir.appendingPathComponent(photo.fileName) }

    /// Copie un modèle 3D (USDZ) dans l'app et renvoie son nom de fichier.
    func saveRoomFile(from url: URL) -> String? {
        let name = "piece-" + UUID().uuidString + ".usdz"
        do { try FileManager.default.copyItem(at: url, to: dir.appendingPathComponent(name)); return name } catch { return nil }
    }
    func fileURL(_ name: String) -> URL { dir.appendingPathComponent(name) }

    // MARK: État du projet

    /// Termine (ou rouvre) un projet. Un projet terminé n'est plus le projet actif.
    func setDone(_ done: Bool, projectID: UUID) {
        guard let l = locate(projectID) else { return }
        clients[l.c].projects[l.p].completedAt = done ? .now : nil
        if done && activeProjectID == projectID { activeProjectID = nil }
    }

    var ongoingProjects: [(client: Client, project: Project)] { allProjects.filter { !$0.project.isDone } }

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
        if let f = m.roomFile { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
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
                return "\(m.name) : aire \(Fmt.A(m.area)), périmètre \(Fmt.L(m.perimeter))"
            }
            var t = "\(m.name)\(m.material.isEmpty ? "" : " (\(m.material))") : aire \(Fmt.A(m.area)), prof./haut. \(Fmt.S(m.depth)), volume \(Fmt.V(m.volume))"
            if m.order != m.volume { t += ", commande \(Fmt.V(m.order))" }
            if m.tonnes > 0 { t += ", ≈ \(Fmt.num(m.tonnes, 1)) t" }
            return t
        }
        lines.append("TOTAL : \(Fmt.V(p.totalVolume)), commande \(Fmt.V(p.totalOrder))"
                     + (p.totalTonnes > 0 ? ", ≈ \(Fmt.num(p.totalTonnes, 1)) t" : ""))
        if !(p.loads ?? []).isEmpty {
            lines.append("")
            lines.append("BILAN DE MATÉRIEL")
            let byMat = Dictionary(grouping: p.loads ?? [], by: \.material)
            for (mat, ls) in byMat.sorted(by: { $0.key < $1.key }) {
                lines.append("\(mat) : \(Fmt.num(ls.reduce(0) { $0 + $1.tonnes }, 1)) t (\(ls.count) entrée\(ls.count > 1 ? "s" : ""))")
            }
            lines.append("TOTAL : \(Fmt.num(p.loadsTonnes, 1)) t")
        }
        return lines.joined(separator: "\n")
    }
}


/// Contenu d'un fichier .metre échangé entre appareils (sans cloud).
struct ProjectPackage: Codable {
    var version = 1
    var exportedBy: String
    var exportedAt = Date()
    var client: Client           // le client, avec un seul projet
    var files: [String: Data]    // photos, plans importés (« plans/… »), modèles 3D
}
