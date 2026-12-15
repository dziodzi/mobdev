import XCTest
@testable import ChatsApp

@MainActor
final class SessionTests: XCTestCase {

    func testLoginScreenSkippedWhenCredentialsSaved() {
        let env = TestEnvironment()
        let session = env.makeSession(credentials: InMemoryCredentialsStore(Credentials(username: "anton", token: "t")))
        XCTAssertEqual(session.currentChat?.username, "anton")
    }

    func testLoginErrorsAreSeparated() async {
        let env = TestEnvironment()
        let session = env.makeSession()

        env.api.loginResult = .failure(APIError.invalidCredentials)
        await session.login(username: "anton", password: "wrong")
        XCTAssertEqual(session.loginError, .invalidCredentials)

        env.api.loginResult = .failure(APIError.connection(mayHaveReachedServer: false))
        await session.login(username: "anton", password: "x")
        XCTAssertEqual(session.loginError, .connection)

        env.api.loginResult = .failure(APIError.server(status: 503))
        await session.login(username: "anton", password: "x")
        XCTAssertEqual(session.loginError, .unavailable)
    }

    func testRepeatedLoginTapSendsOneRequest() async {
        let env = TestEnvironment()
        env.api.delay = 50_000_000
        let session = env.makeSession()

        async let first: Void = session.login(username: "anton", password: "x")
        async let second: Void = session.login(username: "anton", password: "x")
        _ = await (first, second)

        XCTAssertEqual(env.api.loginCalls, 1)
    }

    func testConcurrentUnauthorizedEndsSessionOnce() async {
        let env = TestEnvironment()
        env.api.channelsResult = .failure(APIError.unauthorized)
        env.api.messagesHandler = { _, _ in throw APIError.unauthorized }
        let credentials = InMemoryCredentialsStore(Credentials(username: "anton", token: "t"))
        let session = env.makeSession(credentials: credentials)
        guard let chat = session.currentChat else { return XCTFail("нет сессии") }

        async let channels: Void = chat.reloadChannels()
        async let messages: [Message] = chat.conversation(for: "a@channel").loadLatest()
        _ = await (channels, messages)

        XCTAssertNil(session.currentChat)
        XCTAssertEqual(session.notice, .sessionExpired)
        XCTAssertEqual(credentials.deleteCalls, 1)
    }

    func testLogoutDeletesAllLocalDataOfAccount() async throws {
        let env = TestEnvironment()
        env.api.messagesHandler = { _, _ in Fixtures.history(1...3) }
        let session = env.makeSession(credentials: InMemoryCredentialsStore(Credentials(username: "anton", token: "t")))
        guard let chat = session.currentChat else { return XCTFail("нет сессии") }
        let store = chat.conversation(for: "a@channel")
        await store.loadLatest()
        store.updateDraft("черновик")
        chat.cache.waitForPendingWrites()
        XCTAssertTrue(FileManager.default.fileExists(atPath: chat.cache.directory.path))

        session.logout()
        chat.cache.waitForPendingWrites()
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertFalse(FileManager.default.fileExists(atPath: chat.cache.directory.path))
        XCTAssertNil(env.storage.data["anton"])
        XCTAssertEqual(env.notifier.removedAccounts, ["anton"])
    }

    func testUnauthorizedKeepsCacheForSameAccount() async {
        let env = TestEnvironment()
        env.api.channelsResult = .success(["a@channel"])
        let credentials = InMemoryCredentialsStore(Credentials(username: "anton", token: "t"))
        let session = env.makeSession(credentials: credentials)
        await session.currentChat?.reloadChannels()
        session.currentChat?.cache.waitForPendingWrites()

        env.api.channelsResult = .failure(APIError.unauthorized)
        await session.currentChat?.reloadChannels()
        XCTAssertNil(session.currentChat)

        env.api.channelsResult = .failure(APIError.connection(mayHaveReachedServer: false))
        await session.login(username: "anton", password: "x")
        XCTAssertEqual(session.currentChat?.channels, ["a@channel"])
    }

    func testNotificationRouteOpensChannelAfterLoginToSameAccount() async {
        let env = TestEnvironment()
        let session = env.makeSession()

        session.handle(NotificationRoute(account: "anton", channel: "news@channel"))
        XCTAssertNotNil(session.pendingRoute)

        await session.login(username: "anton", password: "x")
        XCTAssertEqual(session.currentChat?.selectedChannel, "news@channel")
        XCTAssertNil(session.pendingRoute)
    }

