import SwiftUI

@main
struct MetreARApp: App {
    @StateObject private var store = ClientStore()

    var body: some Scene {
        WindowGroup {
            // L'app s'ouvre sur les dossiers clients : aucune caméra ni capteur actif
            ClientsView(store: store)
        }
    }
}
