import SwiftUI

@main
struct MetreARApp: App {
    @StateObject private var store = ClientStore()

    var body: some Scene {
        WindowGroup {
            // L'app s'ouvre sur les projets : aucune caméra ni capteur actif
            ProjectsHome(store: store)
        }
    }
}