    func testNotificationRouteForOtherAccountIsIgnored() async {
        let env = TestEnvironment()
        let session = env.makeSession()

        session.handle(NotificationRoute(account: "boris", channel: "news@channel"))
        await session.login(username: "anton", password: "x")

        XCTAssertNil(session.currentChat?.selectedChannel)
    }

    func testNotificationRouteOpensChannelWhenLoggedIn() {
        let env = TestEnvironment()
        let session = env.makeSession(credentials: InMemoryCredentialsStore(Credentials(username: "anton", token: "t")))
        session.currentChat?.openImage("x.jpg")

        session.handle(NotificationRoute(account: "anton", channel: "news@channel"))

        XCTAssertEqual(session.currentChat?.selectedChannel, "news@channel")
        XCTAssertNil(session.currentChat?.openedImage)
    }
}

@MainActor
final class CacheTests: XCTestCase {

    func testCachedMessagesShownImmediatelyAfterRestart() async {
        let env = TestEnvironment()
        env.api.messagesHandler = { _, _ in Fixtures.history(1...5) }
        let first = env.makeChat()
        await first.conversation(for: "a@channel").loadLatest()
        first.cache.waitForPendingWrites()
        let callsBefore = env.api.messagesCalls.count

        let restarted = env.makeChat()
        let store = restarted.conversation(for: "a@channel")

        XCTAssertEqual(store.messages.map(\.id), Array(1...5))
        XCTAssertEqual(store.status, .loaded)
        XCTAssertEqual(env.api.messagesCalls.count, callsBefore)
    }

    func testRefreshMergesCacheWithServerWithoutDuplicates() async {
        let env = TestEnvironment()
        env.api.messagesHandler = { _, _ in Fixtures.history(1...20) }
        let first = env.makeChat()
        await first.conversation(for: "a@channel").loadLatest()
        first.cache.waitForPendingWrites()

        env.api.messagesHandler = { _, before in Fixtures.page(from: Fixtures.history(1...30), before: before) }
        let restarted = env.makeChat()
        let store = restarted.conversation(for: "a@channel")
        await store.loadInitialIfNeeded()

        XCTAssertEqual(store.messages.map(\.id), Array(1...30))
    }

    func testRefreshFailureKeepsCachedMessages() async {
        let env = TestEnvironment()
        env.api.messagesHandler = { _, _ in Fixtures.history(1...5) }
        let first = env.makeChat()
        await first.conversation(for: "a@channel").loadLatest()
        first.cache.waitForPendingWrites()

        env.api.messagesHandler = { _, _ in throw APIError.connection(mayHaveReachedServer: false) }
        let offline = env.makeChat()
        let store = offline.conversation(for: "a@channel")
        await store.loadInitialIfNeeded()

        XCTAssertEqual(store.messages.count, 5)
        XCTAssertEqual(store.refreshProblem, .connection)
        XCTAssertEqual(store.status, .loaded)
    }

    func testChannelNeverLoadedShowsNotLoadedState() async {
        let env = TestEnvironment()
        env.api.messagesHandler = { _, _ in throw APIError.connection(mayHaveReachedServer: false) }
        let chat = env.makeChat()
        let store = chat.conversation(for: "new@channel")

        await store.loadInitialIfNeeded()

        XCTAssertEqual(store.status, .failed(.connection))
        XCTAssertTrue(store.rows.isEmpty)
    }

    func testChannelListCachedAcrossRestart() async {
        let env = TestEnvironment()
        env.api.channelsResult = .success(["b@channel", "a@channel"])
        let first = env.makeChat()
        await first.reloadChannels()
        first.cache.waitForPendingWrites()

        env.api.channelsResult = .failure(APIError.connection(mayHaveReachedServer: false))
        let restarted = env.makeChat()

        XCTAssertEqual(restarted.channels, ["a@channel", "b@channel"])
        XCTAssertEqual(restarted.channelsStatus, .loaded)
        await restarted.reloadChannels()
        XCTAssertEqual(restarted.channels, ["a@channel", "b@channel"])
        XCTAssertEqual(restarted.channelsRefreshProblem, .connection)
    }

