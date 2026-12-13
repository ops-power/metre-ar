import SwiftUI
import PhotosUI

/// Rangée du projet : nombre de photos par étape et aperçu.
struct ProjectPhotosRow: View {
    @ObservedObject var store: ClientStore
    let project: Project

    var body: some View {
        let all = project.photos ?? []
        VStack(alignment: .leading, spacing: 6) {
            Text(PhotoStage.allCases.map { "\($0.rawValue) \(project.photos($0).count)" }.joined(separator: " · "))
                .font(.subheadline)
            if all.isEmpty {
                Text("Aucune photo. Ajoutez les photos avant, en cours et terminé.").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 4) {
                    ForEach(all.suffix(5)) { ph in
                        Thumb(url: store.photoURL(ph)).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Vignette chargée sans garder l'image complète en mémoire.
struct Thumb: View {
    let url: URL
    var body: some View {
        if let img = UIImage(contentsOfFile: url.path)?.preparingThumbnail(of: CGSize(width: 220, height: 220)) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            Color(.secondarySystemBackground)
        }
    }
}

/// Toutes les photos d'un projet, par étape, avec ajout par l'appareil photo ou la photothèque.
struct ProjectPhotosView: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    @State private var stage: PhotoStage
    @State private var picks: [PhotosPickerItem] = []
    @State private var camera = false
    @State private var viewing: ProjectPhoto?
    @State private var busy = false

    init(store: ClientStore, projectID: UUID, stage: PhotoStage = .progress) {
        _store = ObservedObject(wrappedValue: store)
        self.projectID = projectID
        _stage = State(initialValue: stage)
    }

    var body: some View {
        let project = store.project(projectID)?.project
        let photos = project?.photos(stage) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Étape", selection: $stage) {
                    ForEach(PhotoStage.allCases) { st in
                        Text("\(st.rawValue) (\(project?.photos(st).count ?? 0))").tag(st)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    Button { camera = true } label: {
                        Label("Prendre une photo", systemImage: "camera.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
                    PhotosPicker(selection: $picks, maxSelectionCount: 30, matching: .images) {
                        Label("Photothèque", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                if busy { ProgressView("Ajout des photos…") }

                if photos.isEmpty {
                    Text("Aucune photo « \(stage.rawValue) » pour l'instant.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 30)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 6)], spacing: 6) {
                        ForEach(photos.reversed()) { ph in
                            Button { viewing = ph } label: {
                                Thumb(url: store.photoURL(ph))
                                    .frame(minWidth: 0, maxWidth: .infinity).frame(height: 110)
                                    .clipped()
                                    .overlay(alignment: .bottomLeading) {
                                        Text(ph.date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.caption2).padding(3)
                                            .background(.black.opacity(0.55)).foregroundStyle(.white)
                                    }
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle("Photos du projet")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { store.addPhoto($0, stage: stage, to: projectID) }.ignoresSafeArea()
        }
        .sheet(item: $viewing) { PhotoViewer(store: store, projectID: projectID, photo: $0) }
        .onChange(of: picks) {
            guard !picks.isEmpty else { return }
            let items = picks, st = stage
            picks = []
            busy = true
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        store.addPhoto(img, stage: st, to: projectID)
                    }
                }
                busy = false
            }
        }
    }
}

/// Une photo en grand : zoom, partage, changement d'étape, suppression.
struct PhotoViewer: View {
    @ObservedObject var store: ClientStore
    let projectID: UUID
    let photo: ProjectPhoto
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let url = store.photoURL(photo)
        NavigationStack {
            Group {
                if let img = UIImage(contentsOfFile: url.path) { ZoomImage(image: img) } else { Text("Photo introuvable.") }
            }
            .navigationTitle("\(photo.stage.rawValue) · \(photo.date.formatted(date: .abbreviated, time: .shortened))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    ShareLink(item: url) { Label("Partager", systemImage: "square.and.arrow.up") }
                    Menu {
                        ForEach(PhotoStage.allCases.filter { $0 != photo.stage }) { st in
                            Button { store.move(photo: photo, to: st, in: projectID); dismiss() } label: {
                                Label("Déplacer vers « \(st.rawValue) »", systemImage: st.icon)
                            }
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .confirmationDialog("Supprimer cette photo ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) { store.delete(photo: photo, in: projectID); dismiss() }
            }
        }
    }
}

/// Appareil photo du système.
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
