import SwiftUI

@main
struct OBD2App: App {
    @State private var scanner = OBDScanner()

    var body: some Scene {
        WindowGroup {
            ContentView(scanner: scanner)
        }
    }
}
