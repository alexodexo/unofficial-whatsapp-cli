// Mac app: decides which chats the `wa` command may read. All rules live in `wa`, this is only the window.
import SwiftUI

// MARK: - Texts

let german = Locale.preferredLanguages.first?.hasPrefix("de") ?? false
func t(_ en: String, _ de: String) -> String { german ? de : en }

// MARK: - Data

struct Chat: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let group: Bool
    let last: String
    var shared: Bool
    var write: Bool
    let reason: String
    let word: String
}

struct Sharing: Codable {
    var mode = "selected"
    var share_words: [String] = []
    var block_words: [String] = []
    var chats: [Chat] = []
}

struct Setup: Codable {
    var installed = true
    var linked = true
    var syncing = true
    var skill = true
}

struct Picture: Codable { let path: String }

struct CLIError: LocalizedError {
    let errorDescription: String?
}

enum CLI {
    static func run<T: Decodable & Sendable>(_ action: String, input: Data? = nil) async throws -> T {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["python3", Bundle.main.resourcePath! + "/wa", "app", action]
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = (environment["PATH"] ?? "/usr/bin:/bin") + ":/opt/homebrew/bin:/usr/local/bin"
            environment["PYTHONUTF8"] = "1"
            process.environment = environment
            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr
            try process.run()
            if let input { stdin.fileHandleForWriting.write(input) }
            try? stdin.fileHandleForWriting.close()
            let output = stdout.fileHandleForReading.readDataToEndOfFile()
            let message = stderr.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let text = String(decoding: message, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw CLIError(errorDescription: text.isEmpty ? "wa failed." : text)
            }
            return try JSONDecoder().decode(T.self, from: output)
        }.value
    }
}

@MainActor
final class Model: ObservableObject {
    @Published var sharing = Sharing()
    @Published var setup = Setup()
    @Published var loaded = false
    @Published var busy = false
    @Published var error: String?
    private var pending = 0
    private var lastChange: Task<Void, Never>?

    func refresh() async {
        do {
            setup = try await CLI.run("status")
            guard setup.installed, setup.linked, pending == 0 else { return }
            let fresh: Sharing = try await CLI.run("state")
            if pending == 0 { withAnimation { sharing = fresh } }
            loaded = true
        } catch { self.error = error.localizedDescription }
    }

    func change(_ values: [String: Any]) {
        pending += 1
        let previous = lastChange
        lastChange = Task {
            await previous?.value  // one after the other, so that no change overwrites another
            do {
                let fresh: Sharing = try await CLI.run("change", input: JSONSerialization.data(withJSONObject: values))
                pending -= 1
                if pending == 0 { withAnimation { sharing = fresh } }
            } catch {
                pending -= 1
                self.error = error.localizedDescription
                await refresh()
            }
        }
    }

    func move(_ id: String, shared: Bool) {
        guard let i = sharing.chats.firstIndex(where: { $0.id == id }), sharing.chats[i].shared != shared else { return }
        withAnimation(.snappy) {
            sharing.chats[i].shared = shared
            sharing.chats[i].write = false
        }
        change(["op": "move", "id": id, "shared": shared])
    }

    func setWrite(_ id: String, _ write: Bool) {
        guard let i = sharing.chats.firstIndex(where: { $0.id == id }) else { return }
        sharing.chats[i].write = write
        change(["op": "write", "id": id, "write": write])
    }

    func setWords(share: [String]? = nil, block: [String]? = nil) {
        change(["op": "words", "share_words": share ?? sharing.share_words, "block_words": block ?? sharing.block_words])
    }

    func perform(_ action: String) {
        busy = true
        Task {
            do { setup = try await CLI.run(action) } catch { self.error = error.localizedDescription }
            busy = false
            await refresh()
        }
    }
}

/// Loads profile pictures for the rows on screen, at most three at a time.
@MainActor
final class Pictures: ObservableObject {
    @Published private(set) var images: [String: NSImage] = [:]
    private var asked: Set<String> = []
    private var lanes: [Task<Void, Never>?] = [nil, nil, nil]
    private var next = 0

    func load(_ id: String) {
        guard asked.insert(id).inserted else { return }
        let previous = lanes[next]
        lanes[next] = Task {
            await previous?.value
            guard let input = try? JSONSerialization.data(withJSONObject: ["id": id]),
                  let picture: Picture = try? await CLI.run("avatar", input: input), !picture.path.isEmpty else { return }
            images[id] = NSImage(contentsOfFile: picture.path)
        }
        next = (next + 1) % lanes.count
    }
}

// MARK: - Window

struct ContentView: View {
    @StateObject private var model = Model()
    @StateObject private var pictures = Pictures()
    @State private var search = ""
    @State private var confirmAll = false

