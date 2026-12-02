import SwiftUI

/// Full-page Subscriptions: every mailing-list sender, how much they send, and one-click
/// unsubscribe / block. Replaces the list and conversation while open.
struct SubscriptionsPage: View {
    var store: MailStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText

    struct Sender: Identifiable, Equatable, Sendable {
        var id: String { email }
        var email: String
        var name: String
        var count: Int
        var recent: Int        // last 30 days
        var unread: Int
        var last: Date
        var canUnsubscribe: Bool
        var accountId: String
    }

    enum Sort: String, CaseIterable, Identifiable {
        case volume = "Most email", recent = "Most recent", name = "Name"
        var id: String { rawValue }
    }

    @State private var senders: [Sender] = []
    @State private var loaded = false
    @State private var filter = ""
    @State private var sort: Sort = .volume
    @State private var onlyUnsubscribable = false
    @State private var unsubscribed: Set<String> = []
    @State private var working: Set<String> = []

    private var visible: [Sender] {
        let f = filter.trimmingCharacters(in: .whitespaces)
        let list = senders.filter { s in
            (f.isEmpty || s.email.localizedCaseInsensitiveContains(f) || s.name.localizedCaseInsensitiveContains(f))
                && (!onlyUnsubscribable || s.canUnsubscribe)
        }
        switch sort {
        case .volume: return list
        case .recent: return list.sorted { $0.last > $1.last }
        case .name: return list.sorted { ($0.name.isEmpty ? $0.email : $0.name).localizedCaseInsensitiveCompare($1.name.isEmpty ? $1.email : $1.name) == .orderedAscending }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 1)
            if !loaded {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if senders.isEmpty {
                EmptyStateView(title: "No subscriptions yet", systemImage: "newspaper",
                               message: "Newsletters and mailing lists you receive will show up here.")
            } else if visible.isEmpty {
                EmptyStateView(title: "No matches", systemImage: "magnifyingglass", message: "Try a different name or turn off the filter.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        let top = max(1, senders.first?.count ?? 1)
                        ForEach(visible) { s in
                            SenderRow(sender: s, maxCount: top, account: store.account(UUID(uuidString: s.accountId) ?? UUID()),
                                      showAccount: store.accounts.count > 1, unsubscribed: unsubscribed.contains(s.email),
                                      working: working.contains(s.email),
                                      unsubscribe: { unsubscribe(s) }, block: { block(s) }, view: { view(s) })
                            .transition(.opacity.combined(with: .move(edge: .trailing)))
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                }
            }
        }
        .task { await load() }
    }

    // MARK: header

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Subscriptions").font(.system(size: 28, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink)
                    Text(summary).font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 12)
                CircleIconButton(systemImage: "xmark", help: "Close (esc)", size: 28) { store.subscriptionsOpen = false }
                    .keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.faint)
                    TextField("Filter senders", text: $filter).textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.ink)
                    if !filter.isEmpty {
                        Button { filter = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint) }
                            .buttonStyle(.plain).accessibilityLabel("Clear filter")
                    }
                }
                .padding(.horizontal, 11).frame(width: 260, height: 30)
                .background(Theme.fieldFill, in: Capsule())
                .overlay(Capsule().strokeBorder(scheme == .dark ? Theme.hairline : .clear))
                toggleChip("Can unsubscribe", on: onlyUnsubscribable) { onlyUnsubscribable.toggle() }
                Spacer()
                HStack(spacing: 2) {
                    ForEach(Sort.allCases) { s in
                        Button { withAnimation(.snappy) { sort = s } } label: {
                            Text(s.rawValue).font(.system(size: 12, weight: .medium))
                                .foregroundStyle(sort == s ? Theme.ink : Theme.muted)
                                .padding(.horizontal, 10).frame(height: 24)
                                .background {
                                    if sort == s {
                                        Capsule().fill(Theme.raised)
                                            .shadow(color: .black.opacity(scheme == .dark ? 0 : 0.08), radius: 1, y: 1)
                                            .overlay(Capsule().strokeBorder(scheme == .dark ? Color.white.opacity(0.06) : .clear))
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(sort == s ? .isSelected : [])
                    }
                }
                .padding(3)
                .background(Theme.fieldFill, in: Capsule())
                .overlay(Capsule().strokeBorder(scheme == .dark ? Theme.hairline : .clear))
            }
        }
        .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 16)
    }

    private var summary: String {
        guard loaded else { return "Looking through your mail…" }
        let total = senders.reduce(0) { $0 + $1.count }
        let unsub = senders.filter(\.canUnsubscribe).count
        let recent = senders.reduce(0) { $0 + $1.recent }
        return "\(senders.count) senders · \(total.formatted()) emails · \(recent.formatted()) in the last 30 days · \(unsub) with an unsubscribe link"
    }

    private func toggleChip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if on { Image(systemName: "checkmark").font(.system(size: 9.5, weight: .bold)) }
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(on ? accentText : Theme.ink2)
            .padding(.horizontal, 11).frame(height: 28)
            .background(on ? accent.opacity(scheme == .dark ? 0.16 : 0.12) : scheme == .dark ? Color.clear : Theme.tint, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? .clear : Theme.edge))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: data & actions

    private func load() async {
        let db = store.db
        let blocked = Set(store.settings.blockedSenders.map { $0.lowercased() })
        let since = Date().addingTimeInterval(-30 * 86400).timeIntervalSince1970
        let rows = await Task.detached(priority: .userInitiated) {
            // Count each email once even when it sits in several folders (Gmail's All Mail).
            db.query("""
                SELECT lower(from_email), MAX(from_name),
                       COUNT(DISTINCT CASE WHEN message_id <> '' THEN message_id ELSE id END),
                       SUM(date > ?), SUM(seen = 0 AND folder = 'INBOX'), MAX(date), MAX(list_unsub <> ''), MAX(account)
                FROM messages
                WHERE from_me = 0 AND (list_unsub <> '' OR COALESCE(gm_cat, category) > 0)
                GROUP BY lower(from_email) ORDER BY 3 DESC LIMIT 1000
                """, [since]) {
                Sender(email: $0.string(0), name: $0.string(1), count: $0.int(2), recent: $0.int(3), unread: $0.int(4),
                       last: Date(timeIntervalSince1970: $0.double(5)), canUnsubscribe: $0.bool(6), accountId: $0.string(7))
            }
        }.value
        senders = rows.filter { !blocked.contains($0.email) }
        loaded = true
    }

    private func unsubscribe(_ s: Sender) {
        // The newest email that actually carries an unsubscribe header.
        guard let m = store.db.messages(where: "lower(from_email) = ? AND list_unsub <> ''", [s.email], limit: 1).first else { return }
        working.insert(s.email)
        Task {
            let ok = await store.unsubscribe(m)
            working.remove(s.email)
            if ok { withAnimation(.snappy) { _ = unsubscribed.insert(s.email) } }
        }
    }

    private func block(_ s: Sender) {
        Task {
            await store.blockSender(s.email)
            withAnimation(.snappy) { senders.removeAll { $0.email == s.email } }
        }
    }

    private func view(_ s: Sender) {
        store.paletteQuery = "from:\(s.email) "
        store.searchPresented = true
    }
}

