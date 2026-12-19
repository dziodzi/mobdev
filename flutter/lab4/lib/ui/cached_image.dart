import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/api/chat_api.dart';
import '../l10n/app_localizations.dart';
import '../state/session.dart';
import '../state/workspace.dart';

/// Миниатюра изображения сообщения: сначала из локального кэша, затем из
/// сети (результат складывается в кэш). Если миниатюра уже в кэше,
/// показывается сразу, даже без сети.
class CachedThumbImage extends ConsumerStatefulWidget {
  const CachedThumbImage({
    super.key,
    required this.link,
    required this.onTap,
    required this.errorText,
    required this.retryLabel,
    required this.openLabel,
  });

  final String link;
  final VoidCallback onTap;
  final String errorText;
  final String retryLabel;
  final String openLabel;

  @override
  ConsumerState<CachedThumbImage> createState() => _CachedThumbImageState();
}

class _CachedThumbImageState extends ConsumerState<CachedThumbImage> {
  int _attempt = 0;
  Uint8List? _cached;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CachedThumbImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.link != widget.link) {
      _cached = null;
      _failed = false;
      _loading = true;
      _load();
    }
  }

  String? get _account {
    final session = ref.read(sessionControllerProvider);
    return session is SessionAuthorized ? session.username : null;
  }

  Future<void> _load() async {
    final account = _account;
    if (account == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final cache = ref.read(imageCacheProvider);
    final downloader = ref.read(imageDownloaderProvider);
    final api = ref.read(chatApiProvider);
    // 1. Из кэша — сразу.
    final cached = await cache.readThumb(account, widget.link);
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _cached = cached;
        _loading = false;
      });
      return;
    }
    // 2. Из сети — и складываем в кэш.
    try {
      final bytes = await downloader.download(api.thumbUrl(widget.link));
      await cache.saveThumb(account, widget.link, bytes);
      if (!mounted) return;
      setState(() {
        _cached = bytes;
        _loading = false;
        _failed = false;
      });
    } on ApiException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _retry() {
    setState(() {
      _attempt++;
      _loading = true;
      _failed = false;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (_cached != null) {
      child = Image.memory(
        _cached!,
        // Ключ с попыткой: после «Повторить» виджет пересозывается.
        key: ValueKey('${widget.link}#$_attempt'),
        fit: BoxFit.cover,
        semanticLabel: widget.openLabel,
      );
    } else if (_failed || !_loading) {
      child = Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.broken_image_outlined),
            const SizedBox(height: 4),
            Text(widget.errorText, textAlign: TextAlign.center),
            TextButton(onPressed: _retry, child: Text(widget.retryLabel)),
          ],
        ),
      );
    } else {
      child = const SizedBox(
        width: 160,
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Semantics(
      button: true,
      label: widget.openLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240, maxHeight: 240),
            // Пока картинка не декодирована/при ошибке — зарезервированная
            // область, чтобы элемент оставался нажимаемым.
            child: SizedBox(width: 200, height: 140, child: Center(child: child)),
          ),
        ),
      ),
    );
  }
}

/// Полноэкранный просмотр картинки из /img/.
///
/// * Если полная картинка есть в локальном кэше — показываем её (в том
///   числе без сети).
/// * Если её нет, а сети нет или загрузка не удалась — объясняем, что для
///   загрузки нужен интернет, и показываем сохранённую миниатюру, если она
///   есть в кэше.
/// * Увеличение жестом (pinch-to-zoom + double tap), закрытие кнопкой или
///   системной «Назад» — возврат в тот же чат.
class ImageViewer extends ConsumerStatefulWidget {
  const ImageViewer({super.key, required this.link});

  final String link;

  @override
  ConsumerState<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends ConsumerState<ImageViewer> {
  final TransformationController _transform = TransformationController();
  bool _zoomed = false;

  Uint8List? _full;
  Uint8List? _thumb;
  bool _loading = true;
  bool _needsNetwork = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
    _load();
  }

  @override
  void didUpdateWidget(covariant ImageViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.link != widget.link) {
      _attempt = 0;
      _full = null;
      _thumb = null;
      _needsNetwork = false;
      _loading = true;
      _transform.value = Matrix4.identity();
      _load();
    }
  }

  @override
  void dispose() {
    _transform.removeListener(_onTransform);
    _transform.dispose();
    super.dispose();
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed && mounted) setState(() => _zoomed = zoomed);
  }

  void _close() {
    ref.read(workspaceProvider.notifier).closeImage();
  }

  String? get _account {
    final session = ref.read(sessionControllerProvider);
    return session is SessionAuthorized ? session.username : null;
  }

  Future<void> _load() async {
    final account = _account;
    if (account == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final cache = ref.read(imageCacheProvider);
    final downloader = ref.read(imageDownloaderProvider);
    final api = ref.read(chatApiProvider);

    // Миниатюра из кэша — на случай, если полную скачать не удастся.
    final thumb = await cache.readThumb(account, widget.link);
    if (!mounted) return;
    if (thumb != null) setState(() => _thumb = thumb);

    // Полная картинка из кэша — показываем сразу.
    final cachedFull = await cache.readFull(account, widget.link);
    if (!mounted) return;
    if (cachedFull != null) {
      setState(() {
        _full = cachedFull;
        _loading = false;
        _needsNetwork = false;
      });
      return;
    }

    // Качаем полную картинку и складываем в кэш.
    try {
      final bytes = await downloader.download(api.imgUrl(widget.link));
      await cache.saveFull(account, widget.link, bytes);
      if (!mounted) return;
      setState(() {
        _full = bytes;
        _loading = false;
        _needsNetwork = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _needsNetwork =
            e.kind == ApiErrorKind.network || e.kind == ApiErrorKind.server;
      });
    }
  }

  void _retry() {
    setState(() {
      _attempt++;
      _loading = true;
      _needsNetwork = false;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final Widget content;
    if (_full != null) {
      content = InteractiveViewer(
        transformationController: _transform,
        minScale: 1,
        maxScale: 5,
        child: Image.memory(
          _full!,
          key: ValueKey('${widget.link}#$_attempt'),
          fit: BoxFit.contain,
          semanticLabel: widget.link,
        ),
      );
    } else if (_loading) {
      content = const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    } else {
      final thumb = _thumb;
      content = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (thumb != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    thumb,
                    fit: BoxFit.contain,
                    height: 220,
                    semanticLabel: widget.link,
                  ),
                )
              else
                const Icon(
                  Icons.broken_image_outlined,
                  color: Colors.white,
                  size: 48,
                ),
              const SizedBox(height: 12),
              Text(
                _needsNetwork
                    ? l10n.imageNeedsNetwork
                    : l10n.imageErrorServer,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: _retry,
                child: Text(l10n.messageImageRetry),
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          content,
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: l10n.imageClose,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black54,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.close),
                    onPressed: _close,
                  ),
                  const Spacer(),
                  if (_zoomed)
                    IconButton(
                      tooltip: l10n.imageClose,
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black54,
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.center_focus_strong),
                      onPressed: () => _transform.value = Matrix4.identity(),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
