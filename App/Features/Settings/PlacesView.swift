import HueKit
import SwiftUI

/// Home plus bridges at other places (an office …). Hoku talks to whichever is
/// reachable; at another place it is the menu bar only.
struct PlacesView: View {
    @Environment(AppModel.self) private var model
    @Environment(HueStore.self) private var store
    let pop: () -> Void

    @State private var isAdding = false
    @State private var pendingRemoval: BridgeCredentials?
    @State private var renamingID: String?
    @State private var draftName = ""
    @FocusState private var nameFieldFocused: Bool

    var body: some View {
        VStack(spacing: 10) {
            PageHeader(title: String(localized: "Orte"), onBack: pop) { EmptyView() }

            PageScroll(maxHeight: 440) {
                VStack(spacing: 7) {
                    Text("Hoku nimmt automatisch die Bridge in deinem Netzwerk. Siri, Tastenkürzel und „Licht aus, wenn ich gehe“ gelten nur zu Hause.")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    SectionTitle(text: String(localized: "Zuhause"))
                    placeRow(
                        name: homeName,
                        isCurrent: model.isAtHome && store.connection == .live,
                        systemImage: "house.fill"
                    )

                    if !model.extraBridges.isEmpty {
                        SectionTitle(text: String(localized: "Weitere Orte"))
                        ForEach(model.extraBridges, id: \.bridgeID) { bridge in
                            placeRow(
                                name: bridge.placeName ?? String(localized: "Hue Bridge"),
                                isCurrent: model.currentPlace?.isSameBridge(as: bridge) == true && store.connection == .live,
                                systemImage: "building.2.fill",
                                renaming: renamingID == bridge.bridgeID ? bridge : nil,
                                onRename: { startRenaming(bridge) },
                                onRemove: { pendingRemoval = bridge }
                            )
                        }
                    }

                    if isAdding {
                        adding
                    } else {
                        Button {
                            isAdding = true
                            Task { await model.search() }
                        } label: {
                            Label("Weitere Bridge hinzufügen", systemImage: "plus")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(CardBackground())
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
            }
        }
        .animation(Theme.spring, value: isAdding)
        .animation(Theme.spring, value: model.extraBridges)
        .onDisappear { model.cancelPairing() }
        .confirmationDialog("Ort entfernen?", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        )) {
            Button("Entfernen", role: .destructive) {
                if let pendingRemoval { model.removeExtra(pendingRemoval) }
            }
        } message: {
            Text("Hoku vergisst den Schlüssel dieser Bridge. Dein Zuhause bleibt, wie es ist.")
        }
    }

    private func startRenaming(_ bridge: BridgeCredentials) {
        if let open = model.extraBridges.first(where: { $0.bridgeID == renamingID }) { finishRenaming(open) }
        draftName = bridge.label ?? ""
        renamingID = bridge.bridgeID
        nameFieldFocused = true
    }

    private func finishRenaming(_ bridge: BridgeCredentials) {
        guard renamingID == bridge.bridgeID else { return }
        model.renameExtra(bridge, to: draftName)
        renamingID = nil
    }

    private var homeName: String {
        let home = model.isAtHome ? store.credentials : CredentialStore.load()
        return home?.name ?? String(localized: "Hue Bridge")
    }

    /// Bridges on this network that Hoku doesn't know yet.
    private var newBridges: [DiscoveredBridge] {
        let known = Set(([CredentialStore.load()].compactMap { $0 } + model.extraBridges).map { $0.bridgeID.lowercased() })
        return model.discovered.filter { !known.contains($0.id) }
    }

    @ViewBuilder
    private var adding: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let bridge = model.pairingBridge {
                Label("Drück die runde Taste auf „\(bridge.name)“", systemImage: "hand.tap.fill")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                Text("Hoku wartet noch \(model.pairingSecondsLeft) Sekunden")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Button("Abbrechen") { model.cancelPairing() }
                    .glassButton()
                    .controlSize(.small)
            } else if model.isSearching {
                Label("Suche Bridges in diesem Netzwerk …", systemImage: "magnifyingglass")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
            } else if newBridges.isEmpty {
                Text(model.isLocalNetworkDenied
                    ? String(localized: "Hoku darf nicht ins lokale Netzwerk: Systemeinstellungen → Datenschutz & Sicherheit → Lokales Netzwerk.")
                    : String(localized: "Hier ist keine neue Bridge. Bist du im Netzwerk der anderen Bridge?"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Erneut suchen") { Task { await model.search() } }
                        .glassButton()
                    Button("Fertig") { isAdding = false }
                        .glassButton()
                }
                .controlSize(.small)
            } else {
                ForEach(newBridges) { bridge in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(bridge.name).font(.system(size: 12.5, weight: .medium, design: .rounded))
                            Text(bridge.host).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Koppeln") { model.pairExtra(with: bridge) }
                            .prominentGlassButton()
                            .controlSize(.small)
                    }
                }
                Button("Abbrechen") { isAdding = false }
                    .glassButton()
                    .controlSize(.small)
            }
            if let error = model.onboardingError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.orange)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(CardBackground())
        .onChange(of: model.extraBridges.count) { isAdding = false }
    }

    private func placeRow(
        name: String,
        isCurrent: Bool,
        systemImage: String,
        renaming: BridgeCredentials? = nil,
        onRename: (() -> Void)? = nil,
        onRemove: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: 9) {
            Image(systemName: systemImage)
                .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                if let renaming {
                    TextField(text: $draftName, prompt: Text(renaming.name ?? String(localized: "z. B. Büro"))) {
                        Text("Name des Orts")
                    }
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .focused($nameFieldFocused)
                    .onSubmit { finishRenaming(renaming) }
                    .onExitCommand { renamingID = nil }
                    .onChange(of: nameFieldFocused) { _, focused in
                        if !focused { finishRenaming(renaming) }
                    }
                } else {
                    Text(name).font(.system(size: 12.5, weight: .medium, design: .rounded))
                }
                Text(isCurrent ? String(localized: "Verbunden") : String(localized: "Nicht verbunden"))
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let onRename, renaming == nil {
                Button(action: onRename) {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .help("Umbenennen")
                .accessibilityLabel(Text("\(name) umbenennen"))
            }
            if let onRemove {
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help("Ort entfernen")
                .accessibilityLabel(Text("\(name) entfernen"))
            }
        }
        .padding(12)
        .background(CardBackground())
    }
}
