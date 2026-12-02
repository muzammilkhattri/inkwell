import SwiftUI
import EventKit
import QuickLook
import UniformTypeIdentifiers

struct ConversationView: View {
    var thread: ThreadSummary
    @Bindable var store: MailStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.onAccent) private var onAccent
    @Environment(\.accentFill) private var accentFill
    @Environment(\.accentText) private var accentText
    @Environment(\.accentDeep) private var accentDeep
    @State private var messages: [MessageRecord] = []
    @State private var parsed: [String: ParsedMessage] = [:]
    @State private var allowRemoteFor: Set<String> = []
    @State private var summary: AISummary?
    @State private var summaryDismissed = false
    @State private var summarizing = false
    @State private var aiError: String?
    @State private var suggestions: [String] = []
    @State private var customSnooze = false
    @State private var quickLookURL: URL?
    @State private var showQuoted: Set<String> = []
    @State private var expandedClassic: Set<String> = []
    @State private var safeOverride = false

    private var account: Account? { store.account(thread.accountId) }
    private var style: ConversationStyle { account?.style ?? .classic }
    private var latestInbound: MessageRecord? { messages.last { !$0.isFromMe } }
    private var counterpart: EmailAddress { latestInbound?.from ?? thread.latest.to.first ?? thread.latest.from }

    var body: some View {
        Card {
            GeometryReader { geo in
                let pad: CGFloat = geo.size.width > 760 ? 40 : 24
                VStack(spacing: 0) {
                    header
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                banners
                                if let summary, !summaryDismissed { summaryCard(summary) }
                                if let inv = messages.lazy.compactMap({ parsed[$0.id]?.calendar }).last.flatMap(CalendarInvite.parse),
                                   let m = messages.last(where: { parsed[$0.id]?.calendar != nil }) {
                                    InviteCard(invite: inv, message: m, store: store)
                                }
                                ForEach(messages) { m in
                                    Group { if style == .chat { bubble(m) } else { classicMessage(m) } }.id(m.id)
                                }
                                Color.clear.frame(height: 1).id("bottom")
                            }
                            .padding(.horizontal, pad).padding(.top, 22).padding(.bottom, 16)
                        }
                        .onChange(of: messages.count) { scrollToLatest(proxy) }
                        .onChange(of: parsed.count) { scrollToLatest(proxy) }
                        .onChange(of: style) { scrollToLatest(proxy) }
                    }
                    ComposerBar(store: store, thread: thread, recipientName: counterpart.name.split(separator: " ").first.map(String.init) ?? counterpart.display,
                                suggestions: $suggestions, makeDraft: { quickDraft() })
                        .padding(.horizontal, 14).padding(.top, 4).padding(.bottom, 14)
                }
            }
        }
        .task(id: thread.id + "\(thread.latest.id)") { await load() }
        .sheet(isPresented: $customSnooze) {
            DatePickerSheet(title: "Snooze until…", action: "Snooze") { store.snooze([thread], until: $0) }
        }
        .quickLookPreview($quickLookURL)
    }

    // MARK: loading

    private func load() async {
        Perf.openStart = Perf.uptimeMs()
        messages = store.conversation(thread)
        summary = nil; summaryDismissed = false; suggestions = []; aiError = nil; safeOverride = false
        let need = messages.filter { parsed[$0.id] == nil }
        if !need.isEmpty { parsed.merge(await store.loadBodies(need)) { a, _ in a } }
        Perf.open("bodies parsed (\(messages.count) msgs)")
        store.prefetchNeighbors(of: thread)
        // Debug snapshots must never change real mail state.
        if store.settings.markReadOnOpen && ProcessInfo.processInfo.environment["INKWELL_SNAPSHOT"] == nil {
            let msgs = messages; Task { await store.markReadOnOpen(msgs) }
        }
        if AIService.isEnabled && ProcessInfo.processInfo.environment["INKWELL_SNAPSHOT"] == nil {
            if messages.count >= 2 || (parsed[messages.last?.id ?? ""]?.plainText.count ?? 0) > 600 { await summarize() }
            if let last = messages.last, !last.isFromMe, last.category == .primary { await suggest() }
        }
    }

    /// Chat: newest bubble at the bottom. Classic: top of the newest (expanded) message.
    private func scrollToLatest(_ proxy: ScrollViewProxy) {
        if style == .chat { proxy.scrollTo("bottom", anchor: .bottom) }
        else if messages.count > 1, let last = messages.last { proxy.scrollTo(last.id, anchor: .top) }
    }

    private func setStyle(_ v: ConversationStyle) {
        if let i = store.settings.accounts.firstIndex(where: { $0.id == thread.accountId }) { store.settings.accounts[i].style = v }
    }

    private func bodyItems() -> [(MessageRecord, String)] { messages.map { ($0, parsed[$0.id]?.plainText ?? $0.snippet) } }

    private func summarize() async {
        summarizing = true; defer { summarizing = false }
        do { summary = try await AIService.summarizeStructured(bodyItems()) } catch { aiError = error.localizedDescription }
    }

    private func suggest() async {
        suggestions = (try? await AIService.suggestReplies(bodyItems(), myName: account?.displayName ?? "me")) ?? []
    }

    // MARK: header

    /// Subject as the panel title, account and message count under it, actions on the right.
    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(thread.latest.subject.isEmpty ? "(no subject)" : thread.latest.subject)
                    .font(.system(size: 21, weight: .bold)).tracking(-0.3).foregroundStyle(Theme.ink)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true).lineLimit(3)
                HStack(spacing: 7) {
                    if let account, store.accounts.count > 1 { Chip(text: account.label) }
                    Text(metaLine).font(.system(size: 12)).foregroundStyle(Theme.muted)
                    if thread.flagged { Image(systemName: "flag.fill").font(.system(size: 10)).foregroundStyle(accent) }
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                CircleIconButton(systemImage: "archivebox", help: "Archive (E)", size: 30) { Task { await store.archive([thread]) } }
                CircleIconButton(systemImage: "trash", help: "Move to Trash (#)", size: 30) { Task { await store.trash([thread]) } }
                CircleIconButton(systemImage: thread.flagged ? "flag.fill" : "flag", active: thread.flagged, help: thread.flagged ? "Unflag (F)" : "Flag (F)", size: 30) {
                    Task { await store.toggleFlag([thread]) }
                }
                Menu {
                    SnoozeMenu { store.snooze([thread], until: $0) }
                    Divider()
                    Button("Pick Date & Time…") { customSnooze = true }
                } label: { CircleIconLabel(systemImage: "clock", size: 30) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Snooze (H)")
                    .accessibilityLabel("Snooze")
                Menu { moreMenu } label: { CircleIconLabel(systemImage: "ellipsis", size: 30) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More")
                    .accessibilityLabel("More actions")
            }
        }
        .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 14)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
    }

    private var metaLine: String {
        messages.count == 1 ? "1 message" : "\(max(messages.count, thread.count)) messages"
    }

    private var participants: [EmailAddress] {
        var seen = Set<String>(); var out: [EmailAddress] = []
        for m in messages { for a in [m.from] + m.to + m.cc where seen.insert(a.email.lowercased()).inserted { out.append(a) } }
        return out
    }

    @ViewBuilder private var moreMenu: some View {
        if let m = messages.last {
            Button("Reply") { reply(m, all: false) }
            Button("Reply All") { reply(m, all: true) }
            Button("Forward") { forward(m) }
            Divider()
        }
        Button(thread.unread ? "Mark as Read" : "Mark as Unread") { Task { await store.toggleRead([thread]) } }
        Button("Mute Conversation") { Task { await store.mute([thread]) } }
        if let m = latestInbound {
            if !m.listUnsubscribe.isEmpty { Button("Unsubscribe") { Task { await store.unsubscribe(m) } } }
            Button("Block \(m.from.email)") { Task { await store.blockSender(m.from.email) } }
            Button("Report as Spam") { Task { await store.reportSpam([thread]) } }
        }
        Divider()
        if AIService.isEnabled { Button("Summarize") { summaryDismissed = false; Task { await summarize() } } }
        Picker("View as", selection: Binding(get: { style }, set: { v in withAnimation(.snappy) { setStyle(v) } })) { ForEach(ConversationStyle.allCases) { Text($0.label).tag($0) } }
        if let m = messages.last {
            Button("Print…") { if let p = parsed[m.id] { Printer.print(m, p) } }
            Button("Save as .eml…") { saveRaw(m) }
        }
    }

    // MARK: banners

    @ViewBuilder private var banners: some View {
        if !safeOverride, let m = latestInbound, let p = parsed[m.id], let v = Classifier.phishingCheck(from: m.from, headers: p.headers) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("This message may be impersonating \(m.from.name.isEmpty ? m.from.domain : m.from.name).").font(.system(size: 14, weight: .semibold))
                        Text(v.warning + " Don't open its links or reply with passwords, codes or payment details.").font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 14) {
                    Button("Report as Spam") { Task { await store.reportSpam([thread]) } }
                    Button("Block Sender…") { Task { await store.blockSender(m.from.email) } }
                    Spacer()
                    Button("It's Safe") { safeOverride = true }.foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundStyle(.red)
                .padding(.leading, 24)
            }
            .padding(14)
            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.red.opacity(0.2)))
        }
        let cleaned = messages.compactMap { m in parsed[m.id].flatMap { $0.html.isEmpty ? nil : (m, Privacy.clean($0.html)) } }
        let blocked = cleaned.filter { !remoteAllowed($0.0) && $0.1.hasRemoteImages }.map(\.0)
        let trackers = cleaned.reduce(0) { $0 + $1.1.trackersRemoved }
        if !blocked.isEmpty && !isSpamFolder {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield").font(.system(size: 12, weight: .medium)).foregroundStyle(accentText)
                Text("Images blocked" + (trackers > 0 ? " · \(trackers) tracker\(trackers == 1 ? "" : "s") removed" : "")).font(.system(size: 12.5)).foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Button("Load images") { loadImages() }.keyboardShortcut("i", modifiers: [.command, .shift])
                Button("Always from sender") { if let m = blocked.last { store.allowImages(from: m.from.email) }; loadImages() }
            }
            .buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(accentText)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(scheme == .dark ? Color.clear : Theme.fieldFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(scheme == .dark ? Theme.hairline : .clear))
        }
        if let aiError { Text(aiError).font(.caption).foregroundStyle(.secondary) }
        if summarizing && summary == nil {
            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Summarizing…").font(.system(size: 13)).foregroundStyle(.secondary) }
        }
    }

    private var isSpamFolder: Bool { thread.messages.contains { $0.folder == account?.spamFolder } }
    private func loadImages() { allowRemoteFor.formUnion(messages.map(\.id)) }
    private func remoteAllowed(_ m: MessageRecord) -> Bool {
        if isSpamFolder { return false }
        return allowRemoteFor.contains(m.id) || store.settings.loadRemoteImages || store.settings.allowedImageSenders.contains(m.from.email.lowercased()) || m.isFromMe
    }

    private func summaryCard(_ s: AISummary) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkle").font(.system(size: 14, weight: .semibold)).foregroundStyle(accent).frame(width: 16).padding(.top, 2)
            VStack(alignment: .leading, spacing: 8) {
                Text(s.text).font(.system(size: 13)).lineSpacing(3).foregroundStyle(Theme.ink2)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                ForEach(s.actions, id: \.self) { a in
                    Label { Text(a).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.ink) } icon: { Image(systemName: "checkmark.circle").foregroundStyle(accent) }
                }
            }
            Spacer(minLength: 0)
            Button { summaryDismissed = true } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.faint) }
                .buttonStyle(.plain).help("Hide summary")
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(scheme == .dark ? Color.clear : Theme.fieldFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(scheme == .dark ? Theme.hairline : .clear))
    }

    // MARK: chat style

    @ViewBuilder
    private func bubble(_ m: MessageRecord) -> some View {
        let p = parsed[m.id]
        let mine = m.isFromMe
        let designed = p.map { !$0.html.isEmpty && Privacy.isDesignedCached($0.html) } ?? false
        let hasQuoted = p.map { HTMLText.stripQuoted($0.plainText).count < $0.plainText.trimmingCharacters(in: .whitespacesAndNewlines).count - 20 } ?? false
        let continuation = isContinuation(m)
        let code = mine ? nil : p.flatMap { p -> String? in
            if m.category == .promos || Classifier.isConversation(subject: m.subject, inReplyTo: m.inReplyTo, headers: p.headers) { return nil }
            return Classifier.oneTimeCode(subject: m.subject, text: p.plainText)
        }
        HStack(alignment: .top, spacing: 10) {
            if !mine {
                // One avatar per run of messages from the same sender.
                Group { if continuation { Color.clear } else { AvatarView(address: m.from, size: 28) } }
                    .frame(width: 28, height: 28).padding(.top, 19)
            }
            VStack(alignment: mine ? .trailing : .leading, spacing: 5) {
                if !continuation {
                    Menu { messageMenu(m) } label: {
                        HStack(spacing: 4) {
                            Text(mine ? "You" : m.from.display).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Theme.ink2)
                            Text("· " + shortTime(m) + (mine ? "" : " · to \(recipientLabel(m))")).font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                            if mine { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(accentText) }
                            else { Image(systemName: "chevron.down").font(.system(size: 7.5, weight: .semibold)).foregroundStyle(Theme.muted) }
                        }
                        .padding(.horizontal, 4)
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                    .help(m.date.formatted(date: .complete, time: .shortened))
                }
                Group {
                    if let p {
                        if designed || showQuoted.contains(m.id) {
                            HTMLBody(message: m, parsed: p, allowRemote: remoteAllowed(m))
                                .padding(designed ? 0 : 14)
                                .frame(maxWidth: 640)
                                .background(Theme.bubbleIn(scheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.stroke(scheme)))
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        } else {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(chatText(p)).font(.system(size: 13.5)).lineSpacing(2).textSelection(.enabled)
                                    .foregroundStyle(mine ? AnyShapeStyle(Color.white) : AnyShapeStyle(Theme.ink))
                                if !p.visibleAttachments.filter { !$0.mimeType.hasPrefix("text/calendar") && !$0.filename.lowercased().hasSuffix(".ics") }.isEmpty { attachments(p.visibleAttachments.filter { !$0.mimeType.hasPrefix("text/calendar") && !$0.filename.lowercased().hasSuffix(".ics") }, onDark: mine) }
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(mine ? AnyShapeStyle(accentDeep) : AnyShapeStyle(Theme.bubbleIn(scheme)), in: BubbleShape(mine: mine))
                            .overlay(BubbleShape(mine: mine).stroke(mine ? Color.white.opacity(scheme == .dark ? 0.08 : 0) : scheme == .dark ? Color.white.opacity(0.045) : .clear))
                        }
                    } else {
                        Text(m.snippet.isEmpty ? "Loading…" : m.snippet).font(.system(size: 13.5)).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(Theme.bubbleIn(scheme), in: BubbleShape(mine: mine))
                    }
                }
                .frame(maxWidth: 560, alignment: mine ? .trailing : .leading)
                .contextMenu { messageMenu(m) }
                if let code { CodeCard(code: code, store: store) }
                if hasQuoted && !designed {
                    Button { showQuoted.formSymmetricDifference([m.id]) } label: {
                        Image(systemName: "ellipsis").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted)
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .overlay(Capsule().strokeBorder(Theme.stroke(scheme), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain).help("Show quoted text").accessibilityLabel(showQuoted.contains(m.id) ? "Hide quoted text" : "Show quoted text")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(.top, continuation ? -12 : 0)
    }

    /// Same sender as the message above, within 30 minutes: no repeated avatar or name line.
    private func isContinuation(_ m: MessageRecord) -> Bool {
        guard let i = messages.firstIndex(where: { $0.id == m.id }), i > 0 else { return false }
        let prev = messages[i - 1]
        let same = prev.isFromMe == m.isFromMe && prev.from.email.lowercased() == m.from.email.lowercased()
        return same && m.date.timeIntervalSince(prev.date) < 1800
    }

    private func shortTime(_ m: MessageRecord) -> String {
        let cal = Calendar.current
        if Date().timeIntervalSince(m.date) < 90 { return "Just now" }
        if cal.isDateInToday(m.date) { return m.date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(m.date) { return "Yesterday " + m.date.formatted(date: .omitted, time: .shortened) }
        return m.date.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    private func timeLabel(_ m: MessageRecord) -> String {
        let cal = Calendar.current
        if Date().timeIntervalSince(m.date) < 90 { return "Just now" }
        if cal.isDateInToday(m.date) { return "Today " + m.date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(m.date) { return "Yesterday " + m.date.formatted(date: .omitted, time: .shortened) }
        return m.date.formatted(date: .abbreviated, time: .shortened)
    }

    private func recipientLabel(_ m: MessageRecord) -> String {
        let mine = Set(account?.allAddresses ?? [])
        if m.to.contains(where: { mine.contains($0.email.lowercased()) }) { return m.to.count + m.cc.count > 1 ? "me +\(m.to.count + m.cc.count - 1)" : "me" }
        return m.to.first?.display ?? "me"
    }

    private static let chatTextCache = NSCache<NSString, ChatTextBox>()
    final class ChatTextBox { let value: AttributedString; init(_ v: AttributedString) { value = v } }
    private static let linkDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Link detection is expensive; bubbles re-render often, so memoize.
    private func chatText(_ p: ParsedMessage) -> AttributedString {
        let key = p.plainText as NSString
        if let hit = Self.chatTextCache.object(forKey: key) { return hit.value }
        let stripped = HTMLText.stripQuoted(p.plainText)
        let text = stripped.isEmpty ? p.plainText : stripped
        var a = AttributedString(text)
        if let det = Self.linkDetector {
            for match in det.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let r = Range(match.range, in: text), let ar = Range(r, in: a), let url = match.url { a[ar].link = url; a[ar].underlineStyle = .single }
            }
        }
        Self.chatTextCache.setObject(ChatTextBox(a), forKey: key)
        return a
    }

    // MARK: classic style

    /// Classic layout: sender line, then the body indented under the name (older messages collapse to a snippet).
    @ViewBuilder
    private func classicMessage(_ m: MessageRecord) -> some View {
        let isLast = m.id == messages.last?.id
        let expanded = isLast || !m.seen || expandedClassic.contains(m.id)
        VStack(alignment: .leading, spacing: 14) {
            if m.id != messages.first?.id { Rectangle().fill(Theme.hairline).frame(height: 1).padding(.bottom, 4) }
            HStack(alignment: .center, spacing: 12) {
                AvatarView(address: m.from, size: 38)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(m.from.display).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                        Text(m.from.email).font(.system(size: 12.5)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                    Text(expanded ? "to " + recipientLine(m) : m.snippet)
                        .font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(timeLabel(m)).font(.system(size: 12)).foregroundStyle(Theme.faint)
                Menu { messageMenu(m) } label: { Image(systemName: "ellipsis").font(.system(size: 12)).foregroundStyle(Theme.faint).frame(width: 20, height: 20) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
            .contentShape(Rectangle())
            .onTapGesture { if !isLast { expandedClassic.formSymmetricDifference([m.id]) } }
            if expanded, let p = parsed[m.id] {
                VStack(alignment: .leading, spacing: 14) {
                    HTMLBody(message: m, parsed: p, allowRemote: remoteAllowed(m))
                    if !p.visibleAttachments.filter { !$0.mimeType.hasPrefix("text/calendar") && !$0.filename.lowercased().hasSuffix(".ics") }.isEmpty { attachments(p.visibleAttachments.filter { !$0.mimeType.hasPrefix("text/calendar") && !$0.filename.lowercased().hasSuffix(".ics") }, onDark: false) }
                }
                .padding(.leading, 50)
            }
        }
    }

    private func recipientLine(_ m: MessageRecord) -> String {
        let to = m.to.map { $0.name.isEmpty ? $0.email : $0.name }
        let cc = m.cc.map { $0.name.isEmpty ? $0.email : $0.name }
        return to.joined(separator: ", ") + (cc.isEmpty ? "" : "  cc " + cc.joined(separator: ", "))
    }

    // MARK: shared bits

    @ViewBuilder private func messageMenu(_ m: MessageRecord) -> some View {
        Button("Reply") { reply(m, all: false) }
        Button("Reply All") { reply(m, all: true) }
        Button("Forward") { forward(m) }
        Divider()
        Button(showQuoted.contains(m.id) ? "Show as Bubble" : "Show Original") { showQuoted.formSymmetricDifference([m.id]) }
        Button(m.seen ? "Mark as Unread" : "Mark as Read") { Task { await store.setSeen([m], !m.seen) } }
        Button("Copy Sender Address") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(m.from.email, forType: .string); Sounds.play(.copy) }
        Divider()
        Text("From: \(m.from.formatted)")
        Text("To: \(m.to.map(\.formatted).joined(separator: ", "))")
        Text(m.date.formatted(date: .complete, time: .standard))
    }

    private func attachments(_ atts: [MIMEPartAttachment], onDark: Bool) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(atts) { a in
                    HStack(spacing: 12) {
                        if a.mimeType.hasPrefix("image/"), let img = NSImage(data: a.data) {
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill).frame(width: 34, height: 40).clipShape(RoundedRectangle(cornerRadius: 5))
                        } else {
                            let ext = (a.filename as NSString).pathExtension.uppercased()
                            Text(ext.isEmpty ? "FILE" : String(ext.prefix(4))).font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(onDark ? AnyShapeStyle(onAccent) : AnyShapeStyle(Theme.ink2))
                                .frame(width: 32, height: 38)
                                .background(onDark ? onAccent.opacity(0.15) : scheme == .dark ? Color.clear : Theme.tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(scheme == .dark && !onDark ? Color.white.opacity(0.08) : .clear))
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(a.filename).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Text(ByteCountFormatter.string(fromByteCount: Int64(a.data.count), countStyle: .file)).font(.system(size: 11.5))
                                .foregroundStyle(onDark ? AnyShapeStyle(onAccent.opacity(0.7)) : AnyShapeStyle(Theme.faint))
                        }
                        .frame(maxWidth: 180, alignment: .leading)
                    }
                    .padding(.leading, 10).padding(.trailing, 14).padding(.vertical, 10)
                    .foregroundStyle(onDark ? AnyShapeStyle(onAccent) : AnyShapeStyle(Theme.ink))
                    .background(onDark ? onAccent.opacity(0.18) : scheme == .dark ? Theme.fieldFill : Theme.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(onDark ? .clear : scheme == .dark ? Theme.hairline : Theme.pillStroke))
                    .contentShape(Rectangle())
                    .onTapGesture { quickLookURL = tempFile(a) }
                    .contextMenu {
                        Button("Quick Look") { quickLookURL = tempFile(a) }
                        Button("Open") { if let u = tempFile(a) { NSWorkspace.shared.open(u) } }
                        Button("Save to Downloads") { save(a) }
                    }
                    .draggable(tempFile(a) ?? URL(fileURLWithPath: "/dev/null"))
                }
            }
        }
    }

    private func tempFile(_ a: MIMEPartAttachment) -> URL? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("att-\(a.id.uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Per-attachment temp folder: reuse the copy if it's already there.
        let u = dir.appendingPathComponent(SafeFile.basename(a.filename), isDirectory: false)
        if FileManager.default.fileExists(atPath: u.path) { return u }
        return (try? SafeFile.writeUnique(a.data, named: a.filename, in: dir)) ?? u
    }

    private func save(_ a: MIMEPartAttachment) {
        let dl = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        guard let u = try? SafeFile.writeUnique(a.data, named: a.filename, in: dl) else { NSSound.beep(); return }
        NSWorkspace.shared.activateFileViewerSelecting([u])
    }

    private func saveRaw(_ m: MessageRecord) {
        guard let raw = store.db.raw(for: m.id) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (m.subject.isEmpty ? "message" : m.subject.replacingOccurrences(of: "/", with: "-")) + ".eml"
        if panel.runModal() == .OK, let u = panel.url { try? raw.write(to: u) }
    }

    private func reply(_ m: MessageRecord, all: Bool) { store.compose(store.replyDraft(to: m, parsed: parsed[m.id], all: all)) }
    private func forward(_ m: MessageRecord) { store.compose(store.forwardDraft(of: m, parsed: parsed[m.id])) }

    private func quickDraft() -> OutgoingDraft? {
        guard let target = messages.last(where: { !$0.isFromMe }) ?? messages.last else { return nil }
        return store.replyDraft(to: target, parsed: parsed[target.id], all: true)
    }
}

/// Suggested replies and the reply box, docked at the bottom of the conversation panel.
struct ComposerBar: View {
    var store: MailStore
    var thread: ThreadSummary
    var recipientName: String
    @Binding var suggestions: [String]
    var makeDraft: () -> OutgoingDraft?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.onAccent) private var onAccent
    @Environment(\.accentFill) private var accentFill
    @State private var text = ""
    @State private var files: [URL] = []
    @State private var fromOverride: (UUID, String)?
    @State private var customSendAt = false
    @FocusState private var focused: Bool

    private var fromAccount: Account? { store.account(fromOverride?.0 ?? thread.accountId) }
    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !files.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !suggestions.isEmpty && text.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles").font(.system(size: 11, weight: .medium)).foregroundStyle(accent).padding(.leading, 6)
                        ForEach(suggestions, id: \.self) { s in
                            Button { text = s; focused = true } label: {
                                Text(s).lineLimit(1).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                                    .padding(.horizontal, 11).frame(height: 26)
                                    .background(Theme.pillFill, in: Capsule())
                                    .overlay(Capsule().strokeBorder(Theme.pillStroke))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                if !files.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(files, id: \.self) { u in
                            HStack(spacing: 4) {
                                Image(systemName: "paperclip").font(.system(size: 10))
                                Text(u.lastPathComponent).font(.system(size: 12)).lineLimit(1)
                                Button { files.removeAll { $0 == u } } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Theme.faint)
                            }
                            .foregroundStyle(Theme.ink2)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(Theme.tint2, in: Capsule())
                        }
                    }
                }
                TextField("Reply to \(recipientName)…", text: $text, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 13.5))
                    .lineLimit(1...10)
                    .focused($focused)
                    .padding(.vertical, 4).padding(.horizontal, 4)
                    .frame(minHeight: 30, alignment: .topLeading)
                    .onKeyPress(.return, phases: .down) { press in
                        if press.modifiers.contains(.command) { send(); return .handled }
                        return .ignored
                    }
                HStack(spacing: 2) {
                    Button { pickFiles() } label: { icon("paperclip") }.buttonStyle(.plain).help("Attach files").accessibilityLabel("Attach files")
                    Button { expand() } label: { icon("textformat") }.buttonStyle(.plain).help("Open full composer (formatting, Cc/Bcc)").accessibilityLabel("Open full composer")
                    Menu {
                        ForEach([SnoozeChoice.laterToday, .thisEvening, .tomorrow, .nextWeek]) { c in
                            Button("Send \(c.label) — \(c.subtitle)") { send(at: c.date) }
                        }
                        Divider()
                        Button("Pick Date & Time…") { customSendAt = true }
                    } label: { icon("clock") }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Send later")
                        .accessibilityLabel("Send later")
                    Spacer(minLength: 8)
                    if let a = fromAccount, store.accounts.count > 1 || !a.aliases.isEmpty {
                        Menu {
                            ForEach(store.accounts) { acct in
                                Button("\(acct.label) <\(acct.email)>") { fromOverride = (acct.id, acct.email) }
                                ForEach(acct.aliases) { al in Button("\(acct.label) <\(al.email)>") { fromOverride = (acct.id, al.email) } }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(String(a.label.prefix(1)).uppercased()).font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.ink2)
                                    .frame(width: 16, height: 16)
                                    .background(scheme == .dark ? Color.clear : Theme.tint2, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.edge))
                                Text(a.label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.ink2)
                            }
                            .padding(.leading, 5).padding(.trailing, 9).frame(height: 26)
                            .background(Theme.pillFill, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.pillStroke))
                        }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Send from")
                        .accessibilityLabel("Send from \(a.label)")
                    }
                    Text("⌘↩").font(.system(size: 11)).foregroundStyle(Theme.faint).padding(.horizontal, 6)
                    Button { send() } label: {
                        Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(onAccent)
                            .frame(width: 30, height: 30)
                            .background(accentFill.opacity(canSend ? 1 : 0.4), in: Circle())
                            .shadow(color: scheme == .dark && canSend ? accent.opacity(0.35) : .clear, radius: 6, y: 2)
                    }
                    .buttonStyle(.plain).disabled(!canSend).help("Send (⌘↩)").accessibilityLabel("Send")
                    .keyboardShortcut(.return, modifiers: .command)
                }
            }
            .padding(.leading, 10).padding(.trailing, 8).padding(.top, 8).padding(.bottom, 8)
            .background(Theme.composerFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(focused ? accent.opacity(0.45) : Theme.composerStroke))
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
        }
        .sheet(isPresented: $customSendAt) { DatePickerSheet(title: "Send later…", action: "Schedule") { send(at: $0) } }
        .onChange(of: thread.id) { text = ""; files = []; fromOverride = nil }
        .dropDestination(for: URL.self) { urls, _ in files += urls; return true }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 13)).foregroundStyle(Theme.muted)
            .frame(width: 28, height: 28).contentShape(Rectangle())
    }

    private func draft() -> OutgoingDraft? {
        guard var d = makeDraft() else { return nil }
        if let f = fromOverride { d.accountId = f.0; d.fromEmail = f.1 }
        d.plain = text + d.plain
        d.html = HTMLText.fromPlain(d.plain)
        d.attachments = files
        return d
    }

    private func send(at date: Date? = nil) {
        guard canSend, var d = draft() else { return }
        d.sendAt = date
        store.queueSend(d)
        text = ""; files = []; suggestions = []
    }

    private func expand() {
        guard var d = draft() else { return }
        d.html = ""
        store.compose(d)
        text = ""; files = []
    }

    private func pickFiles() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false
        if p.runModal() == .OK { files += p.urls }
    }
}

