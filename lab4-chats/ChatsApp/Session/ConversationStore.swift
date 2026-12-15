import Foundation
import Observation

@MainActor
@Observable
final class ConversationStore {
    enum Status: Equatable {
        case idle
        case loading
        case loaded
        case failed(NetworkProblem)
    }

    let channel: String

    private(set) var messages: [Message]
    private(set) var outgoing: [OutgoingMessage]
    private(set) var draftText: String
    private(set) var status: Status
    private(set) var hasMoreOlder: Bool
    private(set) var isLoadingOlder = false
    private(set) var olderProblem: NetworkProblem?
    private(set) var isRefreshing = false
    private(set) var refreshProblem: NetworkProblem?
    private(set) var confirmedServerIDs: Set<Int> = []
    private(set) var lastReadId: Int?
    private(set) var hasNewBelow = false
    var scrollAnchor: String?
    var retryCandidate: OutgoingMessage?
    var editingID: UUID?
    var editingText = ""

    @ObservationIgnored private weak var session: ChatSession?
    @ObservationIgnored private let api: ChatAPI
    @ObservationIgnored private let username: String
    @ObservationIgnored private let token: String
    @ObservationIgnored private var lastSeenId: Int?
    @ObservationIgnored private var isBottomInView = false
    @ObservationIgnored private var isAppActive = true
    @ObservationIgnored private var didRequestLatest = false
    @ObservationIgnored private var isProcessingQueue = false
    @ObservationIgnored private var isInvalidated = false

    init(channel: String,
         session: ChatSession,
         api: ChatAPI,
         localState: ChannelLocalState,
         snapshot: ChannelSnapshot?,
         meta: ChannelMeta) {
        self.channel = channel
        self.session = session
        self.api = api
        self.username = session.username
        self.token = session.credentials.token
        self.draftText = localState.draft
        self.messages = snapshot?.messages ?? []
        self.hasMoreOlder = snapshot?.hasMoreOlder ?? true
        self.status = snapshot == nil ? .idle : .loaded
        self.lastReadId = meta.lastReadId
        self.lastSeenId = meta.lastSeenId
        self.outgoing = localState.outgoing.map { item in
            var restored = item
            if restored.status == .sending {
                restored.status = .unconfirmed
                restored.mayHaveBeenDelivered = true
            }
            return restored
        }
        if snapshot != nil {
            scrollAnchor = rows.last?.id
        }
    }

    var rows: [ChatRow] {
        ChatRow.build(messages: messages, outgoing: outgoing, me: username, confirmed: confirmedServerIDs)
    }

