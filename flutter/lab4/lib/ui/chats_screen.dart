import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../state/session.dart';
import '../state/workspace.dart';
import 'chat_screen.dart';
import 'chats_list.dart';
import 'cached_image.dart';

/// Корневой экран после входа.
///
/// * Портрет: список чатов, при выборе — экран сообщений, при нажатии на
///   картинку — экран просмотра поверх.
/// * Ландшафт (ширина ≥ 600): слева список, справа открытый чат или
///   «Выберите чат».
///
/// Состояние (выбранный чат, загруженные сообщения, черновики, открытая
/// картинка, положение прокрутки) живёт в провайдерах, поэтому поворот
/// ничего не теряет и не вызывает сетевых запросов.
class ChatsScreen extends ConsumerStatefulWidget {
  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  bool _started = false;
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    // Возвращение в приложение — сразу проверяем обновления; уход в фон —
    // сохраняем черновики и очередь.
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(workspaceProvider.notifier).onAppResumed(),
      onPause: () => ref.read(workspaceProvider.notifier).onAppPaused(),
    );
    // Загрузка каналов, показ кэша, очередь, уведомления и WebSocket —
    // один раз на сессию, а не в build().
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _started) return;
      _started = true;
      _startSession();
    });
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  Future<void> _startSession() async {
    final notifier = ref.read(workspaceProvider.notifier);
    // Сначала запрашиваем разрешение на уведомления (при отказе счётчики
    // и остальные функции продолжают работать), затем загружаем каналы.
    await ref.read(chatNotifierProvider).init();
    final allowed = await ref.read(chatNotifierProvider).ensurePermission();
    if (!mounted) return;
    ref.read(workspaceProvider.notifier).setNotificationsAllowed(allowed);
    unawaited(notifier.loadChannels());
    ref.read(activeSocketProvider);
    _openPendingChat();
  }

  /// Переход из уведомления: если пользователь нажал на уведомление, когда
  /// сессия истекла, канал откроется после входа в тот же аккаунт.
  void _openPendingChat() {
    final session = ref.read(sessionControllerProvider);
    if (session is! SessionAuthorized) return;
    final pending = ref
        .read(pendingOpenProvider.notifier)
        .takeFor(session.username);
    if (pending == null) return;
    // Явный выход увеличивает поколение аккаунта: нажатие на уведомление
    // прошлой сессии не открывает чат после нового входа.
    if (pending.accountGeneration != ref.read(accountGenerationProvider)) {
      return;
    }
    ref.read(workspaceProvider.notifier).openChat(pending.chat);
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    final workspace = ref.watch(workspaceProvider);
    final selected = workspace.selectedChat;
    final openImage = workspace.openImage;

    Widget base;
    if (isWide) {
      base = Row(
        children: [
          SizedBox(
            width: 320,
            child: ChatsList(selectedChat: selected),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const _EmptyDetails()
                : ChatScreen(
                    key: ValueKey('wide:$selected'),
                    chat: selected,
                    isWide: true,
                  ),
          ),
        ],
      );
    } else if (selected != null) {
      base = ChatScreen(
        key: ValueKey('portrait:$selected'),
        chat: selected,
        isWide: false,
      );
    } else {
      base = const ChatsList(selectedChat: null);
    }

    // Картинка — верхний слой в Stack, поэтому она остаётся открытой при
    // повороте; после закрытия снова виден тот же чат.
    return PopScope(
      // Картинка → закрыть картинку. Открытый чат (в портрете — переход к
      // списку, в ландшафте — снятие выбора, слева остаётся список).
      // На корневом экране — стандартное поведение платформы.
      canPop: openImage == null && selected == null,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        final notifier = ref.read(workspaceProvider.notifier);
        final state = ref.read(workspaceProvider);
        if (state.openImage != null) {
          notifier.closeImage();
        } else if (state.selectedChat != null) {
          notifier.closeChat();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              base,
              if (openImage != null)
                Positioned.fill(child: ImageViewer(link: openImage)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Правая панель ландшафта без выбранного чата.
class _EmptyDetails extends StatelessWidget {
  const _EmptyDetails();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Text(
        l10n.selectChat,
        style: Theme.of(context).textTheme.titleLarge,
        textAlign: TextAlign.center,
      ),
    );
  }
}

/// Уникальный id для локальных элементов.
String newLocalId() {
  final rnd = Random();
  return 'local-${DateTime.now().microsecondsSinceEpoch}-${rnd.nextInt(1 << 31)}';
}
