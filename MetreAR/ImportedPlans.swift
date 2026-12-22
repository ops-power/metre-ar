import SwiftUI
import PDFKit
import PhotosUI
import UniformTypeIdentifiers

/// Section « Plans importés » d'un projet : importer (fichier ou photo), ouvrir, supprimer.
struct ImportedPlansSection: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    @State private var importing = false
    @State private var photo: PhotosPickerItem?
    @State private var message: String?

    var body: some View {
        let plans = store.project(projectID)?.project.plans ?? []
        Section {
            ForEach(plans) { plan in
                NavigationLink { ImportedPlanViewer(store: store, projectID: projectID, plan: plan) } label: {
                    ImportedPlanRow(plan: plan, url: store.url(of: plan))
                }
            }
            .onDelete { idx in for i in idx { store.delete(plan: plans[i], in: projectID) } }

            Button { importing = true } label: {
                Label("Importer un fichier (PDF ou image)", systemImage: "square.and.arrow.down")
            }
            PhotosPicker(selection: $photo, matching: .images) {
                Label("Importer une photo de plan", systemImage: "photo.on.rectangle")
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        } header: { Text("Plans importés") } footer: {
            Text("Plans d'architecte, relevés d'arpenteur, croquis ou photos d'un plan papier. Ils sont copiés dans l'app et rangés dans ce projet.")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls):
                let ok = urls.filter { store.importPlan(from: $0, to: projectID) }.count
                message = ok == urls.count ? "\(ok) plan\(ok > 1 ? "s" : "") importé\(ok > 1 ? "s" : "")."
                    : "\(ok) sur \(urls.count) importé(s). Certains fichiers n'ont pas pu être copiés."
            case .failure:
                message = "Import annulé ou impossible."
            }
        }
        .onChange(of: photo) {
            guard let item = photo else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   store.importPlanImage(data, name: "Photo de plan \(Date.now.formatted(date: .abbreviated, time: .shortened))", to: projectID) {
                    message = "Photo importée."
                } else {
                    message = "Impossible d'importer cette photo."
                }
                photo = nil
            }
        }
    }
}

struct ImportedPlanRow: View {
    let plan: ImportedPlan
    let url: URL

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let img = thumbnail {
                    Image(uiImage: img).resizable().scaledToFill()
                } else {
                    Image(systemName: plan.isPDF ? "doc.richtext" : "photo").font(.title2).foregroundStyle(.secondary)
                }
            }
            .frame(width: 44, height: 56)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text(plan.name).font(.headline).lineLimit(2)
                Text("\(plan.isPDF ? "PDF" : "Image") · importé le \(plan.date.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var thumbnail: UIImage? {
        if plan.isPDF {
            return PDFDocument(url: url)?.page(at: 0)?.thumbnail(of: CGSize(width: 88, height: 112), for: .mediaBox)
        }
        return UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 88, height: 112))
    }
}

/// Affichage plein écran d'un plan importé, avec zoom, partage, renommage et suppression.
struct ImportedPlanViewer: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let plan: ImportedPlan
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let url = store.url(of: plan)
        let current = store.project(projectID)?.project.plans?.first { $0.id == plan.id } ?? plan
        Group {
            if plan.isPDF {
                PDFKitView(url: url)
            } else if let img = UIImage(contentsOfFile: url.path) {
                ZoomImage(image: img)
            } else {
                Text("Fichier introuvable.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                ShareLink(item: url) { Label("Partager", systemImage: "square.and.arrow.up") }
                Menu {
                    Button { newName = current.name; renaming = true } label: { Label("Renommer", systemImage: "pencil") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .alert("Renommer le plan", isPresented: $renaming) {
            TextField("Nom", text: $newName)
            Button("Annuler", role: .cancel) {}
            Button("Enregistrer") {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { store.rename(plan: plan, to: n, in: projectID) }
            }
        }
        .confirmationDialog("Supprimer ce plan importé ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { store.delete(plan: plan, in: projectID); dismiss() }
        }
    }
}

struct PDFKitView: UIViewRepresentable {
    let url: URL
    var version = ""           // change quand le contenu du fichier change (même nom de fichier)

    final class Coordinator { var loaded = "" }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.backgroundColor = .systemGray5
        load(v, context)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {
        if context.coordinator.loaded != "\(url.path)#\(version)" { load(v, context) }
    }
    private func load(_ v: PDFView, _ context: Context) {
        v.document = PDFDocument(url: url)
        v.autoScales = true
        v.minScaleFactor = v.scaleFactorForSizeToFit * 0.8
        v.maxScaleFactor = max(v.scaleFactorForSizeToFit, 0.1) * 8   // zoom jusqu'à 8×, le dessin reste net
        context.coordinator.loaded = "\(url.path)#\(version)"
    }
}

struct ZoomImage: View {
    let image: UIImage
    @State private var scale: CGFloat = 1
    @State private var last: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geo.size.width * scale)
            }
            .gesture(
                MagnifyGesture()
                    .onChanged { scale = min(max(last * $0.magnification, 1), 8) }
                    .onEnded { _ in last = scale }
            )
            .onTapGesture(count: 2) { scale = scale > 1 ? 1 : 2.5; last = scale }
        }
        .background(Color(.systemGray6))
    }
}
