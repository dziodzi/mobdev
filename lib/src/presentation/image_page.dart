import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

class ImagePage extends StatefulWidget {
  const ImagePage({super.key, required this.url});

  final String url;

  @override
  State<ImagePage> createState() => _ImagePageState();
}

class _ImagePageState extends State<ImagePage> {
  int _attempt = 0;

  Future<void> _retry() async {
    await NetworkImage(widget.url).evict();
    if (!mounted) return;
    setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: l10n.closeImage,
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.close),
        ),
      ),
      body: Center(
        child: InteractiveViewer(
          child: Image.network(
            widget.url,
            key: ValueKey(_attempt),
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return const CircularProgressIndicator();
            },
            errorBuilder: (_, _, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l10n.imageLoadFailed),
                TextButton(onPressed: _retry, child: Text(l10n.retry)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