/// Sign-in code from a message, large, with a Copy button.
struct CodeCard: View {
    var code: String
    var store: MailStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accentFill) private var accentFill
    @Environment(\.onAccent) private var onAccent
    @Environment(\.accent) private var accent
    var body: some View {
        let copied = store.copiedCodes.contains(code)
        HStack(spacing: 18) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Sign-in code").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
                Text(ThreadRow.grouped(code)).font(.system(size: 26, weight: .semibold, design: .monospaced)).tracking(2)
                    .foregroundStyle(Theme.ink).textSelection(.enabled)
            }
            Spacer(minLength: 12)
            Button {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string)
                Sounds.play(.copy)
                store.copiedCodes.insert(code)
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(onAccent)
                    .padding(.horizontal, 13).frame(height: 30)
                    .background(accentFill, in: Capsule())
                    .shadow(color: scheme == .dark ? accent.opacity(0.35) : .clear, radius: 6, y: 2)
            }
            .buttonStyle(.plain).keyboardShortcut("c", modifiers: [.command, .shift]).help("Copy code (⇧⌘C)")
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: 360)
        .background(scheme == .dark ? Theme.fieldFill : Theme.cardFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(scheme == .dark ? Theme.hairline : Theme.pillStroke))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Sign-in code \(code.map(String.init).joined(separator: " "))")
    }
}

