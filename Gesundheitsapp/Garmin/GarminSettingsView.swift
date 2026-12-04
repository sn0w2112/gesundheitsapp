import SwiftUI
import HealthCore
#if os(macOS)
import AppKit
#endif

/// Garmin verbinden: API-Key eingeben (landet nur im Schlüsselbund), Verbindung prüfen, Key entfernen.
struct GarminSettingsView: View {
    let viewModel: DashboardViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var keyInput = ""
    @State private var hasKey = KeychainStore.garminAPIKey.hasValue
    @State private var isWorking = false
    @State private var message: (text: String, isError: Bool)?
    @State private var rawFolder: URL?

    private static let tokenPage = URL(string: "https://connect.garmin.com/app/settings/personalApiToken")!

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Garmin verbinden").font(.title2.weight(.semibold))

            Label(hasKey ? "API-Key ist im Schlüsselbund gespeichert." : "Noch kein API-Key gespeichert – das Dashboard zeigt Testdaten.",
                  systemImage: hasKey ? "checkmark.seal.fill" : "key")
                .foregroundStyle(hasKey ? .green : .secondary)

            VStack(alignment: .leading, spacing: 6) {
                Text("So kommst du an den Key:").font(.headline)
                Text("1. In Garmin Connect (Web) den Personal API Key erzeugen und eine Laufzeit wählen (30 Tage bis 1 Jahr).")
                Text("2. Den Key kopieren – Garmin zeigt ihn nur einmal an.")
                Text("3. Hier einfügen und „Speichern und prüfen“ klicken. Der Key wird nur im Schlüsselbund dieses Macs abgelegt.")
                Link("Garmin Connect: Personal API Key öffnen", destination: Self.tokenPage)
            }
            .font(.callout)

            SecureField(hasKey ? "Neuen Key einfügen, um den alten zu ersetzen" : "Personal API Key einfügen", text: $keyInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await saveAndVerify() } }

            HStack {
                Button("Speichern und prüfen") { Task { await saveAndVerify() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isWorking)
                Button("Verbindung prüfen") { Task { await verify() } }
                    .disabled(!hasKey || isWorking)
                Spacer()
                Button("Key entfernen", role: .destructive) { removeKey() }
                    .disabled(!hasKey || isWorking)
            }

            if isWorking { ProgressView().controlSize(.small) }
            if let message {
                Label(message.text, systemImage: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(message.isError ? .orange : .green)
                    .textSelection(.enabled)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Diagnose").font(.headline)
                Text("Garmin veröffentlicht die Antwortformate nicht. Falls eine Kachel leer bleibt, speichert dieser Knopf die Rohantworten der letzten 3 Tage lokal auf dem Mac, damit sich die Auswertung anpassen lässt. Nichts wird hochgeladen.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Rohdaten lokal speichern") { Task { await saveRawResponses() } }
                        .disabled(!hasKey || isWorking)
                    #if os(macOS)
                    if let rawFolder {
                        Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([rawFolder]) }
                    }
                    #endif
                }
            }

            HStack {
                Spacer()
                Button("Fertig") { dismiss() }
            }
        }
        .padding(24)
        .frame(minWidth: 520)
    }

    private func saveAndVerify() async {
        let key = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            try KeychainStore.garminAPIKey.save(key)
            keyInput = ""
            hasKey = true
        } catch {
            message = (error.localizedDescription, true)
            return
        }
        await verify()
    }

    private func verify() async {
        isWorking = true
        defer { isWorking = false }
        let keychain = KeychainStore.garminAPIKey
        do {
            try await GarminClient(apiKey: { try keychain.read() }).verifyAccess()
            message = ("Verbindung zu Garmin steht. Das Dashboard nutzt jetzt Garmin-Daten.", false)
            await viewModel.use(source: DataSourceFactory.makeGarmin())
        } catch {
            message = (error.localizedDescription, true)
        }
    }

    private func removeKey() {
        do {
            try KeychainStore.garminAPIKey.delete()
            hasKey = false
            message = ("Key entfernt. Das Dashboard zeigt wieder Testdaten.", false)
            Task { await viewModel.use(source: TestDataSource()) }
        } catch {
            message = (error.localizedDescription, true)
        }
    }

    private func saveRawResponses() async {
        isWorking = true
        defer { isWorking = false }
        let calendar = Calendar.germanWeek
        let end = Date()
        let start = calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: end)) ?? end
        let responses = await DataSourceFactory.makeGarmin().rawResponses(from: start, to: end)
        do {
            let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let stamp = ISO8601DateFormatter().string(from: end).replacingOccurrences(of: ":", with: "-")
            let folder = base.appendingPathComponent("Garmin-Rohdaten/\(stamp)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var failed: [String] = []
            for (name, result) in responses {
                switch result {
                case .success(let data):
                    try data.write(to: folder.appendingPathComponent("\(name).json"))
                case .failure(let error):
                    failed.append(name)
                    try Data(error.localizedDescription.utf8).write(to: folder.appendingPathComponent("\(name).fehler.txt"))
                }
            }
            rawFolder = folder
            message = (failed.isEmpty
                       ? "Rohdaten gespeichert: \(folder.path)"
                       : "Gespeichert, aber \(failed.count) Abrufe fehlgeschlagen (\(failed.joined(separator: ", "))): \(folder.path)",
                       !failed.isEmpty)
        } catch {
            message = ("Speichern fehlgeschlagen: \(error.localizedDescription)", true)
        }
    }
}
