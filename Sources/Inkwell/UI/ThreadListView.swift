import SwiftUI

struct ThreadListView: View {
    @Bindable var store: MailStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText
    @State private var customSnooze: [ThreadSummary]?
    @State private var hovered: String?

    private var showTabs: Bool {
        switch store.mailbox { case .allInboxes, .accountInbox: return true; default: return false }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if showTabs { tabs; brief }
            if case .scheduled = store.mailbox {
                ScheduledList(store: store)
            } else if store.threads.isEmpty && store.unreadOnly && !store.syncing.isEmpty {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Loading unread mail…").font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.threads.isEmpty {
                EmptyStateView(title: emptyTitle, systemImage: emptyIcon, message: emptySubtitle)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(store.threads) { t in
                                let meta = store.listMeta
                                let header = meta.groupStart[t.id]
                                if let header {
                                    Text(header).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.faint)
                                        .padding(.horizontal, 12).padding(.top, meta.previous[t.id] == nil ? 8 : 16).padding(.bottom, 4)
                                        .accessibilityAddTraits(.isHeader)
                                }
                                let sel = store.selection.contains(t.id)
                                let prevSel = meta.previous[t.id].map { store.selection.contains($0) } ?? false
                                ThreadRow(thread: t, account: store.account(t.accountId), selected: sel, store: store, showAccount: store.accounts.count > 1, code: meta.codes[t.id])
                                    .overlay(alignment: .top) {
                                        if header == nil && !sel && !prevSel { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 58).padding(.trailing, 10) }
                                    }
                                    .id(t.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { select(t) }
                                    .draggable(t.id)
                                    .contextMenu { contextMenu(for: menuTargets(t)) }
                            }
                            .onAppear { Perf.mark("thread rows built"); DispatchQueue.main.async { Perf.mark("first list frame") } }
                        }
                        .padding(.horizontal, 8).padding(.bottom, 10)
                    }
                    .scrollIndicators(.automatic)
                    .onChange(of: store.selection) { if let s = store.selection.first { withAnimation { proxy.scrollTo(s) } } }
                }
            }
        }
        .sheet(item: Binding(get: { customSnooze.map { IdentifiedThreads(threads: $0) } }, set: { customSnooze = $0?.threads })) { item in
            DatePickerSheet(title: "Snooze until…", action: "Snooze") { store.snooze(item.threads, until: $0) }
        }
    }

    // ⌘/⇧ click for multi-select
    private func select(_ t: ThreadSummary) {
        let mods = NSEvent.modifierFlags
        if mods.contains(.command) {
            if store.selection.contains(t.id) { store.selection.remove(t.id) } else { store.selection.insert(t.id) }
        } else if mods.contains(.shift), let anchor = store.threads.firstIndex(where: { store.selection.contains($0.id) }),
                  let idx = store.threads.firstIndex(where: { $0.id == t.id }) {
            store.selection = Set(store.threads[min(anchor, idx)...max(anchor, idx)].map(\.id))
        } else {
            store.selection = [t.id]
        }
    }

    private func menuTargets(_ t: ThreadSummary) -> [ThreadSummary] {
        store.selection.contains(t.id) ? store.selectedThreads : [t]
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(titleText).font(.system(size: 28, weight: .bold)).tracking(-0.5).foregroundStyle(Theme.ink).lineLimit(1)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            CircleIconButton(systemImage: "line.3.horizontal.decrease", active: store.unreadOnly, help: store.unreadOnly ? "Show all mail" : "Show unread only", size: 26) {
                store.unreadOnly.toggle()
            }
            .padding(.top, 4)
        }
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, showTabs ? 14 : 10)
    }

    private var titleText: String {
        switch store.mailbox {
        case .allInboxes: return "Inbox"
        case .accountInbox(let id): return store.account(id)?.label ?? "Inbox"
        case .folder(let id, _): return "\(store.account(id)?.label ?? "") › \(store.mailbox.title)"
        default: return store.mailbox.title
        }
    }

    private var subtitle: String {
        let date = Date().formatted(.dateTime.weekday(.wide).month(.wide).day())
        let unread = store.listMeta.unread
        return unread > 0 ? "\(date) · \(unread) unread" : date
    }

    /// Underlined text tabs with a hairline under the whole row.
    private var tabs: some View {
        HStack(spacing: 4) {
            ForEach(InboxTab.allCases) { t in
                let sel = store.tab == t
                Button { store.tab = t } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(t.rawValue).font(.system(size: 13, weight: .medium))
                            .foregroundStyle(sel ? Theme.ink : Theme.muted)
                        if let n = store.tabUnread[t], n > 0, t != .all {
                            Text("\(n)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(accentText)
                        }
                    }
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 8).padding(.bottom, 10)
                    .overlay(alignment: .bottom) {
                        if sel { Capsule().fill(accent).frame(height: 2).padding(.horizontal, 6) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
        .padding(.horizontal, 12)
    }

    /// "Good evening. You have [1 to reply] [1 sign-in code] [1 invite] [3 unread]" above the list.
    @ViewBuilder private var brief: some View {
        let meta = store.listMeta
        let reply = store.toReplyCount
        if store.settings.showInboxSummary && reply + meta.recentCodes + meta.invites + meta.unread > 0 {
            HStack(alignment: .top, spacing: 6) {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    Text("\(Self.greeting()). You have").font(.system(size: 13)).foregroundStyle(scheme == .dark ? Theme.muted : Theme.ink2)
                    if reply > 0 { briefChip("arrowshape.turn.up.left", "\(reply) to reply") { store.mailbox = .toReply } }
                    if meta.recentCodes > 0 {
                        briefChip("key", meta.recentCodes == 1 ? "1 sign-in code" : "\(meta.recentCodes) sign-in codes") { select(meta.firstRecentCode) }
                    }
                    if meta.invites > 0 { briefChip("calendar", meta.invites == 1 ? "1 invite" : "\(meta.invites) invites") { select(meta.firstInvite) } }
                    if meta.unread > 0 { briefChip("envelope.badge", "\(meta.unread) unread") { store.unreadOnly = true } }
                }
                Button { withAnimation(.snappy) { store.settings.showInboxSummary = false } } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.faint)
                        .frame(width: 18, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Hide summary (turn it back on in Settings → General)")
                .accessibilityLabel("Hide summary")
            }
            .padding(.leading, 13).padding(.trailing, 8).padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(scheme == .dark ? Color.clear : Theme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline))
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 2)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private func briefChip(_ icon: String, _ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Chip(icon: icon, text: text) }.buttonStyle(.plain)
    }

    private func select(_ id: String?) { if let id { store.selection = [id] } }

    static func greeting(_ now: Date = Date()) -> String {
        let h = Calendar.current.component(.hour, from: now)
        return h < 5 ? "Good evening" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
    }

    private var emptyTitle: String {
        switch store.mailbox { case .toReply: return "Nothing waiting on you"; case .snoozed: return "No snoozed mail"; default: return store.settings.accounts.isEmpty ? "No accounts yet" : store.unreadOnly ? "No unread mail" : "All caught up" }
    }
    private var emptyIcon: String { store.settings.accounts.isEmpty ? "person.crop.circle.badge.plus" : "checkmark.circle" }
    private var emptySubtitle: String { store.settings.accounts.isEmpty ? "Click “Add account” to connect Gmail, iCloud, Outlook, Yahoo, Fastmail or any IMAP account." : "" }

    @ViewBuilder
    private func contextMenu(for ts: [ThreadSummary]) -> some View {
        if !ts.isEmpty {
            Button("Archive") { Task { await store.archive(ts) } }
            Button("Move to Trash") { Task { await store.trash(ts) } }
            Divider()
            Button(ts.contains(where: \.unread) ? "Mark as Read" : "Mark as Unread") { Task { await store.toggleRead(ts) } }
            Button(ts.contains(where: \.flagged) ? "Unflag" : "Flag") { Task { await store.toggleFlag(ts) } }
            Menu("Snooze") {
                SnoozeMenu { d in store.snooze(ts, until: d) }
                Divider()
                Button("Pick Date & Time…") { customSnooze = ts }
            }
            if case .snoozed = store.mailbox { Button("Unsnooze") { store.unsnooze(ts) } }
            Menu("Move to") {
                ForEach(store.folders[ts[0].accountId]?.filter(\.selectable) ?? []) { f in
                    Button(MUTF7.decode(f.path)) { Task { await store.moveThreads(ts.filter { $0.accountId == f.accountId }, to: f.path) } }
                }
            }
            Divider()
            Button("Mute Conversation") { Task { await store.mute(ts) } }
            if ts.count == 1 {
                if !ts[0].latest.listUnsubscribe.isEmpty { Button("Unsubscribe") { Task { await store.unsubscribe(ts[0].latest) } } }
                Button("Block \(ts[0].latest.from.email)") { Task { await store.blockSender(ts[0].latest.from.email) } }
            }
            Button("Report Spam") { Task { await store.reportSpam(ts) } }
        }
    }
}