    var canSend: Bool {
        !draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var hasQueuedMessages: Bool {
        outgoing.contains { $0.status == .queued }
    }

    var unreadCount: Int {
        guard let lastReadId else { return 0 }
        return messages.reduce(0) { count, message in
            message.id > lastReadId && message.author != username ? count + 1 : count
        }
    }

    func updateDraft(_ text: String) {
        guard draftText != text, !isInvalidated else { return }
        draftText = text
        persistLocalState()
    }

    func loadInitialIfNeeded() async {
        guard !didRequestLatest else { return }
        didRequestLatest = true
        await loadLatest()
    }

    @discardableResult
    func loadLatest() async -> [Message] {
        guard !isRefreshing, !isInvalidated else { return [] }
        isRefreshing = true
        defer { isRefreshing = false }

        let hadContent = status == .loaded
        if !hadContent {
            status = .loading
        }

        do {
            let page = try await api.messages(channel: channel, before: nil, limit: AppConfig.pageSize, token: token)
            guard !isInvalidated else { return [] }

            let previousLastID = messages.last?.id
            let baseline = lastSeenId
            merge(page)

            if !hadContent {
                hasMoreOlder = page.count >= AppConfig.pageSize
                scrollAnchor = rows.last?.id
            }
            status = .loaded
            refreshProblem = nil

            var fresh: [Message] = []
            if let baseline {
                fresh = page.filter { $0.id > baseline && $0.author != username }
            }
            if let maxID = page.map(\.id).max(), maxID > (baseline ?? Int.min) {
                lastSeenId = maxID
            }
            if lastReadId == nil {
                lastReadId = lastSeenId
            }
            persistMeta()
            saveSnapshot()

            if let previousLastID, let newLastID = messages.last?.id, newLastID > previousLastID {
                if isBottomVisible {
                    scrollAnchor = rows.last?.id
                    markRead()
                } else {
                    hasNewBelow = true
                }
            }
            return fresh
        } catch {
            guard !isInvalidated else { return [] }
            guard let problem = problem(for: error) else {
                if status == .loading { status = .idle }
                return []
            }
            if hadContent {
                refreshProblem = problem
            } else {
                status = .failed(problem)
            }
            return []
        }
    }

    func loadOlder() async {
        guard status == .loaded, hasMoreOlder, !isLoadingOlder, !isInvalidated,
              let oldest = messages.first?.id else { return }
        isLoadingOlder = true
        olderProblem = nil
        defer { isLoadingOlder = false }

        do {
            let page = try await api.messages(channel: channel, before: oldest, limit: AppConfig.pageSize, token: token)
            guard !isInvalidated else { return }
            merge(page)
            hasMoreOlder = page.count >= AppConfig.pageSize
            scrollAnchor = ChatRow.serverID(oldest)
            saveSnapshot()
        } catch {
            guard !isInvalidated, let problem = problem(for: error) else { return }
            olderProblem = problem
        }
    }

    func dismissRefreshProblem() {
        refreshProblem = nil
    }

    func setBottomVisible(_ visible: Bool, isAppActive active: Bool) {
        isBottomInView = visible
        isAppActive = active
        if isBottomVisible {
            hasNewBelow = false
            markRead()
        }
    }

    func setAppActive(_ active: Bool) {
        isAppActive = active
        if isBottomVisible {
            hasNewBelow = false
            markRead()
        }
    }

    func scrollToLatest() {
        hasNewBelow = false
        scrollAnchor = rows.last?.id
    }

    func markRead() {
        guard let latest = messages.last?.id, latest > (lastReadId ?? Int.min), !isInvalidated else { return }
        lastReadId = latest
        persistMeta()
    }

    func send() async {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isInvalidated else { return }

        let item = OutgoingMessage(text: text, status: .queued)
        outgoing.append(item)
        draftText = ""
        persistLocalState()
        scrollAnchor = ChatRow.localID(item.id)
        await processQueue()
    }

    func processQueue() async {
        guard !isProcessingQueue, !isInvalidated else { return }
        isProcessingQueue = true
        defer { isProcessingQueue = false }

        while let next = outgoing.first(where: { $0.status != .sent }), next.status == .queued {
            guard session?.canDeliver == true, !isInvalidated else { return }
            let delivered = await deliver(next.id)
            if !delivered { return }
        }
    }

    func beginEditing(_ id: UUID) {
        guard let item = outgoing.first(where: { $0.id == id }), item.status == .queued else { return }
        editingText = item.text
        editingID = id
    }

    func commitEditing() {
        defer { editingID = nil }
        guard let id = editingID else { return }
        let text = editingText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, outgoing.first(where: { $0.id == id })?.status == .queued else { return }
        updateOutgoing(id) { $0.text = text }
    }

    func cancel(_ id: UUID) async {
        guard let item = outgoing.first(where: { $0.id == id }),
              item.status == .queued || item.status == .unconfirmed else { return }
        outgoing.removeAll { $0.id == id }
        if retryCandidate?.id == id { retryCandidate = nil }
        persistLocalState()
        await processQueue()
    }

    func retry(_ id: UUID) async {
        guard let item = outgoing.first(where: { $0.id == id }), item.status == .unconfirmed else { return }
        if item.mayHaveBeenDelivered {
            retryCandidate = item
            return
        }
        await confirmRetry(id)
    }

    func confirmRetry(_ id: UUID) async {
        retryCandidate = nil
        guard outgoing.first(where: { $0.id == id })?.status == .unconfirmed else { return }
        updateOutgoing(id) { $0.status = .queued }
        await processQueue()
    }

    func returnToEditor(_ id: UUID) {
        guard let item = outgoing.first(where: { $0.id == id }),
              item.status == .unconfirmed || item.status == .queued else { return }
        outgoing.removeAll { $0.id == id }
        let current = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        draftText = current.isEmpty ? item.text : item.text + "\n" + draftText
        retryCandidate = nil
        persistLocalState()
    }

    func invalidate() {
        isInvalidated = true
    }

    private func deliver(_ id: UUID) async -> Bool {
        guard let text = outgoing.first(where: { $0.id == id })?.text else { return false }
        updateOutgoing(id) { $0.status = .sending }

        do {
            let serverId = try await api.sendText(text, from: username, to: channel, token: token)
            guard !isInvalidated else { return false }
            updateOutgoing(id) {
                $0.status = .sent
                $0.serverId = serverId
            }
            if let serverId, messages.contains(where: { $0.id == serverId }) {
                reconcileOutgoing()
            }
            return true
        } catch {
            let apiError = error as? APIError
            let reachedServer = apiError?.mayHaveBeenDelivered ?? true
            if apiError == .unauthorized || !reachedServer {
                updateOutgoing(id) { $0.status = .queued }
            } else {
                updateOutgoing(id) {
                    $0.status = .unconfirmed
                    $0.mayHaveBeenDelivered = true
                }
            }
            _ = problem(for: error)
            return false
        }
    }

    private var isBottomVisible: Bool {
        isBottomInView && isAppActive
    }

    private func problem(for error: Error) -> NetworkProblem? {
        if let session {
            return session.problem(for: error)
        }
        guard !error.isCancellation else { return nil }
        return (error as? APIError)?.problem ?? .server
    }

    private func updateOutgoing(_ id: UUID, _ change: (inout OutgoingMessage) -> Void) {
        guard let index = outgoing.firstIndex(where: { $0.id == id }) else { return }
        var item = outgoing[index]
        change(&item)
        outgoing[index] = item
        persistLocalState()
    }

    private func merge(_ page: [Message]) {
        guard !page.isEmpty else { return }
        var byID = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        for message in page {
            byID[message.id] = message
        }
        messages = byID.values.sorted { $0.id < $1.id }
        reconcileOutgoing()
    }

    private func reconcileOutgoing() {
        let serverIDs = Set(messages.map(\.id))
        var confirmed = confirmedServerIDs
        var remaining: [OutgoingMessage] = []

        for item in outgoing {
            guard item.status == .sent else {
                remaining.append(item)
                continue
            }
            if let serverId = item.serverId {
                if serverIDs.contains(serverId) {
                    confirmed.insert(serverId)
                } else {
                    remaining.append(item)
                }
            } else if let match = messages.last(where: {
                $0.author == username && $0.content == .text(item.text) && !confirmed.contains($0.id)
            }) {
                confirmed.insert(match.id)
            } else {
                remaining.append(item)
            }
        }

        if remaining != outgoing {
            outgoing = remaining
        }
        if confirmed != confirmedServerIDs {
            confirmedServerIDs = confirmed
        }
    }

    private func persistLocalState() {
        let unsent = outgoing.filter { $0.status != .sent }
        session?.saveLocalState(ChannelLocalState(draft: draftText, outgoing: unsent), for: channel)
    }

    private func persistMeta() {
        guard !isInvalidated else { return }
        let lastReadId = lastReadId
        let lastSeenId = lastSeenId
        session?.updateMeta(channel) {
            $0.lastReadId = lastReadId
            $0.lastSeenId = lastSeenId
        }
    }

    private func saveSnapshot() {
        guard !isInvalidated else { return }
        session?.cache.saveSnapshot(ChannelSnapshot(messages: messages, hasMoreOlder: hasMoreOlder), for: channel)
    }
}