private struct SenderRow: View {
    var sender: SubscriptionsPage.Sender
    var maxCount: Int
    var account: Account?
    var showAccount: Bool
    var unsubscribed: Bool
    var working: Bool
    var unsubscribe: () -> Void
    var block: () -> Void
    var view: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText
    @State private var hover = false
    @State private var hoverUnsub = false

    var body: some View {
        let s = sender
        HStack(spacing: 14) {
            AvatarView(address: EmailAddress(name: s.name, email: s.email), size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(s.name.isEmpty ? s.email : s.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    if s.unread > 0 {
                        Text("\(s.unread) unread").font(.system(size: 11, weight: .medium)).foregroundStyle(accentText)
                    }
                }
                HStack(spacing: 6) {
                    Text(s.email).lineLimit(1).truncationMode(.middle)
                    if showAccount, let account { Text("·"); Text(account.label) }
                }
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Volume: a quiet bar relative to the busiest sender, with the counts beside it.
            VStack(alignment: .leading, spacing: 5) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.tint2)
                        Capsule().fill(Theme.muted.opacity(0.55)).frame(width: max(4, g.size.width * CGFloat(s.count) / CGFloat(maxCount)))
                    }
                }
                .frame(width: 120, height: 4)
                Text("\(s.count.formatted()) \(s.count == 1 ? "email" : "emails") · \(s.recent) in 30 days").font(.system(size: 11.5)).foregroundStyle(Theme.muted).monospacedDigit()
            }
            .frame(width: 170, alignment: .leading)
            .accessibilityElement(children: .combine)

            Text(s.last.listLabel).font(.system(size: 11.5)).foregroundStyle(Theme.faint).monospacedDigit()
                .frame(width: 72, alignment: .trailing)

            HStack(spacing: 6) {
                CircleIconButton(systemImage: "magnifyingglass", help: "Show emails from \(s.name.isEmpty ? s.email : s.name)", size: 28, action: view)
                CircleIconButton(systemImage: "hand.raised", help: "Block sender", size: 28, action: block)
                unsubscribeButton
            }
            .frame(width: 236, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hover ? Theme.selectedRow.opacity(scheme == .dark ? 0.6 : 0.7) : .clear))
        .overlay(alignment: .bottom) { if !hover { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 60) } }
        .onHover { hover = $0 }
    }

    @ViewBuilder private var unsubscribeButton: some View {
        if unsubscribed {
            Label("Unsubscribed", systemImage: "checkmark").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
                .padding(.horizontal, 12).frame(width: 140, height: 28)
        } else if sender.canUnsubscribe {
            Button(action: unsubscribe) {
                HStack(spacing: 6) {
                    if working { ProgressView().controlSize(.mini) }
                    Text("Unsubscribe").font(.system(size: 12, weight: .semibold))
                }
                // Neutral at rest so a long list isn't a column of accent; the accent arrives on hover.
                .foregroundStyle(hoverUnsub ? accentText : Theme.ink2)
                .padding(.horizontal, 12).frame(width: 140, height: 28)
                .background(hoverUnsub ? accent.opacity(scheme == .dark ? 0.16 : 0.12) : scheme == .dark ? Color.clear : Theme.tint, in: Capsule())
                .overlay(Capsule().strokeBorder(hoverUnsub ? .clear : Theme.edge))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain).disabled(working)
            .onHover { hoverUnsub = $0 }
            .help("Unsubscribe using the sender's own link")
        } else {
            Text("No unsubscribe link").font(.system(size: 11.5)).foregroundStyle(Theme.faint)
                .frame(width: 140, height: 28)
        }
    }
}
