import SwiftData
import SwiftUI

@main
struct ReleaseGlassApp: App {
    private let environment: AppEnvironment

    init() {
        do {
            let container = try Persistence.makeContainer()
            environment = AppEnvironment(container: container)
        } catch {
            fatalError("Could not open the local store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            MainContentView()
                .environment(environment)
                .environment(environment.syncEngine)
                .task {
                    environment.backgroundScheduler.start()
                }
        }
        .modelContainer(environment.container)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Follow Artist…") {
                    NotificationCenter.default.post(name: .openArtistSearch, object: nil)
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
        }
    }
}
