import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Onglet « Chat » & Sessions de Discussion Instantanée @viplemail.fr

public struct MailChatView: View {
    @EnvironmentObject private var vm: VipleMailViewModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL
    @State private var searchQuery: String = ""
    @State private var isShowingNewChatSheet: Bool = false
    @State private var newChatAddress: String = ""
    @State private var newChatDefaultDomain: String = "viplemail.fr"

    public init() {}

    private var vipleMailContacts: [VipleMailContact] {
        vm.contacts.filter {
            let em = $0.contactEmail.lowercased()
            return em.hasSuffix("@viplemail.fr") || em.hasSuffix("@cenelis.com")
        }
    }

    private var filteredSessions: [VipleChatSession] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return vm.chatSessions }
        return vm.chatSessions.filter {
            $0.peerDisplayName.lowercased().contains(q) ||
            $0.peerEmail.lowercased().contains(q) ||
            $0.lastMessageSnippet.lowercased().contains(q)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            chatHeaderBar

            if !vm.isChatMeAppInstalled {
                installChatMeBanner
            }

            if !vipleMailContacts.isEmpty && searchQuery.isEmpty {
                quickVipleContactsStrip
            }

            if filteredSessions.isEmpty {
                emptyChatStateView
            } else {
                List {
                    ForEach(filteredSessions) { session in
                        Button {
                            vm.openChatSession(session)
                        } label: {
                            chatSessionRow(session)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                Task {
                                    await vm.deleteChatSession(session)
                                }
                            } label: {
                                Label("Supprimer", systemImage: "trash.fill")
                            }

                            Button {
                                vm.presentComposer(.newMail(to: session.peerEmail, forceMail: true))
                            } label: {
                                Label("Mail", systemImage: "envelope.fill")
                            }
                            .tint(VipleMailPalette.primary)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(VipleMailPalette.background)
                .refreshable {
                    await vm.refreshChatSessions()
                }
            }
        }
        .background(VipleMailPalette.background)
        .sheet(isPresented: $isShowingNewChatSheet) {
            newChatStartSheet
        }
        .task {
            await vm.refreshChatSessions()
        }
    }

    // MARK: - En-tête Onglet Chat

    private var chatHeaderBar: some View {
        let compact = VipleMailLayout.isCompactPhone
        return VStack(spacing: compact ? 8 : 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Viple ChatMe")
                        .font(.system(size: compact ? 19 : 22, weight: .black, design: .rounded))
                        .foregroundStyle(VipleMailPalette.ink)
                        .lineLimit(1)
                    Text("Discussions synchronisées avec ChatMe")
                        .font(.system(size: compact ? 11 : 12, weight: .medium))
                        .foregroundStyle(VipleMailPalette.inkSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }

                Spacer(minLength: 4)

                Button {
                    newChatAddress = ""
                    newChatDefaultDomain = vm.currentEmail.lowercased().hasSuffix("@cenelis.com") ? "cenelis.com" : "viplemail.fr"
                    isShowingNewChatSheet = true
                } label: {
                    Label("Nouveau chat", systemImage: "plus.bubble.fill")
                        .font(.system(size: compact ? 12 : 13, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(.white)
                        .padding(.horizontal, compact ? 11 : 13)
                        .padding(.vertical, compact ? 7 : 8)
                        .background(Capsule().fill(VipleMailPalette.primary))
                }
            }

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(VipleMailPalette.primary)
                TextField(
                    "Rechercher une discussion Viple / Cenelis…",
                    text: $searchQuery,
                    prompt: VipleMailPalette.prompt("Rechercher une discussion Viple / Cenelis…", scheme: colorScheme)
                )
                    .font(.system(size: 14.5))
                    .vipleMailTextInput()
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(VipleMailPalette.inkMuted)
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(VipleMailPalette.resolvedSurfaceSubtle(for: colorScheme))
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(VipleMailPalette.surface)
    }

    private var installChatMeBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "bell.badge.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(VipleMailPalette.primary))

            Text("Pour recevoir les notifications, installer ChatMe")
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(VipleMailPalette.ink)
                .lineLimit(2)

            Spacer(minLength: 4)

            Button {
                #if canImport(UIKit)
                if let storeUrl = URL(string: "livriastore://app/com.viplenetwork.chatme"),
                   UIApplication.shared.canOpenURL(storeUrl) {
                    openURL(storeUrl)
                    return
                }
                #endif
                if let webUrl = URL(string: "https://chatme.viplenetwork.com") {
                    openURL(webUrl)
                }
            } label: {
                Text("Installer")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(VipleMailPalette.primary))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(VipleMailPalette.primary.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .stroke(VipleMailPalette.primary.opacity(0.25), lineWidth: 1)
                )
        )
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var quickVipleContactsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 14) {
                ForEach(vipleMailContacts.prefix(12)) { contact in
                    Button {
                        Task {
                            await vm.startOrOpenChat(with: contact.contactEmail)
                        }
                    } label: {
                        VStack(spacing: 5) {
                            VipleMailAvatarView(
                                name: contact.displayName,
                                email: contact.contactEmail,
                                avatarUrl: vm.resolveAvatarUrl(for: contact.contactEmail, explicitUrl: contact.avatarUrl),
                                size: 46,
                                isVip: contact.isFavorite
                            )
                            Text(contact.displayName.split(separator: " ").first.map(String.init) ?? contact.displayName)
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(VipleMailPalette.ink)
                                .lineLimit(1)
                                .frame(width: 64)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(VipleMailPalette.surface.opacity(0.75))
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    private func chatSessionRow(_ session: VipleChatSession) -> some View {
        let isSentByMe = session.lastSenderEmail.lowercased() == vm.effectiveChatMailboxEmail.lowercased()
            || session.lastSenderEmail.lowercased() == vm.currentEmail.lowercased()
        let savedDraft = VipleBetaStore.shared.isEnabled(.f058)
            ? (VipleBetaStore.shared.chatAutoDraftBySession[session.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        let previewText: String = {
            if !savedDraft.isEmpty {
                return "✏️ Brouillon : \(savedDraft)"
            }
            if session.lastMessageSnippet.isEmpty {
                return "Nouvelle discussion instantanée"
            }
            return isSentByMe ? "Vous : \(session.lastMessageSnippet)" : session.lastMessageSnippet
        }()

        return HStack(spacing: 12) {
            VipleMailAvatarView(
                name: session.peerDisplayName,
                email: session.peerEmail,
                avatarUrl: vm.resolveAvatarUrl(for: session.peerEmail, explicitUrl: session.peerAvatarUrl),
                size: 50,
                isVip: session.isVipPeer,
                isUnread: session.unreadCount > 0
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(session.peerDisplayName)
                        .font(.system(size: 15.5, weight: session.unreadCount > 0 ? .black : .bold, design: .rounded))
                        .foregroundStyle(VipleMailPalette.ink)
                        .lineLimit(1)

                    Spacer()

                    Text(session.formattedRelativeDate)
                        .font(.system(size: 12, weight: session.unreadCount > 0 ? .bold : .medium, design: .rounded))
                        .foregroundStyle(session.unreadCount > 0 ? VipleMailPalette.primary : VipleMailPalette.inkMuted)
                }

                Text(session.displaySubtitle)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(VipleMailPalette.primary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text(previewText)
                        .font(.system(size: 13.5, weight: session.unreadCount > 0 ? .semibold : .regular))
                        .foregroundStyle(session.unreadCount > 0 ? VipleMailPalette.ink : VipleMailPalette.inkSecondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if session.unreadCount > 0 {
                        Text("\(session.unreadCount)")
                            .font(.system(size: 11, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(VipleMailPalette.primary))
                    }
                }
            }
        }
        .vipleMailCard(cornerRadius: 18, padding: 13)
    }

    private var emptyChatStateView: some View {
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                Circle()
                    .fill(VipleMailPalette.primary.opacity(0.12))
                    .frame(width: 82, height: 82)
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(VipleMailPalette.primary)
            }
            Text("Aucune discussion pour le moment")
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(VipleMailPalette.ink)
            Text("Lorsque vous écrivez à une adresse @viplemail.fr ou @cenelis.com en mode « Chat », votre conversation instantanée s'affiche ici.")
                .font(.system(size: 13.5))
                .foregroundStyle(VipleMailPalette.inkSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)

            Button {
                newChatAddress = ""
                newChatDefaultDomain = vm.currentEmail.lowercased().hasSuffix("@cenelis.com") ? "cenelis.com" : "viplemail.fr"
                isShowingNewChatSheet = true
            } label: {
                Label("Démarrer un Chat Viple / Cenelis", systemImage: "plus.bubble.fill")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 11)
                    .background(Capsule().fill(VipleMailPalette.heroGradient))
            }
            Spacer()
        }
    }

    private var newChatStartSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Destinataire @viplemail.fr ou @cenelis.com")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(VipleMailPalette.inkSecondary)

                HStack(spacing: 8) {
                    Image(systemName: "at")
                        .foregroundStyle(VipleMailPalette.primary)
                    TextField(
                        "identifiant, nom@viplemail.fr ou agent@cenelis.com",
                        text: $newChatAddress,
                        prompt: VipleMailPalette.prompt("identifiant, nom@viplemail.fr ou agent@cenelis.com", scheme: colorScheme)
                    )
                        .vipleMailTextInput()
                        .textInputAutocapitalization(.never)
                        .keyboardType(.emailAddress)
                        .autocorrectionDisabled()
                }
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 13).fill(VipleMailPalette.resolvedSurface(for: colorScheme)))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(VipleMailPalette.border, lineWidth: 1))

                HStack(spacing: 8) {
                    ForEach(["viplemail.fr", "cenelis.com"], id: \.self) { dom in
                        let selected = newChatAddress.lowercased().hasSuffix("@\(dom)")
                            || (!newChatAddress.contains("@") && newChatDefaultDomain == dom)
                        Button {
                            newChatDefaultDomain = dom
                            let local = newChatAddress.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "@").first.map(String.init) ?? ""
                            if !local.isEmpty {
                                newChatAddress = "\(local.lowercased())@\(dom)"
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: dom == "cenelis.com" ? "checkmark.seal.fill" : "envelope.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                Text("@\(dom)")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                            }
                            .foregroundStyle(selected ? .white : VipleMailPalette.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(selected ? VipleMailPalette.primary : VipleMailPalette.primary.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }

                Button {
                    var clean = newChatAddress.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    guard !clean.isEmpty else { return }
                    if !clean.contains("@") {
                        clean = "\(clean)@\(newChatDefaultDomain)"
                    }
                    guard clean.hasSuffix("@viplemail.fr") || clean.hasSuffix("@cenelis.com") else {
                        vm.showToast("Le Chat instantané est réservé aux adresses @viplemail.fr et @cenelis.com.")
                        return
                    }
                    isShowingNewChatSheet = false
                    Task {
                        await vm.startOrOpenChat(with: clean)
                    }
                } label: {
                    Text("Ouvrir la session de Chat")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14).fill(VipleMailPalette.heroGradient))
                }

                if !vipleMailContacts.isEmpty {
                    Text("VOS CONTACTS VIPLE & CENELIS")
                        .font(.system(size: 11, weight: .black, design: .rounded))
                        .foregroundStyle(VipleMailPalette.inkMuted)
                        .padding(.top, 6)

                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(vipleMailContacts) { c in
                                Button {
                                    isShowingNewChatSheet = false
                                    Task {
                                        await vm.startOrOpenChat(with: c.contactEmail)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        VipleMailAvatarView(
                                            name: c.displayName,
                                            email: c.contactEmail,
                                            avatarUrl: vm.resolveAvatarUrl(for: c.contactEmail, explicitUrl: c.avatarUrl),
                                            size: 38,
                                            isVip: c.isFavorite
                                        )
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(c.displayName)
                                                .font(.system(size: 14.5, weight: .bold))
                                                .foregroundStyle(VipleMailPalette.ink)
                                            Text(c.contactEmail)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(VipleMailPalette.primary)
                                        }
                                        Spacer()
                                        Image(systemName: "bubble.right.fill")
                                            .foregroundStyle(VipleMailPalette.primary)
                                    }
                                    .padding(11)
                                    .background(RoundedRectangle(cornerRadius: 13).fill(VipleMailPalette.surface))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Spacer()
            }
            .padding(20)
            .background(VipleMailPalette.background)
            .navigationTitle("Nouvelle discussion")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") {
                        isShowingNewChatSheet = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(vm.preferredColorSchemeOverride)
    }
}

// MARK: - Vue Conversation Instantanée Plein Écran « MailChatConversationView »

public struct MailChatConversationView: View {
    @EnvironmentObject private var vm: VipleMailViewModel
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var beta = VipleBetaStore.shared
    public let session: VipleChatSession

    @State private var draftText: String = ""
    @State private var quotedReplyPreview: String? = nil
    @State private var stagedAttachments: [VipleMailAttachment] = []
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var isShowingFileImporter: Bool = false
    @State private var isUploadingAttachment: Bool = false

    public init(session: VipleChatSession) {
        self.session = session
    }

    private var activeSession: VipleChatSession {
        vm.openedChatSession ?? session
    }

    private var visibleChatMessages: [VipleChatMessage] {
        guard beta.isEnabled(.f059),
              let ttlSeconds = beta.chatEphemeralSecondsBySession[activeSession.id],
              ttlSeconds > 0 else {
            return vm.activeChatMessages
        }
        let iso = ISO8601DateFormatter()
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let now = Date()
        return vm.activeChatMessages.filter { msg in
            guard let dt = isoFrac.date(from: msg.createdAt) ?? iso.date(from: msg.createdAt) else {
                return true
            }
            return now.timeIntervalSince(dt) < TimeInterval(ttlSeconds)
        }
    }

    private var canSend: Bool {
        (!draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !stagedAttachments.isEmpty)
            && !vm.isSendingChatMessage
            && !isUploadingAttachment
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    BetaChatConversationTopAugmentationBar(
                        session: activeSession,
                        messages: visibleChatMessages
                    ) { targetMessageId in
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                            proxy.scrollTo(targetMessageId, anchor: .center)
                        }
                    }

                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 10) {
                            if visibleChatMessages.isEmpty {
                                emptyConversationBanner
                            } else {
                                ForEach(Array(visibleChatMessages.enumerated()), id: \.element.id) { idx, msg in
                                    let prevDay = idx > 0 ? visibleChatMessages[idx - 1].formattedDayKey : ""
                                    if msg.formattedDayKey != prevDay {
                                        daySeparatorPill(msg.formattedDayKey)
                                    }
                                    chatBubbleRow(msg)
                                        .id(msg.id)
                                }
                            }
                            Color.clear
                                .frame(height: 4)
                                .id("__CHAT_BOTTOM__")
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                    }
                    .background(VipleMailPalette.background)
                    .onChange(of: visibleChatMessages.count) { _, _ in
                        withAnimation(.easeOut(duration: 0.22)) {
                            proxy.scrollTo("__CHAT_BOTTOM__", anchor: .bottom)
                        }
                    }
                    .task {
                        try? await Task.sleep(nanoseconds: 120_000_000)
                        proxy.scrollTo("__CHAT_BOTTOM__", anchor: .bottom)
                    }
                }
            }

            if !stagedAttachments.isEmpty || isUploadingAttachment {
                stagedAttachmentsBar
            }

            BetaChatComposerExtrasBar(
                session: activeSession,
                draftText: $draftText,
                quotedMessagePreview: $quotedReplyPreview,
                stagedAttachments: $stagedAttachments
            )

            chatInputBottomBar
        }
        .background(VipleMailPalette.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    vm.closeChatSession()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .bold))
                        Text("Chat")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                    }
                }
            }

            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    VipleMailAvatarView(
                        name: activeSession.peerDisplayName,
                        email: activeSession.peerEmail,
                        avatarUrl: vm.resolveAvatarUrl(for: activeSession.peerEmail, explicitUrl: activeSession.peerAvatarUrl),
                        size: 30,
                        isVip: activeSession.isVipPeer
                    )
                    VStack(alignment: .leading, spacing: 0) {
                        Text(activeSession.peerDisplayName)
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(VipleMailPalette.ink)
                            .lineLimit(1)
                        Text(activeSession.peerEmail)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(VipleMailPalette.primary)
                            .lineLimit(1)
                    }
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if vm.isMutualFriend(activeSession.peerEmail) {
                    Button {
                        Task {
                            await vm.startVisioCall(
                                to: activeSession.peerEmail,
                                peerDisplayName: activeSession.peerDisplayName,
                                audioOnly: true
                            )
                        }
                    } label: {
                        Image(systemName: "phone.fill")
                            .foregroundStyle(VipleMailPalette.success)
                    }
                    .accessibilityLabel("Appel classique audio")

                    Button {
                        Task {
                            await vm.startVisioCall(
                                to: activeSession.peerEmail,
                                peerDisplayName: activeSession.peerDisplayName,
                                audioOnly: false
                            )
                        }
                    } label: {
                        Image(systemName: "video.fill")
                            .foregroundStyle(VipleMailPalette.indigo)
                    }
                    .accessibilityLabel("Appel Viple Visio")
                }

                Menu {
                    let chatPeerKey = activeSession.peerEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if let peerStatus = vm.peerStatusCache[chatPeerKey],
                       peerStatus.isVipleLiveIdUser,
                       peerStatus.friendshipStatus != "self" {
                        if peerStatus.friendshipStatus == "friends" {
                            Button {
                                Task {
                                    await vm.startVisioCall(
                                        to: activeSession.peerEmail,
                                        peerDisplayName: activeSession.peerDisplayName,
                                        audioOnly: true
                                    )
                                }
                            } label: {
                                Label("Appel classique (audio)", systemImage: "phone.fill")
                            }
                            Button {
                                Task {
                                    await vm.startVisioCall(
                                        to: activeSession.peerEmail,
                                        peerDisplayName: activeSession.peerDisplayName,
                                        audioOnly: false
                                    )
                                }
                            } label: {
                                Label("Appel Viple Visio", systemImage: "video.fill")
                            }
                        } else if peerStatus.friendshipStatus == "pending_incoming",
                                  let inc = vm.friendshipForEmail(chatPeerKey) {
                            Button {
                                Task { await vm.respondToFriendRequest(inc, action: "accept") }
                            } label: {
                                Label("Accepter la demande d'ami", systemImage: "person.crop.circle.badge.checkmark")
                            }
                        } else if peerStatus.friendshipStatus == "pending_outgoing" {
                            Label("Demande d'ami envoyée", systemImage: "clock.badge.checkmark")
                        } else {
                            Button {
                                Task {
                                    await vm.requestAddVipleFriend(chatPeerKey)
                                }
                            } label: {
                                Label("Ajouter en ami", systemImage: "person.badge.plus")
                            }
                        }
                        Divider()
                    }

                    Button {
                        vm.presentComposer(.newMail(to: activeSession.peerEmail, forceMail: true))
                    } label: {
                        Label("Envoyer un e-mail classique", systemImage: "envelope.fill")
                    }

                    Button {
                        Task {
                            await vm.reportMessageAbuse(
                                senderEmail: activeSession.peerEmail,
                                messageId: nil,
                                category: "chat_abuse",
                                alsoBlock: false
                            )
                        }
                    } label: {
                        Label("Signaler un comportement abusif", systemImage: "flag.badge.ellipsis")
                    }

                    Button(role: .destructive) {
                        Task {
                            await vm.blockSenderAddress(activeSession.peerEmail)
                            await vm.deleteChatSession(activeSession)
                        }
                    } label: {
                        Label("Bloquer ce contact", systemImage: "hand.raised.fill")
                    }

                    Divider()

                    Button(role: .destructive) {
                        Task {
                            await vm.deleteChatSession(activeSession)
                        }
                    } label: {
                        Label("Supprimer la discussion", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .gesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .local)
                .onEnded { value in
                    if value.startLocation.x < 44 && value.translation.width > 70 && abs(value.translation.height) < 90 {
                        vm.closeChatSession()
                    }
                }
        )
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                await handleSelectedPhoto(newItem)
            }
        }
        .task(id: activeSession.peerEmail) {
            await vm.ensurePeerVipleLiveStatusLoaded(activeSession.peerEmail)
        }
        .fileImporter(
            isPresented: $isShowingFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            handleImportedFile(result)
        }
        .onAppear {
            if beta.isEnabled(.f058), draftText.isEmpty,
               let saved = beta.chatAutoDraftBySession[activeSession.id], !saved.isEmpty {
                draftText = saved
            }
        }
        .onChange(of: draftText) { _, newValue in
            if beta.isEnabled(.f058) {
                let clean = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.isEmpty {
                    beta.chatAutoDraftBySession.removeValue(forKey: activeSession.id)
                } else {
                    beta.chatAutoDraftBySession[activeSession.id] = newValue
                }
                beta.saveState()
            }
        }
        .task(id: activeSession.id) {
            await vm.reloadActiveChatMessages(silent: false)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if Task.isCancelled { break }
                await vm.reloadActiveChatMessages(silent: true)
            }
        }
    }

    private var emptyConversationBanner: some View {
        VStack(spacing: 10) {
            VipleMailAvatarView(
                name: activeSession.peerDisplayName,
                email: activeSession.peerEmail,
                avatarUrl: vm.resolveAvatarUrl(for: activeSession.peerEmail, explicitUrl: activeSession.peerAvatarUrl),
                size: 62,
                isVip: activeSession.isVipPeer
            )
            Text(activeSession.peerDisplayName)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(VipleMailPalette.ink)
            Text("Session de Chat chiffrée avec \(activeSession.peerEmail)")
                .font(.system(size: 12.5))
                .foregroundStyle(VipleMailPalette.inkSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }

    private func daySeparatorPill(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .foregroundStyle(VipleMailPalette.inkMuted)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Capsule().fill(VipleMailPalette.surfaceSubtle))
            .padding(.vertical, 4)
    }

    private func chatBubbleRow(_ msg: VipleChatMessage) -> some View {
        let isMine = msg.senderEmail.lowercased() == vm.currentEmail.lowercased()

        return HStack(alignment: .bottom, spacing: 8) {
            if isMine {
                Spacer(minLength: 52)
            } else {
                VipleMailAvatarView(
                    name: msg.senderName,
                    email: msg.senderEmail,
                    avatarUrl: vm.resolveAvatarUrl(for: msg.senderEmail, explicitUrl: msg.senderAvatarUrl),
                    size: 28
                )
            }

            VStack(alignment: isMine ? .trailing : .leading, spacing: 3) {
                VStack(alignment: .leading, spacing: 6) {
                    if !msg.bodyText.isEmpty {
                        Text(msg.bodyText)
                            .font(.system(size: 15.5))
                            .foregroundStyle(isMine ? Color.white : VipleMailPalette.ink)
                            .textSelection(.enabled)
                    }

                    if !msg.attachments.isEmpty {
                        ForEach(msg.attachments) { att in
                            if let url = URL(string: att.url), !att.url.isEmpty {
                                Link(destination: url) {
                                    HStack(spacing: 8) {
                                        Image(systemName: att.iconName)
                                            .font(.system(size: 14, weight: .bold))
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(att.fileName)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .lineLimit(1)
                                            Text(att.formattedSize)
                                                .font(.system(size: 10.5))
                                                .opacity(0.85)
                                        }
                                        Image(systemName: "arrow.down.circle.fill")
                                            .font(.system(size: 15))
                                    }
                                    .foregroundStyle(isMine ? Color.white : VipleMailPalette.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(isMine ? Color.white.opacity(0.18) : VipleMailPalette.primary.opacity(0.10))
                                    )
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(
                            isMine
                                ? AnyShapeStyle(VipleMailPalette.heroGradient)
                                : AnyShapeStyle(VipleMailPalette.surfaceElevated)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(isMine ? Color.clear : VipleMailPalette.border, lineWidth: 1)
                )

                HStack(spacing: 4) {
                    Text(msg.formattedTime)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(VipleMailPalette.inkMuted)
                    if isMine {
                        Image(systemName: msg.isRead ? "checkmark.circle.fill" : "checkmark.circle")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(msg.isRead ? VipleMailPalette.primary : VipleMailPalette.inkMuted)
                    }
                }
                .padding(.horizontal, 4)

                BetaChatBubbleFooterAugmentation(
                    sessionId: activeSession.id,
                    message: msg
                ) { quote in
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                        quotedReplyPreview = quote
                    }
                    BetaChoreographedHaptics.play(.tapCrisp)
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 28, coordinateSpace: .local)
                    .onEnded { val in
                        guard beta.isEnabled(.f053),
                              val.startLocation.x >= 44,
                              abs(val.translation.width) > 48,
                              abs(val.translation.height) < 36 else { return }
                        let snippet = msg.bodyText.isEmpty ? "Pièce jointe" : String(msg.bodyText.prefix(70))
                        withAnimation(.spring(response: 0.26, dampingFraction: 0.8)) {
                            quotedReplyPreview = snippet
                        }
                        BetaChoreographedHaptics.play(.tapCrisp)
                    }
            )

            if !isMine {
                Spacer(minLength: 52)
            }
        }
    }

    private var stagedAttachmentsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if isUploadingAttachment {
                    ProgressView()
                        .scaleEffect(0.8)
                        .padding(.horizontal, 6)
                }
                ForEach(stagedAttachments) { att in
                    HStack(spacing: 6) {
                        Image(systemName: att.iconName)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(VipleMailPalette.primary)
                        Text(att.fileName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(VipleMailPalette.ink)
                            .lineLimit(1)
                        Button {
                            stagedAttachments.removeAll { $0.id == att.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(VipleMailPalette.inkMuted)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(VipleMailPalette.surfaceSubtle))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(VipleMailPalette.surface)
        .overlay(alignment: .top) { Divider() }
    }

    private var chatInputBottomBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(VipleMailPalette.primary)
                    .frame(width: 32, height: 34)
            }
            .padding(.bottom, 2)

            Button {
                isShowingFileImporter = true
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(VipleMailPalette.primary)
                    .frame(width: 28, height: 34)
            }
            .padding(.bottom, 2)

            TextField(
                "Message instantané…",
                text: $draftText,
                prompt: VipleMailPalette.prompt("Message instantané…", scheme: colorScheme),
                axis: .vertical
            )
                .font(.system(size: 15.5))
                .vipleMailTextInput()
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(VipleMailPalette.resolvedSurfaceSubtle(for: colorScheme))
                )

            Button {
                sendChatNow()
            } label: {
                if vm.isSendingChatMessage {
                    ProgressView()
                        .frame(width: 34, height: 34)
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(canSend ? VipleMailPalette.primary : VipleMailPalette.inkMuted.opacity(0.4))
                }
            }
            .disabled(!canSend)
            .padding(.bottom, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            VipleMailPalette.surface
                .overlay(alignment: .top) {
                    Divider()
                }
        )
    }

    private func sendChatNow() {
        let rawText = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        let atts = stagedAttachments
        guard !rawText.isEmpty || !atts.isEmpty else { return }
        let finalText: String
        if beta.isEnabled(.f053), let quote = quotedReplyPreview, !quote.isEmpty {
            finalText = "↩︎ « \(quote) »\n\(rawText)"
        } else {
            finalText = rawText
        }
        draftText = ""
        quotedReplyPreview = nil
        stagedAttachments = []
        if beta.isEnabled(.f058) {
            beta.chatAutoDraftBySession.removeValue(forKey: activeSession.id)
            beta.saveState()
        }
        BetaChoreographedHaptics.play(.sendCrystal)
        Task {
            _ = await vm.sendChatMessage(
                to: activeSession.peerEmail,
                text: finalText,
                attachments: atts
            )
        }
    }

    private func handleSelectedPhoto(_ item: PhotosPickerItem) async {
        isUploadingAttachment = true
        defer { isUploadingAttachment = false }
        if let data = try? await item.loadTransferable(type: Data.self) {
            let fileName = "chat_photo_\(Int(Date().timeIntervalSince1970)).jpg"
            if let uploaded = await vm.uploadAttachment(fileName: fileName, mimeType: "image/jpeg", data: data) {
                stagedAttachments.append(uploaded)
            }
        }
    }

    private func handleImportedFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let first = urls.first else { return }
        let accessed = first.startAccessingSecurityScopedResource()
        defer {
            if accessed { first.stopAccessingSecurityScopedResource() }
        }
        guard let data = try? Data(contentsOf: first) else { return }
        let fileName = first.lastPathComponent
        isUploadingAttachment = true
        Task {
            if let uploaded = await vm.uploadAttachment(fileName: fileName, mimeType: "application/octet-stream", data: data) {
                stagedAttachments.append(uploaded)
            }
            isUploadingAttachment = false
        }
    }
}