    var body: some View {
        Group {
            if Bundle.main.bundlePath.contains("/AppTranslocation/") {
                // macOS runs a downloaded app from a temporary place until it is moved. Links to it would break.
                VStack(spacing: 10) {
                    Image(systemName: "folder").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text(t("Move the app to Applications", "Zieh die App in den Ordner Programme")).font(.title2.bold())
                    Text(t("Then open it again from there.", "Öffne sie danach von dort."))
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !model.setup.installed || !model.setup.linked {
                SetupView(model: model)
            } else if !model.loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                main
            }
        }
        .environmentObject(pictures)
        .frame(minWidth: 760, minHeight: 480)
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .alert(t("Something went wrong", "Das hat nicht geklappt"), isPresented: .init(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") {}
        } message: { Text(model.error ?? "") }
        .confirmationDialog(t("Share all chats?", "Alle Chats freigeben?"), isPresented: $confirmAll) {
            Button(t("Share all", "Alle freigeben")) { model.change(["op": "mode", "mode": "all"]) }
        } message: {
            Text(t("Claude can then read every chat, including new and private ones, except those you block.",
                   "Claude kann dann jeden Chat lesen, auch neue und private, außer denen, die du sperrst."))
        }
    }

    private var main: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                Picker("", selection: .init(get: { model.sharing.mode }, set: { mode in
                    if mode == "all" { confirmAll = true } else { model.change(["op": "mode", "mode": mode]) }
                })) {
                    Text(t("Only selected chats", "Nur ausgewählte")).tag("selected")
                    Text(t("All except blocked", "Alle außer gesperrte")).tag("all")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(t("Search chats", "Chats suchen"), text: $search).textFieldStyle(.plain)
                }
                .padding(.horizontal, 10).padding(.vertical, 6).frame(width: 230)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
            }
            HStack(spacing: 14) {
                Column(model: model, shared: false, search: search)
                Column(model: model, shared: true, search: search)
            }
            StatusBar(model: model)
        }
        .padding(16)
    }
}

struct Column: View {
    @ObservedObject var model: Model
    let shared: Bool
    let search: String
    @State private var targeted = false

    private var color: Color { shared ? .green : .secondary }
    private var chats: [Chat] {
        model.sharing.chats.filter { $0.shared == shared && (search.isEmpty || $0.name.localizedStandardContains(search)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: shared ? "checkmark.circle.fill" : "lock.fill").foregroundStyle(color)
                Text(shared ? t("Shared", "Freigegeben") : t("Not shared", "Nicht freigegeben")).font(.headline)
                Spacer()
                Text("\(chats.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)

            WordRow(label: shared ? t("Always share names with", "Automatisch freigeben bei") : t("Always block names with", "Immer sperren bei"),
                    words: shared ? model.sharing.share_words : model.sharing.block_words, color: shared ? .green : .red) {
                if shared { model.setWords(share: $0) } else { model.setWords(block: $0) }
            }
            .padding(.horizontal, 14).padding(.bottom, 10)
            Divider()

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(chats) { chat in
                        ChatRow(chat: chat, setWrite: { model.setWrite(chat.id, $0) }, move: { model.move(chat.id, shared: !shared) })
                            .draggable(chat.id) { Text(chat.name).padding(8) }
                    }
                }
                .padding(6)
            }
            .overlay {
                if chats.isEmpty {
                    Text(search.isEmpty ? (shared ? t("Drag chats here to share them", "Zieh Chats hierher, um sie freizugeben") : t("Everything is shared", "Alles ist freigegeben"))
                                        : t("No match", "Kein Treffer")).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(targeted ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: targeted ? 2 : 1) }
        .dropDestination(for: String.self) { ids, _ in
            ids.forEach { model.move($0, shared: shared) }
            return true
        } isTargeted: { targeted = $0 }
    }
}

struct ChatRow: View {
    let chat: Chat
    let setWrite: (Bool) -> Void
    let move: () -> Void
    @EnvironmentObject private var pictures: Pictures
    @State private var hovering = false

    private var title: String { chat.name.hasSuffix("@g.us") ? t("Unnamed group", "Gruppe ohne Namen") : chat.name.components(separatedBy: "@s.whatsapp").first! }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let image = pictures.images[chat.id] {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: chat.group ? "person.2.fill" : "person.fill").font(.system(size: 13)).foregroundStyle(.secondary)
                }
            }
            .frame(width: 32, height: 32).background(.quaternary.opacity(0.7)).clipShape(.circle)
            .onAppear { pictures.load(chat.id) }
            .accessibilityHidden(true)
            Text(title).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if !chat.word.isEmpty {
                Text(chat.word).font(.caption).foregroundStyle(chat.shared ? .green : .red)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background((chat.shared ? Color.green : .red).opacity(0.14), in: .capsule)
            }
            if chat.shared {
                Menu {
                    Button(t("Read only", "Nur lesen")) { setWrite(false) }
                    Button(t("Read and write", "Lesen und schreiben")) { setWrite(true) }
                } label: {
                    Text(chat.write ? t("Read + write", "Lesen + schreiben") : t("Read", "Lesen"))
                }
                .menuStyle(.borderlessButton).fixedSize().font(.callout).tint(chat.write ? .orange : .secondary)
                .help(t("What Claude may do in this chat", "Was Claude in diesem Chat darf"))
            }
            Button(action: move) {
                Image(systemName: chat.shared ? "minus.circle.fill" : "plus.circle.fill").font(.system(size: 17))
                    .foregroundStyle(chat.shared ? Color.secondary : .green)
            }
            .buttonStyle(.plain).opacity(hovering ? 1 : 0.35)
            .help(chat.shared ? t("Stop sharing", "Nicht mehr freigeben") : t("Share", "Freigeben"))
            .accessibilityLabel((chat.shared ? t("Stop sharing ", "Nicht mehr freigeben: ") : t("Share ", "Freigeben: ")) + title)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(hovering ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: move)
    }
}