struct IdentifiedThreads: Identifiable { let id = UUID(); var threads: [ThreadSummary] }

struct ThreadRow: View {
    var thread: ThreadSummary
    var account: Account?
    var selected: Bool
    var store: MailStore
    var showAccount = false
    var code: String?
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    private var counterpart: EmailAddress {
        let m = thread.latest
        if m.isFromMe { return m.to.first ?? m.from }
        return thread.messages.first(where: { !$0.isFromMe })?.from ?? m.from
    }

    var body: some View {
        let m = thread.latest
        let unread = thread.unread
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                if unread {
                    Circle().fill(accent).frame(width: 7, height: 7)
                        .shadow(color: scheme == .dark ? accent.opacity(0.8) : .clear, radius: 4)
                }
            }
            .frame(width: 8, height: 32)
            AvatarView(address: counterpart, size: 32, emphasized: unread)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(m.isFromMe ? "To: \(counterpart.display)" : counterpart.display)
                        .font(.system(size: 13.5, weight: unread ? .semibold : .regular))
                        .foregroundStyle(unread ? Theme.ink : Theme.ink2)
                        .lineLimit(1)
                    if thread.count > 1 { Text("\(thread.count)").font(.system(size: 11.5)).foregroundStyle(Theme.faint) }
                    Spacer(minLength: 4)
                    Text(m.date.listLabel).font(.system(size: 11.5, weight: unread ? .semibold : .regular)).monospacedDigit()
                        .foregroundStyle(unread ? accentText : Theme.faint)
                        .opacity(hovering ? 0 : 1)
                }
                HStack(spacing: 5) {
                    if thread.flagged { Image(systemName: "flag.fill").font(.system(size: 10)).foregroundStyle(accent) }
                    Text(m.subject.isEmpty ? "(no subject)" : m.subject)
                        .font(.system(size: 13, weight: unread ? .medium : .regular))
                        .foregroundStyle(unread ? Theme.ink : scheme == .dark ? Theme.muted : Theme.ink2)
                        .lineLimit(1)
                }
                HStack(spacing: 8) {
                    Text(m.snippet).font(.system(size: 12.5)).foregroundStyle(Theme.muted).lineLimit(1)
                    if showAccount, let account {
                        Spacer(minLength: 0)
                        Text(account.label).font(.system(size: 11.5)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
                    }
                }
                chips
            }
        }
        .padding(.leading, 2).padding(.trailing, 10).padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Theme.selectedRow : hovering ? Theme.selectedRow.opacity(scheme == .dark ? 0.35 : 0.6) : .clear)
        )
        .overlay {
            if selected && scheme == .dark { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.045)) }
        }
        .overlay(alignment: .topTrailing) {
            if hovering { quickActions.padding(.top, 6).padding(.trailing, 6).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityValue([unread ? "Unread" : nil, thread.flagged ? "Flagged" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAction(named: "Archive") { Task { await store.archive([thread]) } }
        .accessibilityAction(named: unread ? "Mark as read" : "Mark as unread") { Task { await store.toggleRead([thread]) } }
        .accessibilityAction(named: "Snooze until tomorrow") { store.snooze([thread], until: SnoozeChoice.tomorrow.date) }
        .accessibilityAction(named: "Move to Trash") { Task { await store.trash([thread]) } }
    }

    /// Archive / read / snooze / trash, shown on hover so common actions don't need the email open.
    private var quickActions: some View {
        HStack(spacing: 0) {
            quick(thread.unread ? "envelope.open" : "envelope.badge", thread.unread ? "Mark as read" : "Mark as unread") { Task { await store.toggleRead([thread]) } }
            quick("clock", "Snooze until tomorrow") { store.snooze([thread], until: SnoozeChoice.tomorrow.date) }
            quick("archivebox", "Archive") { Task { await store.archive([thread]) } }
            quick("trash", "Move to Trash") { Task { await store.trash([thread]) } }
        }
        .padding(2)
        .background(scheme == .dark ? Theme.raised : Theme.cardFill, in: Capsule())
        .overlay(Capsule().strokeBorder(scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07), lineWidth: 0.5))
        .shadow(color: .black.opacity(scheme == .dark ? 0.4 : 0.08), radius: 4, y: 2)
    }

    private func quick(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.ink2)
                .frame(width: 26, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(QuickActionStyle()).help(label).accessibilityLabel(label)
    }

    @ViewBuilder private var chips: some View {
        let latestIn = thread.messages.first(where: { !$0.isFromMe })
        let needsReply = latestIn.map { $0.needsReply && !$0.answered } ?? false
        let files = thread.latest.attachmentNames.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.lowercased().hasSuffix(".ics") }   // invites get a card, not a file chip
        if let code {
            let copied = store.copiedCodes.contains(code)
            Button {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string)
                Sounds.play(.copy)
                store.copiedCodes.insert(code)
            } label: {
                Chip(icon: copied ? "checkmark" : "doc.on.doc", text: copied ? "Copied" : "Copy \(Self.grouped(code))", mono: true)
            }
            .buttonStyle(.plain).help("Copy code")
            .padding(.top, 7)
        } else if needsReply || !files.isEmpty {
            HStack(spacing: 5) {
                if needsReply { Chip(text: "Needs reply", style: .accent) }
                ForEach(files.prefix(2), id: \.self) { f in Chip(icon: "paperclip", text: f) }
                if files.count > 2 { Text("+\(files.count - 2)").font(.system(size: 11)).foregroundStyle(Theme.faint) }
            }
            .padding(.top, 7)
        }
    }

    /// "482913" → "482 913".
    static func grouped(_ code: String) -> String {
        guard code.allSatisfy(\.isNumber), code.count == 6 || code.count == 8 else { return code }
        let mid = code.index(code.startIndex, offsetBy: code.count / 2)
        return code[..<mid] + " " + code[mid...]
    }
}