    func testMessageCacheIsLimitedPerChannel() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AccountCache(root: root, account: "anton", maxMessagesPerChannel: 5, maxChannels: 2)

        cache.saveSnapshot(ChannelSnapshot(messages: Fixtures.history(1...10), hasMoreOlder: false), for: "a")
        let snapshot = cache.loadSnapshot(for: "a")

        XCTAssertEqual(snapshot?.messages.map(\.id), Array(6...10))
        XCTAssertEqual(snapshot?.hasMoreOlder, true)
    }

    func testNumberOfCachedChannelsIsLimited() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AccountCache(root: root, account: "anton", maxMessagesPerChannel: 5, maxChannels: 2)

        for channel in ["a", "b", "c"] {
            cache.saveSnapshot(ChannelSnapshot(messages: Fixtures.history(1...2), hasMoreOlder: false), for: channel)
        }
        cache.waitForPendingWrites()

        let files = try FileManager.default.contentsOfDirectory(atPath: cache.directory.appendingPathComponent("messages").path)
        XCTAssertEqual(files.count, 2)
    }

    func testImageCacheStaysUnderLimit() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = DiskImageCache(directory: directory, limitBytes: 10)

        cache.store(Data(repeating: 1, count: 6), for: "first")
        cache.store(Data(repeating: 2, count: 6), for: "second")

        XCTAssertLessThanOrEqual(cache.totalSize(), 10)
        XCTAssertNotNil(cache.data(for: "second") ?? cache.data(for: "first"))
    }
}

@MainActor
final class NotificationTests: XCTestCase {

    private func prepare(_ env: TestEnvironment, history: [Message]) async -> ChatSession {
        env.api.messagesHandler = { _, _ in history }
        let chat = env.makeChat()
        await chat.setNotificationsEnabled(true)
        await chat.conversation(for: "a@channel").loadLatest()
        return chat
    }

    func testFirstLoadOfChannelDoesNotNotify() async {
        let env = TestEnvironment()
        let chat = await prepare(env, history: Fixtures.history(1...20))
        await chat.poll()
        XCTAssertTrue(env.notifier.notifications.isEmpty)
    }

    func testSeveralNewMessagesGiveOneNotificationWithCount() async {
        let env = TestEnvironment()
        let chat = await prepare(env, history: Fixtures.history(1...10))

        env.api.messagesHandler = { _, _ in Fixtures.history(1...13) }
        await chat.poll()

        XCTAssertEqual(env.notifier.notifications.count, 1)
        XCTAssertEqual(env.notifier.notifications.first?.channel, "a@channel")
        XCTAssertEqual(env.notifier.notifications.first?.count, 3)
    }

    func testOwnMessagesDoNotNotify() async {
        let env = TestEnvironment()
        let chat = await prepare(env, history: Fixtures.history(1...5))

        env.api.messagesHandler = { _, _ in Fixtures.history(1...5) + [Fixtures.message(6, author: "anton")] }
        await chat.poll()

        XCTAssertTrue(env.notifier.notifications.isEmpty)
    }

    func testOpenChannelDoesNotNotify() async {
        let env = TestEnvironment()
        let chat = await prepare(env, history: Fixtures.history(1...5))
        chat.select("a@channel")

        env.api.messagesHandler = { _, _ in Fixtures.history(1...7) }
        await chat.poll()

        XCTAssertTrue(env.notifier.notifications.isEmpty)
    }

    func testMutedChannelDoesNotNotifyButCountsUnread() async {
        let env = TestEnvironment()
        let chat = await prepare(env, history: Fixtures.history(1...5))
        chat.toggleMute("a@channel")

        env.api.messagesHandler = { _, _ in Fixtures.history(1...8) }
        await chat.poll()

        XCTAssertTrue(env.notifier.notifications.isEmpty)
        XCTAssertEqual(chat.unreadCount(for: "a@channel"), 3)
    }

    func testSameMessagesAreNotNotifiedAgainAfterRestart() async {
        let env = TestEnvironment()
        let chat = await prepare(env, history: Fixtures.history(1...5))
        env.api.messagesHandler = { _, _ in Fixtures.history(1...7) }
        await chat.poll()
        chat.cache.waitForPendingWrites()
        XCTAssertEqual(env.notifier.notifications.count, 1)

        let restarted = env.makeChat()
        await restarted.poll()

        XCTAssertEqual(env.notifier.notifications.count, 1)
    }

