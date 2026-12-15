import SwiftUI

struct ConversationView: View {
    @Bindable var store: ConversationStore
    let chat: ChatSession

    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        messages
            .overlay { stateOverlay }
            .overlay(alignment: .top) { topBanner }
            .overlay(alignment: .bottom) { newMessagesButton }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ComposerView(store: store)
            }
            .navigationTitle(ChannelName.display(store.channel))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    refreshButton
                }
            }
            .task {
                await store.loadInitialIfNeeded()
            }
            .confirmationDialog("send.retry.title", isPresented: retryDialogBinding, titleVisibility: .visible, presenting: store.retryCandidate) { item in
                Button("send.retry.check") {
                    Task { await store.loadLatest() }
                }
                Button("send.retry.confirm") {
                    Task { await store.confirmRetry(item.id) }
                }
                Button("queue.remove", role: .destructive) {
                    Task { await store.cancel(item.id) }
                }
                Button("common.cancel", role: .cancel) {}
            } message: { _ in
                Text("send.retry.warning")
            }
            .alert("queue.edit.title", isPresented: editAlertBinding) {
                TextField("composer.placeholder", text: $store.editingText)
                Button("common.save") { store.commitEditing() }
                Button("common.cancel", role: .cancel) { store.editingID = nil }
            }
    }

    private var messages: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                olderHeader
                ForEach(store.rows) { row in
                    MessageRowView(
                        row: row,
                        onOpenImage: { chat.openImage($0) },
                        onRetry: { id in Task { await store.retry(id) } },
                        onReturnToEditor: { store.returnToEditor($0) },
                        onEdit: { store.beginEditing($0) },
                        onCancel: { id in Task { await store.cancel(id) } }
                    )
                }
                Color.clear
                    .frame(height: 1)
                    .id("bottom")
                    .onAppear { store.setBottomVisible(true, isAppActive: scenePhase == .active) }
                    .onDisappear { store.setBottomVisible(false, isAppActive: scenePhase == .active) }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .defaultScrollAnchor(.bottom)
        .scrollPosition(id: $store.scrollAnchor)
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            await store.loadLatest()
        }
        .onChange(of: scenePhase) { _, phase in
            store.setAppActive(phase == .active)
        }
    }

    @ViewBuilder
    private var olderHeader: some View {
        if store.status == .loaded && store.hasMoreOlder && !store.messages.isEmpty {
            Group {
                if store.isLoadingOlder {
                    ProgressView()
                        .accessibilityLabel(Text("messages.older.loading"))
                } else if let problem = store.olderProblem {
                    VStack(spacing: 8) {
                        Text("messages.older.failed")
                            .font(.footnote.weight(.semibold))
                        Text(problem.messageKey)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("common.retry") {
                            Task { await store.loadOlder() }
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                    }
                    .multilineTextAlignment(.center)
                } else {
                    Button("messages.older.load") {
                        Task { await store.loadOlder() }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .id("older")
        }
    }

    @ViewBuilder
    private var stateOverlay: some View {
        if store.rows.isEmpty {
            switch store.status {
            case .idle, .loading:
                ProgressView("messages.loading")
            case .failed(.connection):
                ContentUnavailableView {
                    Label("chat.notLoaded.title", systemImage: "icloud.slash")
                } description: {
                    Text("chat.notLoaded.message")
                } actions: {
                    Button("common.retry") {
                        Task { await store.loadLatest() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .failed(let problem):
                ContentUnavailableView {
                    Label("messages.error.title", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(problem.messageKey)
                } actions: {
                    Button("common.retry") {
                        Task { await store.loadLatest() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            case .loaded:
                ContentUnavailableView {
                    Label("messages.empty.title", systemImage: "bubble.left")
                } description: {
                    Text("messages.empty.message")
                }
            }
        }
    }

    @ViewBuilder
    private var topBanner: some View {
        Group {
            if !chat.isOnline && !store.rows.isEmpty {
                StatusBanner(titleKey: "offline.savedData", problem: nil, systemImage: "wifi.slash", onRetry: nil, onDismiss: nil)
            } else if let problem = store.refreshProblem {
                StatusBanner(
                    titleKey: "cache.savedData",
                    problem: problem,
                    systemImage: "exclamationmark.triangle.fill",
                    onRetry: { Task { await store.loadLatest() } },
                    onDismiss: { store.dismissRefreshProblem() }
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    @ViewBuilder
    private var newMessagesButton: some View {
        if store.hasNewBelow {
            Button {
                withAnimation { store.scrollToLatest() }
            } label: {
                Label("messages.newBelow", systemImage: "arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .shadow(radius: 4, y: 2)
            .padding(.bottom, 12)
        }
    }

    private var refreshButton: some View {
        Button {
            Task { await store.loadLatest() }
        } label: {
            if store.isRefreshing {
                ProgressView()
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
        .disabled(store.isRefreshing)
        .accessibilityLabel(Text("messages.refresh"))
    }

    private var retryDialogBinding: Binding<Bool> {
        Binding(
            get: { store.retryCandidate != nil },
            set: { isPresented in
                if !isPresented { store.retryCandidate = nil }
            }
        )
    }

    private var editAlertBinding: Binding<Bool> {
        Binding(
            get: { store.editingID != nil },
            set: { isPresented in
                if !isPresented { store.editingID = nil }
            }
        )
    }
}
