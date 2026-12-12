import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

class ImagePage extends StatefulWidget {
  const ImagePage({
    super.key,
    required this.url,
    this.cachedFile,
    this.onDownload,
  });

  final String url;
  final File? cachedFile;
  final Future<File?> Function()? onDownload;

  @override
  State<ImagePage> createState() => _ImagePageState();
}

class _ImagePageState extends State<ImagePage> {
  int _attempt = 0;
  File? _file;
  bool _needsNetwork = false;

  @override
  void initState() {
    super.initState();
    _file = widget.cachedFile;
    if (_file == null) unawaited(_tryDownload());
  }

  Future<void> _tryDownload() async {
    final download = widget.onDownload;
    if (download == null) {
      if (mounted) setState(() => _needsNetwork = true);
      return;
    }
    try {
      final file = await download();
      if (!mounted) return;
      setState(() {
        _file = file;
        _needsNetwork = file == null;
        _attempt++;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _needsNetwork = true);
    }
  }

  Future<void> _retry() async {
    await NetworkImage(widget.url).evict();
    if (!mounted) return;
    setState(() {
      _needsNetwork = false;
      _attempt++;
    });
    await _tryDownload();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final file = _file;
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
          child: file != null
              ? Image.file(file, key: ValueKey('file-$_attempt'))
              : Image.network(
                  widget.url,
                  key: ValueKey(_attempt),
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const CircularProgressIndicator();
                  },
                  errorBuilder: (_, _, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _needsNetwork
                            ? l10n.imageNeedsNetwork
                            : l10n.imageLoadFailed,
                      ),
                      TextButton(onPressed: _retry, child: Text(l10n.retry)),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