    func testDeniedPermissionKeepsCountersWorking() async {
        let env = TestEnvironment()
        env.notifier.grantsPermission = false
        env.api.messagesHandler = { _, _ in Fixtures.history(1...5) }
        let chat = env.makeChat()

        await chat.setNotificationsEnabled(true)
        await chat.conversation(for: "a@channel").loadLatest()
        env.api.messagesHandler = { _, _ in Fixtures.history(1...6) }
        await chat.poll()

        XCTAssertFalse(chat.notificationsEnabled)
        XCTAssertTrue(chat.isNotificationsDeniedAlertPresented)
        XCTAssertTrue(env.notifier.notifications.isEmpty)
        XCTAssertEqual(chat.unreadCount(for: "a@channel"), 1)
    }
}

@MainActor
final class UnreadTests: XCTestCase {

    func testUnreadCountResetsWhenReadAndPersists() async {
        let env = TestEnvironment()
        env.api.messagesHandler = { _, _ in Fixtures.history(1...5) }
        let chat = env.makeChat()
        let store = chat.conversation(for: "a@channel")
        await store.loadLatest()
        XCTAssertEqual(store.unreadCount, 0)

        env.api.messagesHandler = { _, _ in Fixtures.history(1...9) }
        await store.loadLatest()
        XCTAssertEqual(store.unreadCount, 4)

        store.setBottomVisible(true, isAppActive: true)
        XCTAssertEqual(store.unreadCount, 0)
        chat.cache.waitForPendingWrites()

        let restarted = env.makeChat()
        XCTAssertEqual(restarted.conversation(for: "a@channel").unreadCount, 0)
    }

    func testLoadingOlderPagesDoesNotIncreaseUnread() async {
        let env = TestEnvironment()
        let history = Fixtures.history(1...45)
        env.api.messagesHandler = { _, before in Fixtures.page(from: history, before: before) }
        let store = env.makeChat().conversation(for: "a@channel")
        await store.loadLatest()

        await store.loadOlder()
        await store.loadOlder()

        XCTAssertEqual(store.messages.map(\.id), Array(1...45))
        XCTAssertEqual(store.unreadCount, 0)
    }

    func testNewMessagesWhileReadingHistoryShowButtonInsteadOfScrolling() async {
        let env = TestEnvironment()
        env.api.messagesHandler = { _, _ in Fixtures.history(1...10) }
        let chat = env.makeChat()
        let store = chat.conversation(for: "a@channel")
        await store.loadLatest()
        store.setBottomVisible(false, isAppActive: true)
        store.scrollAnchor = ChatRow.serverID(2)

        env.api.messagesHandler = { _, _ in Fixtures.history(1...12) }
        await store.loadLatest()

        XCTAssertTrue(store.hasNewBelow)
        XCTAssertEqual(store.scrollAnchor, ChatRow.serverID(2))

        store.scrollToLatest()
        XCTAssertFalse(store.hasNewBelow)
        XCTAssertEqual(store.scrollAnchor, ChatRow.serverID(12))
    }
}

@MainActor
final class QueueTests: XCTestCase {

    func testOfflineMessageIsQueuedAndSentWhenOnline() async {
        let env = TestEnvironment()
        env.api.sendHandler = { _, _ in 100 }
        let chat = env.makeChat()
        let store = chat.conversation(for: "a@channel")
        chat.setOnline(false)

        store.updateDraft("без сети")
        await store.send()
        XCTAssertEqual(store.outgoing.first?.status, .queued)
        XCTAssertTrue(env.api.sendCalls.isEmpty)

        chat.setOnline(true)
        await chat.processQueues()

        XCTAssertEqual(env.api.sendCalls.map(\.text), ["без сети"])
        XCTAssertEqual(store.outgoing.first?.status, .sent)
    }