/// Chat bubble: rounded, with a tighter corner on the sender's side.
struct BubbleShape: InsettableShape {
    var mine: Bool
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let big: CGFloat = 18, small: CGFloat = 6
        return Path(roundedRect: r, cornerRadii: RectangleCornerRadii(topLeading: big, bottomLeading: mine ? big : small, bottomTrailing: mine ? small : big, topTrailing: big), style: .continuous)
    }
    func inset(by amount: CGFloat) -> BubbleShape { var b = self; b.inset += amount; return b }
}

/// HTML body with privacy cleaning applied.
struct HTMLBody: View {
    var message: MessageRecord
    var parsed: ParsedMessage
    var allowRemote: Bool
    @State private var height: CGFloat = 60

    var body: some View {
        let c = HTMLBody.content(parsed)
        MessageWebView(html: c.html, allowRemote: allowRemote, designed: c.designed, inlineImages: c.inline, contentID: message.id, height: $height)
            .frame(height: max(height, 30))
    }

    /// What the web view shows for a message (also used to pre-render the next email).
    static func content(_ parsed: ParsedMessage) -> (html: String, designed: Bool, inline: [String: Data]) {
        let html = parsed.html.isEmpty ? HTMLText.fromPlain(parsed.text) : Privacy.clean(parsed.html).html
        let inline = Dictionary(parsed.attachments.compactMap { a in a.contentId.map { ($0, a.data) } }, uniquingKeysWith: { a, _ in a })
        return (html, !parsed.html.isEmpty && Privacy.isDesignedCached(parsed.html), inline)
    }
}

