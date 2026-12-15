import Foundation
import Observation

struct OpenedImage: Identifiable, Equatable {
    let id = UUID()
    let link: String
}

@MainActor
@Observable
final class ChatSession {
    enum ListStatus: Equatable {
        case idle
        case loading
        case loaded
        case failed(NetworkProblem)
    }

    let id = UUID()
    let credentials: Credentials
    let images: ImageRepository

    private(set) var channels: [String] = []
    private(set) var channelsStatus: ListStatus = .idle
    private(set) var channelsRefreshProblem: NetworkProblem?
    private(set) var isOnline = true
    private(set) var notificationsEnabled: Bool
    private(set) var mutedChannels: Set<String>
    private(set) var storesVersion = 0
    private(set) var selectedChannel: String?
    var openedImage: OpenedImage?
    var isNotificationsDeniedAlertPresented = false

    @ObservationIgnored var onUnauthorized: (() -> Void)?
    @ObservationIgnored let cache: AccountCache
    @ObservationIgnored private let api: ChatAPI
    @ObservationIgnored private let storage: LocalChatStorage
    @ObservationIgnored private let notifier: NotificationScheduling
    @ObservationIgnored private var localState: [String: ChannelLocalState]
    @ObservationIgnored private var meta: AccountMeta
    @ObservationIgnored private var conversations: [String: ConversationStore] = [:]
    @ObservationIgnored private var isLoadingChannels = false
    @ObservationIgnored private var isPolling = false
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var hasStarted = false
    @ObservationIgnored private var pollingTask: Task<Void, Never>?
    @ObservationIgnored private(set) var isInvalidated = false

    init(credentials: Credentials,
         api: ChatAPI,
         storage: LocalChatStorage,
         cache: AccountCache,
         notifier: NotificationScheduling) {
        self.credentials = credentials
        self.api = api
        self.storage = storage
        self.cache = cache
        self.notifier = notifier
        self.localState = storage.load(user: credentials.username)
        let meta = cache.loadMeta()
        self.meta = meta
        self.notificationsEnabled = meta.notificationsEnabled
        self.mutedChannels = Set(meta.channels.filter { $0.value.isMuted }.map(\.key))
        self.images = ImageRepository(
            api: api,
            thumbnails: DiskImageCache(directory: cache.thumbnailsDirectory, limitBytes: AppConfig.thumbnailCacheLimit),
            fullImages: DiskImageCache(directory: cache.fullImagesDirectory, limitBytes: AppConfig.fullImageCacheLimit)
        )
        if let cached = cache.loadChannels(), !cached.isEmpty {
            channels = cached
            channelsStatus = .loaded
        }
    }

    var username: String { credentials.username }

    var canDeliver: Bool { isOnline && !isInvalidated }

    func start() async {
        guard !hasStarted, !isInvalidated else { return }
        hasStarted = true
        let queued = localState.filter { !$0.value.outgoing.isEmpty }.map(\.key)
        for channel in Set(trackedChannels() + queued) {
            _ = conversation(for: channel)
        }
        await refreshChannels()
        await processQueues()
    }

    func setActive(_ active: Bool) {
        isActive = active
        if active {
            startPolling()
        } else {
            pollingTask?.cancel()
            pollingTask = nil
        }
    }

    func setOnline(_ online: Bool) {
        let restored = online && !isOnline
        isOnline = online
        if restored {
            Task { await poll() }
        }
    }

    func conversation(for channel: String) -> ConversationStore {
        if let existing = conversations[channel] {
            return existing
        }
        let store = ConversationStore(
            channel: channel,
            session: self,
            api: api,
            localState: localState[channel] ?? ChannelLocalState(),
            snapshot: cache.loadSnapshot(for: channel),
            meta: channelMeta(channel)
        )
        conversations[channel] = store
        storesVersion += 1
        return store
    }

    func unreadCount(for channel: String) -> Int {
        _ = storesVersion
        return conversations[channel]?.unreadCount ?? 0
    }

    func loadChannelsIfNeeded() async {
        guard channelsStatus == .idle else { return }
        await refreshChannels()
    }

    func reloadChannels() async {
        await refreshChannels()
    }

    func dismissChannelsRefreshProblem() {
        channelsRefreshProblem = nil
    }

    func select(_ channel: String?) {
        selectedChannel = channel
        guard let channel else { return }
        updateMeta(channel) { $0.lastOpenedAt = Date() }
    }

