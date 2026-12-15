import SwiftUI

struct ChannelListView: View {
    @Bindable var chat: ChatSession
    let highlightsSelection: Bool
    let onLogout: () -> Void

    @State private var isConfirmingLogout = false

    var body: some View {
        content
            .navigationTitle("chats.title")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isConfirmingLogout = true
                    } label: {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                    }
                    .accessibilityLabel(Text("logout.button"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    notificationsMenu
                }
            }
            .confirmationDialog("logout.confirm.title", isPresented: $isConfirmingLogout, titleVisibility: .visible) {
                Button("logout.button", role: .destructive, action: onLogout)
                Button("common.cancel", role: .cancel) {}
            } message: {
                Text("logout.confirm.message")
            }
    }

    private var notificationsMenu: some View {
        Menu {
            Toggle("notifications.toggle", isOn: Binding(
                get: { chat.notificationsEnabled },
                set: { enabled in Task { await chat.setNotificationsEnabled(enabled) } }
            ))
        } label: {
            Image(systemName: chat.notificationsEnabled ? "bell.fill" : "bell.slash")
        }
        .accessibilityLabel(Text("notifications.toggle"))
    }

    @ViewBuilder
    private var content: some View {
        switch chat.channelsStatus {
        case .idle, .loading:
            ProgressView("chats.loading")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let problem):
            ContentUnavailableView {
                Label("chats.error.title", systemImage: "wifi.exclamationmark")
            } description: {
                Text(problem.messageKey)
            } actions: {
                Button("common.retry") {
                    Task { await chat.reloadChannels() }
                }
                .buttonStyle(.borderedProminent)
            }
        case .loaded:
            if chat.channels.isEmpty {
                ContentUnavailableView {
                    Label("chats.empty.title", systemImage: "bubble.left.and.bubble.right")
                } description: {
                    Text("chats.empty.message")
                } actions: {
                    Button("common.refresh") {
                        Task { await chat.reloadChannels() }
                    }
                }
            } else {
                list
            }
        }
    }

    private var list: some View {
        List {
            banner
            ForEach(chat.channels, id: \.self) { channel in
                row(for: channel)
            }
        }
        .listStyle(.plain)
        .refreshable {
            await chat.reloadChannels()
        }
    }

    @ViewBuilder
    private var banner: some View {
        if !chat.isOnline {
            StatusBanner(titleKey: "offline.savedData", problem: nil, systemImage: "wifi.slash", onRetry: nil, onDismiss: nil)
                .listRowSeparator(.hidden)
        } else if let problem = chat.channelsRefreshProblem {
            StatusBanner(
                titleKey: "cache.savedData",
                problem: problem,
                systemImage: "exclamationmark.triangle.fill",
                onRetry: { Task { await chat.reloadChannels() } },
                onDismiss: { chat.dismissChannelsRefreshProblem() }
            )
            .listRowSeparator(.hidden)
        }
    }

    private func row(for channel: String) -> some View {
        let isSelected = highlightsSelection && chat.selectedChannel == channel
        let isMuted = chat.isMuted(channel)
        return Button {
            chat.select(channel)
        } label: {
            ChannelRow(channel: channel, isSelected: isSelected, isMuted: isMuted, unread: chat.unreadCount(for: channel))
        }
        .buttonStyle(.plain)
        .listRowBackground(isSelected ? Color.accentColor : nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .swipeActions(edge: .trailing) {
            Button {
                chat.toggleMute(channel)
            } label: {
                Label(isMuted ? LocalizedStringKey("channel.unmute") : LocalizedStringKey("channel.mute"), systemImage: isMuted ? "bell" : "bell.slash")
            }
            .tint(.indigo)
        }
        .contextMenu {
            Button {
                chat.toggleMute(channel)
            } label: {
                Label(isMuted ? LocalizedStringKey("channel.unmute") : LocalizedStringKey("channel.mute"), systemImage: isMuted ? "bell" : "bell.slash")
            }
        }
    }
}

struct ChannelRow: View {
    let channel: String
    let isSelected: Bool
    let isMuted: Bool
    let unread: Int

    var body: some View {
        HStack(spacing: 12) {
            AvatarCircle(initial: ChannelName.initial(channel), size: 46)
            Text(verbatim: ChannelName.display(channel))
                .font(unread > 0 ? .headline.weight(.bold) : .headline)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .lineLimit(2)
            Spacer(minLength: 0)
            if isMuted {
                Image(systemName: "bell.slash.fill")
                    .font(.caption)
                    .foregroundStyle(isSelected ? Color.white : Color.secondary)
                    .accessibilityLabel(Text("channel.muted"))
            }
            if unread > 0 {
                UnreadBadge(count: unread, isMuted: isMuted)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}
