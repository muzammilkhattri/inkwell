import SwiftUI

/// Sidebar: sits straight on the window chrome under the toolbar. Mailboxes, accounts (with their
/// folders on demand), unified folders, and a small status footer.
struct SidebarView: View {
    @Bindable var store: MailStore
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText
    @Environment(\.onAccent) private var onAccent
    @Environment(\.colorScheme) private var scheme
    @AppStorage("expandedAccounts") private var expandedRaw = ""
    @AppStorage("sidebarAccountsOpen") private var accountsOpen = true
    @AppStorage("sidebarFoldersOpen") private var foldersOpen = true
    private var expanded: Set<String> { Set(expandedRaw.split(separator: ",").map(String.init)) }
    private func toggle(_ id: UUID) {
        var e = expanded; let k = id.uuidString
        if e.contains(k) { e.remove(k) } else { e.insert(k) }
        withAnimation(.snappy) { expandedRaw = e.sorted().joined(separator: ",") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    navRow(.allInboxes, "tray", "All inboxes", count: store.unreadCounts.values.reduce(0, +), highlight: true)
                    navRow(.toReply, "arrowshape.turn.up.left", "To Reply", count: store.toReplyCount)
                    navRow(.flagged, "flag", "Flagged", count: store.flaggedCount)
                    navRow(.snoozed, "clock", "Snoozed", count: store.snoozedCount)
                    navRow(.scheduled, "paperplane", "Scheduled")
                    subscriptionsRow

                    section("Accounts", open: $accountsOpen) {
                        Button { openSettings() } label: {
                            Image(systemName: "plus").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.chromeFaint)
                                .frame(width: 18, height: 18).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Add account").accessibilityLabel("Add account")
                    }
                    if accountsOpen {
                        ForEach(store.accounts) { acct in
                            accountRow(acct)
                            if expanded.contains(acct.id.uuidString) {
                                VStack(alignment: .leading, spacing: 1) {
                                    ForEach(folderTree(acct)) { n in folderRow(acct, n) }
                                }
                                .padding(.leading, 20)
                            }
                        }
                        if store.accounts.isEmpty {
                            Button { openSettings() } label: {
                                Label("Add account", systemImage: "plus").font(.system(size: 13)).foregroundStyle(Theme.chromeMuted)
                                    .padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    section("Folders", open: $foldersOpen) { EmptyView() }
                    if foldersOpen {
                        navRow(.allRole(.archive), "archivebox", "Archive")
                        navRow(.allRole(.sent), "paperplane", "Sent")
                        navRow(.allRole(.spam), "exclamationmark.octagon", "Spam")
                        navRow(.allRole(.trash), "trash", "Trash")
                    }
                }
                .padding(.top, 4)
            }
            .scrollIndicators(.never)

            footer
        }
        .padding(.leading, 10).padding(.bottom, 10)
    }

    private func section<Trailing: View>(_ title: String, open: Binding<Bool>, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 4) {
            Button { withAnimation(.snappy) { open.wrappedValue.toggle() } } label: {
                HStack(spacing: 4) {
                    Text(title).font(.system(size: 11, weight: .semibold))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                        .rotationEffect(.degrees(open.wrappedValue ? 0 : -90))
                }
                .foregroundStyle(Theme.chromeFaint).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 6)
    }

    // MARK: rows

    private func isSelected(_ m: Mailbox) -> Bool { store.mailbox == m && !store.subscriptionsOpen }

    private func isInAccount(_ id: UUID) -> Bool {
        switch store.mailbox {
        case .accountInbox(let a): return a == id
        case .folder(let a, _): return a == id
        default: return false
        }
    }

    @ViewBuilder private func pill(_ selected: Bool, hovered: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
        if selected {
            shape.fill(Theme.chromeSelected)
                .overlay(shape.strokeBorder(scheme == .dark ? Color.white.opacity(0.05) : Color.black.opacity(0.04), lineWidth: 0.5))
                .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.08), radius: 1, y: 1)
        } else {
            shape.fill(hovered ? Theme.chromeHover : .clear)
        }
    }

    private func navRow(_ m: Mailbox, _ icon: String, _ title: String, count: Int = 0, highlight: Bool = false) -> some View {
        let sel = isSelected(m)
        return SidebarRow(selected: sel, pill: { pill(sel, hovered: $0) }) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 13))
                    .foregroundStyle(sel ? accent : Theme.chromeMuted).frame(width: 16)
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(sel ? Theme.chromeInk : Theme.chromeMuted).lineLimit(1)
                Spacer(minLength: 4)
                if count > 0 {
                    if highlight {
                        Text("\(count)").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(scheme == .dark ? accentText : onAccent)
                            .padding(.horizontal, 7).padding(.vertical, 1)
                            .background(scheme == .dark ? accent.opacity(0.16) : accent, in: Capsule())
                    } else {
                        Text("\(count)").font(.system(size: 11.5)).monospacedDigit()
                            .foregroundStyle(sel ? Theme.chromeInk : Theme.chromeFaint)
                    }
                }
            }
        }
        .onTapGesture { store.mailbox = m }
        .dropDestination(for: String.self) { ids, _ in handleDrop(ids, onto: m); return true }
    }

    private var subscriptionsRow: some View {
        let sel = store.subscriptionsOpen
        return SidebarRow(selected: sel, pill: { pill(sel, hovered: $0) }) {
            HStack(spacing: 10) {
                Image(systemName: "newspaper").font(.system(size: 13)).foregroundStyle(sel ? accent : Theme.chromeMuted).frame(width: 16)
                Text("Subscriptions").font(.system(size: 13, weight: .medium)).foregroundStyle(sel ? Theme.chromeInk : Theme.chromeMuted)
                Spacer()
            }
        }
        .onTapGesture { withAnimation(.snappy(duration: 0.2)) { store.subscriptionsOpen = true } }
        .accessibilityAddTraits(sel ? [.isSelected, .isButton] : .isButton)
    }

    private func accountRow(_ acct: Account) -> some View {
        let m = Mailbox.accountInbox(acct.id)
        let sel = isSelected(m)
        return SidebarRow(selected: sel, pill: { pill(sel, hovered: $0) }) {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    if store.settings.showAccountPictures, let img = AccountPictures.image(acct.id) {
                        Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                            .frame(width: 20, height: 20).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else {
                        Text(String(acct.label.prefix(1)).uppercased())
                            .font(.system(size: 10.5, weight: .bold)).foregroundStyle(sel ? Theme.chromeInk : Theme.chromeMuted)
                            .frame(width: 20, height: 20)
                            .background(scheme == .dark ? Color.clear : Theme.chromeFieldHi, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(scheme == .dark ? Color.white.opacity(0.1) : .clear))
                    }
                    if store.accountErrors[acct.id] != nil {
                        Image(systemName: "exclamationmark.circle.fill").font(.system(size: 8)).foregroundStyle(.orange)
                            .background(Circle().fill(Theme.chrome)).offset(x: 3, y: 3)
                    }
                }
                .help(store.accountErrors[acct.id] ?? acct.email)
                VStack(alignment: .leading, spacing: 0) {
                    Text(acct.label).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.chromeInk).lineLimit(1)
                    Text(acct.email).font(.system(size: 10.5)).foregroundStyle(Theme.chromeFaint).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 4)
                if let n = store.unreadCounts[acct.id], n > 0 {
                    Text("\(n)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(sel ? Theme.chromeInk : Theme.chromeFaint)
                }
                Button { toggle(acct.id) } label: {
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Theme.chromeFaint)
                        .rotationEffect(.degrees(expanded.contains(acct.id.uuidString) ? 90 : 0))
                        .frame(width: 14, height: 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(expanded.contains(acct.id.uuidString) ? "Hide folders" : "Show folders")
                .accessibilityLabel(expanded.contains(acct.id.uuidString) ? "Hide \(acct.label) folders" : "Show \(acct.label) folders")
            }
            .padding(.vertical, -2)
        }
        .onTapGesture { store.mailbox = m }
        .draggable("acct:" + acct.id.uuidString) {
            Text(acct.label).font(.system(size: 13))
                .padding(.horizontal, 10).padding(.vertical, 6).background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 8))
        }
        .dropDestination(for: String.self) { ids, _ in
            // Another account dropped here: reorder. Mail dropped here: move it to this inbox.
            if let a = ids.first, a.hasPrefix("acct:"), let from = UUID(uuidString: String(a.dropFirst(5))) {
                moveAccount(from, before: acct.id); return true
            }
            handleDrop(ids, onto: .folder(accountId: acct.id, path: "INBOX")); return true
        }
        .contextMenu {
            Button("Move Up") { shiftAccount(acct.id, by: -1) }.disabled(store.settings.accounts.first?.id == acct.id)
            Button("Move Down") { shiftAccount(acct.id, by: 1) }.disabled(store.settings.accounts.last?.id == acct.id)
            Divider()
            Button("Check for New Mail") { store.sync(accountId: acct.id) }
            if let e = store.accountErrors[acct.id] { Text(e) }
            Button("Account Settings…") { openSettings() }
        }
    }

    private func folderRow(_ acct: Account, _ n: FolderNode) -> some View {
        let m = Mailbox.folder(accountId: acct.id, path: n.folder.path)
        let sel = isSelected(m)
        return SidebarRow(selected: sel, vertical: 5, pill: { pill(sel, hovered: $0) }) {
            HStack(spacing: 8) {
                Image(systemName: icon(n.folder.role)).font(.system(size: 11)).foregroundStyle(sel ? accent : Theme.chromeFaint).frame(width: 14)
                Text(MUTF7.decode(n.folder.displayName)).font(.system(size: 12.5)).foregroundStyle(sel ? Theme.chromeInk : Theme.chromeMuted).lineLimit(1)
                Spacer()
            }
            .padding(.leading, CGFloat(n.depth) * 12)
        }
        .onTapGesture { store.mailbox = m }
        .dropDestination(for: String.self) { ids, _ in handleDrop(ids, onto: m); return true }
    }

    // MARK: footer

    private var footer: some View {
        HStack(spacing: 8) {
            Button { openSettings() } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.chromeFaint)
                    .frame(width: 26, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Settings (⌘,)").accessibilityLabel("Settings")
            Spacer()
            Text(store.accounts.count == 1 ? "1 account" : "\(store.accounts.count) accounts")
                .font(.system(size: 11)).foregroundStyle(Theme.chromeFaint)
        }
        .padding(.horizontal, 6).padding(.top, 6)
    }

    // MARK: folders

    struct FolderNode: Identifiable { var id: String { folder.id }; var folder: MailFolder; var depth: Int }

    private func folderTree(_ acct: Account) -> [FolderNode] {
        let fs = (store.folders[acct.id] ?? []).filter { $0.role != .inbox && $0.selectable }
        let order: [FolderRole] = [.drafts, .sent, .archive, .all, .flagged, .spam, .trash]
        let special = fs.filter { $0.role != .other }.sorted { (order.firstIndex(of: $0.role) ?? 99) < (order.firstIndex(of: $1.role) ?? 99) }
        let others = fs.filter { $0.role == .other }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return special.map { FolderNode(folder: $0, depth: 0) } + others.map {
            FolderNode(folder: $0, depth: max(0, $0.path.components(separatedBy: $0.delimiter.isEmpty ? "/" : $0.delimiter).count - 1))
        }
    }

    private func icon(_ r: FolderRole) -> String {
        switch r {
        case .sent: return "paperplane"; case .drafts: return "doc"; case .trash: return "trash"; case .spam: return "exclamationmark.circle"
        case .archive, .all: return "archivebox"; case .flagged: return "flag"; default: return "folder"
        }
    }

    // MARK: reordering

    private func moveAccount(_ id: UUID, before target: UUID) {
        guard id != target, let from = store.settings.accounts.firstIndex(where: { $0.id == id }),
              let to = store.settings.accounts.firstIndex(where: { $0.id == target }) else { return }
        withAnimation(.snappy) {
            store.settings.accounts.move(fromOffsets: [from], toOffset: from < to ? to + 1 : to)
        }
    }

    private func shiftAccount(_ id: UUID, by delta: Int) {
        guard let i = store.settings.accounts.firstIndex(where: { $0.id == id }) else { return }
        let j = i + delta
        guard store.settings.accounts.indices.contains(j) else { return }
        withAnimation(.snappy) { store.settings.accounts.swapAt(i, j) }
    }

    private func handleDrop(_ ids: [String], onto m: Mailbox) {
        let threads = store.threads.filter { ids.contains($0.id) }
        guard !threads.isEmpty else { return }
        Task {
            switch m {
            case .folder(let acct, let path): await store.moveThreads(threads.filter { $0.accountId == acct }, to: path)
            case .flagged: await store.setFlag(threads.map(\.latest), true)
            case .snoozed: store.snooze(threads, until: SnoozeChoice.tomorrow.date)
            case .allRole(.trash): await store.trash(threads)
            case .allRole(.spam): await store.reportSpam(threads)
            default: break
            }
        }
    }
}

/// A sidebar row with a hover / selection pill behind it.
private struct SidebarRow<Content: View, Pill: View>: View {
    var selected: Bool
    var vertical: CGFloat = 7
    @ViewBuilder var pill: (Bool) -> Pill
    @ViewBuilder var content: Content
    @State private var hover = false
    var body: some View {
        content
            .padding(.horizontal, 10).padding(.vertical, vertical)
            .background(pill(hover))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
    }
}