    func openFromNotification(_ channel: String) {
        openedImage = nil
        select(channel)
    }

    func openImage(_ link: String) {
        openedImage = OpenedImage(link: link)
    }

    func isMuted(_ channel: String) -> Bool {
        mutedChannels.contains(channel)
    }

    func toggleMute(_ channel: String) {
        let muted = !mutedChannels.contains(channel)
        if muted {
            mutedChannels.insert(channel)
        } else {
            mutedChannels.remove(channel)
        }
        updateMeta(channel) { $0.isMuted = muted }
    }

    func setNotificationsEnabled(_ enabled: Bool) async {
        guard enabled else {
            applyNotificationsEnabled(false)
            return
        }
        let granted = await notifier.requestAuthorization()
        guard !isInvalidated else { return }
        applyNotificationsEnabled(granted)
        if !granted {
            isNotificationsDeniedAlertPresented = true
        }
    }

    func poll() async {
        guard !isInvalidated, !isPolling, isOnline else { return }
        isPolling = true
        defer { isPolling = false }

        await refreshChannels()
        for channel in trackedChannels() {
            guard !isInvalidated else { return }
            let fresh = await conversation(for: channel).loadLatest()
            await reportNewMessages(fresh, in: channel)
        }
        await processQueues()
    }

    func processQueues() async {
        for store in conversations.values where store.hasQueuedMessages {
            guard canDeliver else { return }
            await store.processQueue()
        }
    }

    func channelMeta(_ channel: String) -> ChannelMeta {
        meta.channels[channel] ?? ChannelMeta()
    }

    func updateMeta(_ channel: String, _ change: (inout ChannelMeta) -> Void) {
        guard !isInvalidated else { return }
        var value = channelMeta(channel)
        change(&value)
        meta.channels[channel] = value
        cache.saveMeta(meta)
    }

    func saveLocalState(_ state: ChannelLocalState, for channel: String) {
        guard !isInvalidated else { return }
        localState[channel] = state.isEmpty ? nil : state
        storage.save(localState, user: username)
    }

    func invalidate() {
        isInvalidated = true
        pollingTask?.cancel()
        pollingTask = nil
        conversations.values.forEach { $0.invalidate() }
    }

    func problem(for error: Error) -> NetworkProblem? {
        guard !isInvalidated, !error.isCancellation else { return nil }
        if let apiError = error as? APIError {
            if apiError == .unauthorized {
                onUnauthorized?()
                return nil
            }
            return apiError.problem
        }
        return .server
    }

    func trackedChannels() -> [String] {
        meta.channels
            .filter { $0.value.lastSeenId != nil }
            .sorted { ($0.value.lastOpenedAt ?? .distantPast) > ($1.value.lastOpenedAt ?? .distantPast) }
            .prefix(AppConfig.maxPolledChannels)
            .map(\.key)
    }

    private func reportNewMessages(_ messages: [Message], in channel: String) async {
        guard !messages.isEmpty, !isInvalidated else { return }
        guard selectedChannel != channel, notificationsEnabled, !mutedChannels.contains(channel) else { return }
        await notifier.notifyNewMessages(account: username, channel: channel, count: messages.count)
    }

    private func applyNotificationsEnabled(_ enabled: Bool) {
        notificationsEnabled = enabled
        meta.notificationsEnabled = enabled
        cache.saveMeta(meta)
    }

    private func startPolling() {
        guard pollingTask == nil, !isInvalidated else { return }
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let session = self else { return }
                await session.poll()
                try? await Task.sleep(nanoseconds: AppConfig.pollInterval)
            }
        }
    }

    private func refreshChannels() async {
        guard !isLoadingChannels, !isInvalidated else { return }
        isLoadingChannels = true
        defer { isLoadingChannels = false }
        if channels.isEmpty {
            channelsStatus = .loading
        }

        do {
            let result = try await api.channels(token: credentials.token)
            guard !isInvalidated else { return }
            channels = result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            channelsStatus = .loaded
            channelsRefreshProblem = nil
            cache.saveChannels(channels)
        } catch {
            guard !isInvalidated else { return }
            guard let problem = problem(for: error) else {
                if channelsStatus == .loading { channelsStatus = .idle }
                return
            }
            if channels.isEmpty {
                channelsStatus = .failed(problem)
            } else {
                channelsRefreshProblem = problem
            }
        }
    }
}
