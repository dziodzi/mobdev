import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../state/session.dart';

/// Полноэкранный просмотр картинки из /img/.
///
/// Индикатор загрузки, ошибка с кнопкой «Повторить», увеличение жестом
/// (pinch-to-zoom + double tap), закрытие кнопкой/системной «Назад» —
/// возврат в тот же чат.
class ImageViewer extends ConsumerStatefulWidget {
  const ImageViewer({super.key, required this.link});

  final String link;

  @override
  ConsumerState<ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends ConsumerState<ImageViewer> {
  int _attempt = 0;
  final TransformationController _transform = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
  }

  @override
  void didUpdateWidget(covariant ImageViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.link != widget.link) {
      _attempt = 0;
      _transform.value = Matrix4.identity();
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final api = ref.read(chatApiProvider);
    final url = api.imgUrl(widget.link);
    return Material(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          InteractiveViewer(
            transformationController: _transform,
            minScale: 1,
            maxScale: 5,
            child: Image.network(
              url,
              key: ValueKey('$url#$_attempt'),
              fit: BoxFit.contain,
              semanticLabel: widget.link,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                final total = progress.expectedTotalBytes;
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CircularProgressIndicator(color: Colors.white),
                      if (total != null && total > 0) ...[
                        const SizedBox(height: 12),
                        Text(
                          '${(progress.cumulativeBytesLoaded * 100 / total).round()}%',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ],
                  ),
                );
              },
              errorBuilder: (context, error, stack) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white,
                          size: 48,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          l10n.imageErrorNetwork,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                        const SizedBox(height: 16),
                        FilledButton.tonal(
                          onPressed: () => setState(() => _attempt++),
                          child: Text(l10n.messageImageRetry),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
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