private struct QuickActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { QuickAction(configuration: configuration) }
    private struct QuickAction: View {
        let configuration: Configuration
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(Capsule().fill(hover || configuration.isPressed ? Theme.tint2 : .clear))
                .onHover { hover = $0 }
        }
    }
}

/// Small rounded label: neutral (grey in light, outlined in dark) or an accent wash.
struct Chip: View {
    enum Style { case neutral, accent }
    var icon: String? = nil
    var text: String
    var style: Style = .neutral
    var mono = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 10, weight: .medium)) }
            Text(text).font(mono ? .system(size: 11.5, weight: .medium).monospacedDigit() : .system(size: 11.5, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(style == .accent ? accentText : Theme.ink2)
        .padding(.horizontal, 8).frame(height: 21)
        .background(style == .accent ? accent.opacity(scheme == .dark ? 0.16 : 0.13) : scheme == .dark ? .clear : Theme.tint,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(style == .neutral && scheme == .dark ? Color.white.opacity(0.07) : .clear))
    }
}

/// Wraps its children onto new lines when they don't fit (the inbox summary strip).
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }
    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows = [Row()]
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty && rows[rows.count - 1].width + spacing + s.width > width { rows.append(Row()) }
            var r = rows[rows.count - 1]
            r.width += (r.items.isEmpty ? 0 : spacing) + s.width
            r.height = max(r.height, s.height)
            r.items.append(i)
            rows[rows.count - 1] = r
        }
        return rows
    }
}

struct ScheduledList: View {
    var store: MailStore
    @State private var items: [OutgoingDraft] = []
    var body: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(items) { d in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("To: \(d.to)").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            Spacer()
                            if let at = d.sendAt { Text(at.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 13)).foregroundStyle(.secondary) }
                        }
                        Text(d.subject).font(.system(size: 14)).lineLimit(1)
                        Text(d.plain).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .padding(12)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button("Edit / Cancel Schedule") { store.cancelScheduled(d); items = store.scheduledDrafts() }
                        Button("Send Now") {
                            store.db.exec("DELETE FROM scheduled WHERE id=?", [d.id.uuidString])
                            var c = d; c.sendAt = nil; store.queueSend(c); items = store.scheduledDrafts()
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .overlay { if items.isEmpty { EmptyStateView(title: "Nothing scheduled", systemImage: "paperplane", message: "Use Send Later in the composer.") } }
        .onAppear { items = store.scheduledDrafts() }
    }
}
