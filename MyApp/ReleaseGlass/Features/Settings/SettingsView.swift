import SwiftUI

/// Provider status and MusicBrainz contact configuration. Open with ⌘, once the app is running.
struct SettingsView: View {
    private enum Status: Equatable {
        case idle
        case working
        case ok(String)
        case failed(String)
    }

    @AppStorage("musicBrainzContact") private var musicBrainzContact = ""
    @State private var status: Status = .idle

    var body: some View {
        Form {
            Section {
                LabeledContent("Catalog Source") {
                    Label("Apple iTunes Search API", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                LabeledContent("Authentication") {
                    Text("None required")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("iTunes Catalog")
            } footer: {
                Text("Provides discographies, exact release dates, and 1000×1000 cover artwork out of the box with no login or API keys.")
            }

            Section {
                TextField("Contact email or URL", text: $musicBrainzContact)
                HStack {
                    Button("Test connections") { Task { await test() } }
                        .disabled(status == .working)
                    statusView
                }
            } header: {
                Text("MusicBrainz")
            } footer: {
                Text("Supplies canonical artist IDs, release types (Album/EP/Single), and early announced release dates. Sent in the User-Agent header as required by MusicBrainz.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 500)
    }

    @ViewBuilder
    private var statusView: some View {
        switch status {
        case .idle:
            EmptyView()
        case .working:
            ProgressView().controlSize(.small)
        case .ok(let message):
            Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }

    /// Tests iTunes Search API first, then MusicBrainz if a contact string is provided.
    private func test() async {
        status = .working
        let itunes = ITunesSearchProvider()

        var report: [String] = []
        do {
            let artists = try await itunes.searchArtists(matching: "Daft Punk")
            report.append("iTunes OK (\(artists.count) results)")
        } catch {
            status = .failed("iTunes: \(error.localizedDescription)")
            return
        }

        let contact = musicBrainzContact.trimmingCharacters(in: .whitespacesAndNewlines)
        if contact.isEmpty {
            report.append("MusicBrainz skipped (add a contact)")
        } else {
            do {
                let match = try await MusicBrainzProvider(contact: contact).resolveArtist(named: "Daft Punk")
                report.append(match == nil ? "MusicBrainz reachable, no match" : "MusicBrainz OK")
            } catch {
                status = .failed("MusicBrainz: \(error.localizedDescription)")
                return
            }
        }
        status = .ok(report.joined(separator: " · "))
    }
}