struct WordRow: View {
    let label: String
    let words: [String]
    let color: Color
    let save: ([String]) -> Void
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(words, id: \.self) { word in
                        HStack(spacing: 4) {
                            Text(word)
                            Button { save(words.filter { $0 != word }) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)) }
                                .buttonStyle(.plain).accessibilityLabel(t("Remove ", "Entfernen: ") + word)
                        }
                        .font(.callout).foregroundStyle(color)
                        .padding(.horizontal, 9).frame(height: 24).background(color.opacity(0.14), in: .capsule)
                    }
                    TextField(t("+ Add word", "+ Wort"), text: $draft)
                        .textFieldStyle(.plain).font(.callout).frame(width: 110)
                        .padding(.horizontal, 9).frame(height: 24).background(.quaternary.opacity(0.6), in: .capsule)
                        .onSubmit {
                            let word = draft.trimmingCharacters(in: .whitespaces)
                            guard word.count >= 2, !words.contains(where: { $0.caseInsensitiveCompare(word) == .orderedSame }) else { return }
                            save(words + [word])
                            draft = ""
                        }
                }
            }
        }
    }
}

struct StatusBar: View {
    @ObservedObject var model: Model

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle().fill(model.setup.syncing ? .green : .orange).frame(width: 8, height: 8)
                Text(model.setup.syncing ? t("New messages arrive automatically", "Neue Nachrichten kommen automatisch an") : t("Sync is not running", "Abgleich läuft nicht"))
                if !model.setup.syncing {
                    Button(t("Start", "Starten")) { model.perform("start-sync") }.controlSize(.small).disabled(model.busy)
                }
            }
            Spacer()
            if model.setup.skill {
                Label(t("Connected to Claude Code", "Mit Claude Code verbunden"), systemImage: "checkmark")
            } else {
                Button(t("Connect to Claude Code", "Mit Claude Code verbinden")) { model.perform("install-skill") }.controlSize(.small).disabled(model.busy)
            }
        }
        .font(.callout).foregroundStyle(.secondary)
    }
}

struct SetupView: View {
    @ObservedObject var model: Model
    private let install = "brew install openclaw/tap/wacli"

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: model.setup.installed ? "qrcode" : "shippingbox").font(.system(size: 44)).foregroundStyle(.secondary)
            if model.setup.installed {
                Text(t("Link your phone", "Handy koppeln")).font(.title2.bold())
                Text(t("Terminal opens and shows a QR code. On your phone: WhatsApp → Settings → Linked devices → Link a device.",
                       "Es öffnet sich ein Terminal mit einem QR-Code. Am Handy: WhatsApp → Einstellungen → Verknüpfte Geräte → Gerät hinzufügen."))
                Button(t("Show QR code", "QR-Code zeigen")) { openTerminal() }.buttonStyle(.borderedProminent).controlSize(.large)
            } else {
                Text(t("One thing is missing", "Ein Baustein fehlt")).font(.title2.bold())
                Text(t("wacli connects to WhatsApp. Install it with Homebrew:", "wacli stellt die Verbindung zu WhatsApp her. Installiere es mit Homebrew:"))
                Text(install).font(.body.monospaced()).textSelection(.enabled).padding(10).background(.quaternary, in: .rect(cornerRadius: 8))
                Button(t("Copy command", "Befehl kopieren")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(install, forType: .string)
                }
            }
        }
        .multilineTextAlignment(.center).frame(maxWidth: 420).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openTerminal() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("link-whatsapp.command")
        do {
            try "#!/bin/zsh -l\nexport PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"\nwacli auth\n".write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
            NSWorkspace.shared.open(file)
        } catch { model.error = error.localizedDescription }
    }
}

@main
struct WhatsAppCLIApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate
    var body: some Scene {
        Window("WhatsApp CLI (unofficial)", id: "main") { ContentView() }.defaultSize(width: 900, height: 660)
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