struct InviteCard: View {
    var invite: CalendarInvite
    var message: MessageRecord
    var store: MailStore
    @State private var added = false
    @State private var responded: CalendarInvite.Response?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accent) private var accent
    @Environment(\.accentText) private var accentText
    @Environment(\.accentFill) private var accentFill
    @Environment(\.onAccent) private var onAccent

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 1) {
                Text(invite.start?.formatted(.dateTime.month(.abbreviated)).uppercased() ?? "").font(.system(size: 10, weight: .bold)).foregroundStyle(accentText)
                Text(invite.start?.formatted(.dateTime.day()) ?? "?").font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .frame(width: 50, height: 54)
            .background(scheme == .dark ? Color.clear : Theme.cardFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(scheme == .dark ? Color.white.opacity(0.09) : Theme.pillStroke))
            VStack(alignment: .leading, spacing: 4) {
                Text(invite.summary).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                if let s = invite.start {
                    Text(invite.allDay ? s.formatted(date: .complete, time: .omitted) : "\(s.formatted(date: .abbreviated, time: .shortened)) – \(invite.end?.formatted(date: .omitted, time: .shortened) ?? "")")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.ink2)
                }
                if !invite.location.isEmpty { Label(invite.location, systemImage: "mappin.and.ellipse").font(.system(size: 12)).foregroundStyle(Theme.muted) }
                if !invite.attendees.isEmpty {
                    Text(invite.attendees.prefix(6).map(\.display).joined(separator: ", ") + (invite.attendees.count > 6 ? " +\(invite.attendees.count - 6)" : ""))
                        .font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(2)
                }
                if invite.method.uppercased() == "REQUEST" {
                    HStack(spacing: 6) {
                        ForEach([CalendarInvite.Response.accepted, .tentative, .declined], id: \.self) { r in
                            Button {
                                responded = r
                                Task { await store.respond(to: invite, message: message, response: r) }
                            } label: {
                                Text(r == .accepted ? "Accept" : r == .tentative ? "Maybe" : "Decline")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(responded == r ? onAccent : Theme.ink2)
                                    .padding(.horizontal, 12).frame(height: 26)
                                    .background(responded == r ? accentFill : scheme == .dark ? Color.clear : Theme.tint, in: Capsule())
                                    .overlay(Capsule().strokeBorder(responded == r ? .clear : Theme.edge))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(responded == r ? .isSelected : [])
                        }
                        Button { addToCalendar() } label: {
                            Label(added ? "Added" : "Add to Calendar", systemImage: added ? "checkmark" : "calendar.badge.plus")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(accentText)
                                .padding(.horizontal, 10).frame(height: 26)
                        }
                        .buttonStyle(.plain).disabled(added)
                    }
                    .padding(.top, 6)
                }
            }
            Spacer()
        }
        .padding(14)
        .background(scheme == .dark ? Theme.fieldFill : Theme.fieldFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(scheme == .dark ? Theme.hairline : .clear))
    }

    private func addToCalendar() {
        let ek = EKEventStore()
        ek.requestWriteOnlyAccessToEvents { granted, _ in
            guard granted else { return }
            let e = EKEvent(eventStore: ek)
            e.title = invite.summary
            e.startDate = invite.start ?? Date()
            e.endDate = invite.end ?? e.startDate.addingTimeInterval(3600)
            e.isAllDay = invite.allDay
            e.location = invite.location
            e.calendar = ek.defaultCalendarForNewEvents
            try? ek.save(e, span: .thisEvent)
            DispatchQueue.main.async { added = true }
        }
    }
}

@MainActor
enum Printer {
    static func print(_ m: MessageRecord, _ p: ParsedMessage) {
        let header = "<p><b>From:</b> \(HTMLText.escape(m.from.formatted))<br><b>To:</b> \(HTMLText.escape(m.to.map(\.formatted).joined(separator: ", ")))<br><b>Date:</b> \(m.date.formatted())<br><b>Subject:</b> \(HTMLText.escape(m.subject))</p><hr>"
        let html = header + (p.html.isEmpty ? HTMLText.fromPlain(p.text) : Privacy.clean(p.html).html)
        guard let attr = NSAttributedString(html: Data(html.utf8), options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil) else { return }
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 540, height: 800))
        tv.textStorage?.setAttributedString(attr)
        tv.sizeToFit()
        let info = NSPrintInfo.shared
        info.horizontalPagination = .fit
        info.isVerticallyCentered = false
        NSPrintOperation(view: tv, printInfo: info).run()
    }
}