    func testQueueSurvivesRestart() async {
        let env = TestEnvironment()
        let chat = env.makeChat()
        chat.setOnline(false)
        let store = chat.conversation(for: "a@channel")
        store.updateDraft("в очереди")
        await store.send()

        let restarted = env.makeChat()
        XCTAssertEqual(restarted.conversation(for: "a@channel").outgoing.map(\.text), ["в очереди"])
        XCTAssertEqual(restarted.conversation(for: "a@channel").outgoing.first?.status, .queued)
    }

    func testMessagesInChannelAreSentOneByOneInOrder() async {
        let env = TestEnvironment()
        var nextID = 10
        env.api.sendHandler = { _, _ in nextID += 1; return nextID }
        let chat = env.makeChat()
        let store = chat.conversation(for: "a@channel")
        chat.setOnline(false)
        for text in ["один", "два", "три"] {
            store.updateDraft(text)
            await store.send()
        }

        chat.setOnline(true)
        await chat.processQueues()

        XCTAssertEqual(env.api.sendCalls.map(\.text), ["один", "два", "три"])
        XCTAssertTrue(store.outgoing.allSatisfy { $0.status == .sent })
    }

    func testUnconfirmedMessageBlocksOnlyItsChannel() async {
        let env = TestEnvironment()
        env.api.sendHandler = { channel, _ in
            if channel == "a@channel" { throw APIError.connection(mayHaveReachedServer: true) }
            return 1
        }
        let chat = env.makeChat()
        let a = chat.conversation(for: "a@channel")
        let b = chat.conversation(for: "b@channel")
        chat.setOnline(false)
        a.updateDraft("a1"); await a.send()
        a.updateDraft("a2"); await a.send()
        b.updateDraft("b1"); await b.send()

        chat.setOnline(true)
        await chat.processQueues()

        XCTAssertEqual(a.outgoing.map(\.status), [.unconfirmed, .queued])
        XCTAssertEqual(b.outgoing.first?.status, .sent)
        XCTAssertFalse(env.api.sendCalls.contains { $0.text == "a2" })
    }

    func testQueuedMessageCanBeEditedOrCancelled() async {
        let env = TestEnvironment()
        let chat = env.makeChat()
        chat.setOnline(false)
        let store = chat.conversation(for: "a@channel")
        store.updateDraft("опечтка"); await store.send()
        store.updateDraft("лишнее"); await store.send()
        guard let first = store.outgoing.first?.id, let second = store.outgoing.last?.id else { return XCTFail("нет очереди") }

        store.beginEditing(first)
        store.editingText = "опечатка"
        store.commitEditing()
        await store.cancel(second)

        XCTAssertEqual(store.outgoing.map(\.text), ["опечатка"])
    }

    func testUnconfirmedRetryWarnsAndUpdatesSameItemWithoutDuplicate() async {
        let env = TestEnvironment()
        env.api.sendHandler = { _, _ in throw APIError.connection(mayHaveReachedServer: true) }
        let chat = env.makeChat()
        let store = chat.conversation(for: "a@channel")
        store.updateDraft("важное")
        await store.send()
        guard let id = store.outgoing.first?.id else { return XCTFail("нет сообщения") }
        XCTAssertEqual(store.outgoing.first?.status, .unconfirmed)

        await store.retry(id)
        XCTAssertEqual(store.retryCandidate?.id, id)
        XCTAssertEqual(env.api.sendCalls.count, 1)

        env.api.sendHandler = { _, _ in 99 }
        await store.confirmRetry(id)
        XCTAssertEqual(store.outgoing.map(\.id), [id])
        XCTAssertEqual(store.outgoing.first?.serverId, 99)

        env.api.messagesHandler = { _, _ in [Fixtures.message(99, author: "anton", text: "важное")] }
        await store.loadLatest()
        XCTAssertTrue(store.outgoing.isEmpty)
        XCTAssertEqual(store.rows.count, 1)
    }

    func testRemovingUnconfirmedUnblocksQueue() async {
        let env = TestEnvironment()
        env.api.sendHandler = { _, text in
            if text == "первое" { throw APIError.server(status: 500) }
            return 7
        }
        let chat = env.makeChat()
        let store = chat.conversation(for: "a@channel")
        chat.setOnline(false)
        store.updateDraft("первое"); await store.send()
        store.updateDraft("второе"); await store.send()
        chat.setOnline(true)
        await chat.processQueues()
        guard let blocked = store.outgoing.first?.id else { return XCTFail("нет сообщения") }

        await store.cancel(blocked)

        XCTAssertEqual(store.outgoing.map(\.text), ["второе"])
        XCTAssertEqual(store.outgoing.first?.status, .sent)
    }

