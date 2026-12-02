import SwiftUI

struct RootView: View {
    @Bindable var store: MailStore
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.colorScheme) private var scheme
    @AppStorage("sidebarHidden") private var sidebarHidden = false
    @AppStorage("listWidth3") private var listWidth: Double = 400

    private var accent: Color { Theme.accent(store.settings.accentHex) }

    var body: some View {
        ZStack {
            switch store.settings.windowBackground {
            case .solid:
                Theme.chrome.ignoresSafeArea()
            case .dither:
                Theme.chrome.ignoresSafeArea()
                DitherBackground(accentHex: store.settings.accentHex, animate: store.settings.animateBackground).ignoresSafeArea()
            case .glass, .clear:
                VisualEffectBackground(mode: store.settings.windowBackground).ignoresSafeArea()
                // A wash of the chrome colour keeps sidebar text readable over busy wallpapers.
                Theme.chrome.opacity(store.settings.windowBackground == .glass ? 0.55 : 0.3).ignoresSafeArea()
            }
            VStack(spacing: 0) {
                MainToolbar(store: store, sidebarHidden: $sidebarHidden)
                HStack(spacing: Theme.gap) {
                    if !sidebarHidden {
                        SidebarView(store: store)
                            .frame(width: 220)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    if store.subscriptionsOpen {
                        Card { SubscriptionsPage(store: store) }
                            .frame(maxWidth: .infinity)
                            .transition(.opacity)
                    } else {
                        Card { ThreadListView(store: store) }
                            .frame(width: listWidth)
                            .overlay(alignment: .trailing) { resizeHandle }
                        detail
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.leading, sidebarHidden ? Theme.gap : 0)
                .padding([.trailing, .bottom], Theme.gap)
            }
            .overlay(alignment: .top) {
                if let t = store.toast {
                    ToastView(toast: t) { store.performUndo() }
                        .padding(.top, 14)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.3), value: store.toast)

            if store.searchPresented {
                ZStack(alignment: .top) {
                    Color.black.opacity(scheme == .dark ? 0.4 : 0.14).ignoresSafeArea().onTapGesture { store.searchPresented = false }
                    // Opens over the toolbar's search field, as if the field expanded.
                    SearchPalette(store: store, openSettings: { openSettings() }).padding(.top, 8)
                }
            }
        }
        .ignoresSafeArea()
        .background(WindowConfigurator())
        .environment(\.accent, accent)
        .environment(\.onAccent, Theme.onAccent(store.settings.accentHex))
        .environment(\.accentFill, Theme.accentFill(store.settings.accentHex))
        .environment(\.accentText, Theme.accentText(store.settings.accentHex))
        .environment(\.accentDeep, Theme.accentDeep(store.settings.accentHex))
        .tint(accent)
        .sheet(item: $store.pendingApproval) { p in SendApprovalView(store: store, approval: p) }
        .onAppear { store.openCompose = { id in openWindow(id: "compose", value: id) } }
    }

    private var resizeHandle: some View {
        Color.clear.frame(width: 8).contentShape(Rectangle())
            .offset(x: Theme.gap / 2 + 4)
            .onHover { if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .gesture(DragGesture().onChanged { v in listWidth = min(520, max(320, listWidth + v.translation.width)) })
    }

    @ViewBuilder private var detail: some View {
        if let t = store.focusedThread ?? (store.selection.count == 1 ? store.selectedThreads.first : nil) {
            ConversationView(thread: t, store: store).id(t.id)
        } else {
            Card {
                Group {
                    if store.selection.count > 1 {
                        let ts = store.selectedThreads
                        VStack(spacing: 14) {
                            Image(systemName: "square.stack.3d.up").font(.system(size: 34, weight: .light)).foregroundStyle(Theme.faint)
                            Text("\(ts.count) conversations selected").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            HStack {
                                Button("Archive") { Task { await store.archive(ts) } }
                                Button("Trash") { Task { await store.trash(ts) } }
                                Button(ts.contains(where: \.unread) ? "Mark Read" : "Mark Unread") { Task { await store.toggleRead(ts) } }
                                Menu("Snooze") { SnoozeMenu { store.snooze(ts, until: $0) } }.fixedSize()
                            }
                        }
                    } else {
                        EmptyStateView(title: "No conversation selected", systemImage: "tray", message: "Pick an email on the left, or press ↓ to open the newest.")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// The bar across the top of the window: window buttons, sidebar / compose / previous / next,
/// the search field and the sync status. It sits on the window chrome under the transparent titlebar.
struct MainToolbar: View {
    var store: MailStore
    @Binding var sidebarHidden: Bool
    @State private var showSyncing = false

    var body: some View {
        HStack(spacing: 8) {
            Color.clear.frame(width: 70)   // traffic lights
            button("sidebar.left", help: sidebarHidden ? "Show sidebar (⌃⌘S)" : "Hide sidebar (⌃⌘S)") { withAnimation(.snappy) { sidebarHidden.toggle() } }
            button("square.and.pencil", help: "New message (⌘N)") { store.compose() }
            button("chevron.up", help: "Previous conversation (↑)", disabled: store.threads.isEmpty) { store.moveSelection(-1) }
            button("chevron.down", help: "Next conversation (↓)", disabled: store.threads.isEmpty) { store.moveSelection(1) }
            Spacer(minLength: 12)
            Button { store.searchPresented = true } label: { ToolbarSearchField() }
                .buttonStyle(.plain)
            .accessibilityLabel("Search mail, or run a command")
            Spacer(minLength: 12)
            status.frame(width: 190, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .frame(height: Theme.toolbarHeight)
        // Long syncs only: quick checks finish well under a second and shouldn't flicker the status.
        .task(id: store.syncing.isEmpty) {
            if store.syncing.isEmpty { showSyncing = false; return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled && !store.syncing.isEmpty { showSyncing = true }
        }
    }

    private func button(_ icon: String, help: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { ToolbarIcon(systemImage: icon) }
            .buttonStyle(.plain).help(help).disabled(disabled).opacity(disabled ? 0.45 : 1)
            .accessibilityLabel(CircleIconButton.spokenLabel(help))
    }

    private var status: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let s = statusInfo(at: ctx.date)
            HStack(spacing: 7) {
                Circle().fill(s.color).frame(width: 6, height: 6)
                    .background(Circle().fill(s.color.opacity(0.2)).frame(width: 12, height: 12))
                Text(s.text).font(.system(size: 11.5)).foregroundStyle(Theme.chromeFaint).lineLimit(1)
            }
        }
    }

    private func statusInfo(at now: Date) -> (text: String, color: Color) {
        if showSyncing { return ("Syncing…", Theme.chromeFaint) }
        if !store.accountErrors.isEmpty { return ("Can't reach \(store.accountErrors.count == 1 ? "server" : "servers")", .orange) }
        if store.accounts.isEmpty { return ("No accounts", Theme.chromeFaint) }
        guard let last = store.lastSynced else { return (store.syncing.isEmpty ? "Not synced yet" : "Syncing…", Theme.chromeFaint) }
        let mins = Int(now.timeIntervalSince(last) / 60)
        let green = Color(hex: "#34C759")
        return (mins < 1 ? "Up to date" : mins < 60 ? "Updated \(mins) min ago" : "Updated \(last.formatted(date: .omitted, time: .shortened))", green)
    }
}

/// The toolbar's search field: a raised field (white in light mode, lifted charcoal in dark) so it
/// reads clearly over the chrome and the Dither background.
private struct ToolbarSearchField: View {
    @Environment(\.colorScheme) private var scheme
    @State private var hover = false
    var body: some View {
        let dark = scheme == .dark
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(hover ? Theme.ink2 : Theme.muted)
            Text("Search mail, or run a command").font(.system(size: 13))
                .foregroundStyle(hover ? Theme.ink2 : Theme.muted).lineLimit(1)
            Spacer(minLength: 8)
            Kbd(text: "⌘K")
        }
        .padding(.leading, 13).padding(.trailing, 7)
        .frame(width: 440, height: 32)
        .background {
            Capsule().fill(dark ? Color(hex: hover ? "#1D1D22" : "#17171A") : Color.white.opacity(hover ? 1 : 0.92))
        }
        .overlay(Capsule().strokeBorder(dark ? Color.white.opacity(hover ? 0.14 : 0.1) : Color.black.opacity(hover ? 0.1 : 0.07), lineWidth: 0.5))
        // A faint top highlight in dark mode; a soft drop shadow in light mode.
        .overlay(alignment: .top) { if dark { Capsule().fill(Color.white.opacity(0.06)).frame(height: 1).padding(.horizontal, 16) } }
        .shadow(color: .black.opacity(dark ? 0.45 : 0.06), radius: dark ? 3 : 2, y: 1)
        .contentShape(Capsule())
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

private struct ToolbarIcon: View {
    var systemImage: String
    @State private var hover = false
    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(hover ? Theme.chromeInk : Theme.chromeMuted)
            .frame(width: 30, height: 30)
            .background(hover ? Theme.chromeFieldHi : Theme.chromeField, in: Circle())
            .overlay(Circle().strokeBorder(Theme.edge))
            .contentShape(Circle())
            .onHover { hover = $0 }
    }
}

/// Shown when an AI app (via MCP) asks to send a draft.
struct SendApprovalView: View {
    var store: MailStore
    var approval: PendingSendApproval

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("\(approval.app) wants to send an email", systemImage: "sparkles").font(.headline)
            Grid(alignment: .leading, verticalSpacing: 6) {
                GridRow { Text("From").foregroundStyle(.secondary); Text(approval.draft.fromEmail) }
                GridRow { Text("To").foregroundStyle(.secondary); Text(approval.draft.to) }
                if !approval.draft.cc.isEmpty { GridRow { Text("Cc").foregroundStyle(.secondary); Text(approval.draft.cc) } }
                GridRow { Text("Subject").foregroundStyle(.secondary); Text(approval.draft.subject) }
            }
            ScrollView { Text(approval.draft.plain).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                .frame(height: 180).padding(8).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("Trust these recipients for this session") { store.approvePendingSend(trustRecipients: true, edit: false) }
                Spacer()
                Button("Don't Send") { store.rejectPendingSend() }.keyboardShortcut(.cancelAction)
                Button("Edit in Inkwell") { store.approvePendingSend(trustRecipients: false, edit: true) }
                Button("Send") { store.approvePendingSend(trustRecipients: false, edit: false) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}