    func testUnauthorizedPausesQueueUntilSameAccountLogsIn() async {
        let env = TestEnvironment()
        env.api.sendHandler = { _, _ in throw APIError.unauthorized }
        let session = env.makeSession(credentials: InMemoryCredentialsStore(Credentials(username: "anton", token: "t")))
        let store = session.currentChat?.conversation(for: "a@channel")
        store?.updateDraft("после входа")
        await store?.send()
        XCTAssertNil(session.currentChat)

        env.api.sendHandler = { _, _ in 5 }
        await session.login(username: "anton", password: "x")
        let restored = session.currentChat?.conversation(for: "a@channel")
        XCTAssertEqual(restored?.outgoing.first?.status, .queued)

        await session.currentChat?.processQueues()
        XCTAssertEqual(restored?.outgoing.first?.status, .sent)
    }

    func testInterruptedSendingIsRestoredAsUnconfirmed() {
        let env = TestEnvironment()
        env.storage.save(["a@channel": ChannelLocalState(draft: "", outgoing: [OutgoingMessage(text: "в пути", status: .sending)])], user: "anton")

        let store = env.makeChat().conversation(for: "a@channel")

        XCTAssertEqual(store.outgoing.first?.status, .unconfirmed)
        XCTAssertEqual(store.outgoing.first?.mayHaveBeenDelivered, true)
    }

    func testWhitespaceOnlyMessageIsNotQueued() async {
        let env = TestEnvironment()
        let store = env.makeChat().conversation(for: "a@channel")
        store.updateDraft("  \n\t ")
        await store.send()
        XCTAssertTrue(store.outgoing.isEmpty)
    }

    func testTextTypedDuringSendingIsKept() async throws {
        let env = TestEnvironment()
        env.api.delay = 80_000_000
        env.api.sendHandler = { _, _ in 7 }
        let chat = env.makeChat()
        let store = chat.conversation(for: "a@channel")
        store.updateDraft("первое")

        let sending = Task { await store.send() }
        try await Task.sleep(nanoseconds: 20_000_000)
        store.updateDraft("второе")
        await sending.value

        XCTAssertEqual(store.draftText, "второе")
        XCTAssertEqual(store.outgoing.first?.status, .sent)
    }

    func testDraftsArePerChannelAndPerAccount() {
        let env = TestEnvironment()
        let first = env.makeChat()
        first.conversation(for: "a@channel").updateDraft("черновик A")
        first.conversation(for: "b@channel").updateDraft("черновик B")

        let restarted = env.makeChat()
        XCTAssertEqual(restarted.conversation(for: "a@channel").draftText, "черновик A")
        XCTAssertEqual(restarted.conversation(for: "b@channel").draftText, "черновик B")
        XCTAssertEqual(env.makeChat(user: "boris").conversation(for: "a@channel").draftText, "")
    }
}

final class DecodingTests: XCTestCase {

    func testDecodesServerMessagesAndSkipsBrokenItems() throws {
        let json = """
        [
          {"id": 3, "from": "a", "to": "x@channel", "data": {"Text": {"text": "hi"}}, "time": 1795774159000},
          {"id": 2, "from": "b", "to": "x@channel", "data": {"Image": {"link": "u/p.jpg"}}},
          {"broken": true},
          {"id": 1, "from": "c", "to": "x@channel", "data": {"Video": {}}}
        ]
        """
        let messages = try JSONDecoder().decode(LossyArray<Message>.self, from: Data(json.utf8)).elements

        XCTAssertEqual(messages.map(\.id), [3, 2, 1])
        XCTAssertEqual(messages[0].content, .text("hi"))
        XCTAssertEqual(messages[1].content, .image(link: "u/p.jpg"))
        XCTAssertEqual(messages[2].content, .unsupported)
    }

    func testCachedMessageRoundTrip() throws {
        let original = [
            Fixtures.message(1, text: "текст"),
            Message(id: 2, author: "b", channel: "x@channel", content: .image(link: "u/p.jpg"), date: nil)
        ]
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode([Message].self, from: data), original)
    }
}
