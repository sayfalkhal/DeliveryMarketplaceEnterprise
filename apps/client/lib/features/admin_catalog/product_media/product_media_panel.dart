import 'dart:typed_data';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/product_media/product_media_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

final class ProductMediaPanel extends StatefulWidget {
  const ProductMediaPanel({
    super.key,
    required this.apiClient,
    required this.productId,
    required this.isVisible,
    required this.canView,
    required this.canEdit,
    this.onVisibilityChanged,
    this.picker,
  });

  final ApiClient apiClient;
  final int productId;
  final bool isVisible;
  final bool canView;
  final bool canEdit;
  final ValueChanged<bool>? onVisibilityChanged;
  final ProductImagePicker? picker;

  @override
  State<ProductMediaPanel> createState() => _ProductMediaPanelState();
}

final class _ProductMediaPanelState extends State<ProductMediaPanel> {
  late final ProductMediaService _service;
  List<_ProductMediaPreview> _media = const [];
  late bool _isVisible;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = ProductMediaService(widget.apiClient);
    _isVisible = widget.isVisible;
    _load();
  }

  @override
  void didUpdateWidget(covariant ProductMediaPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId) _load();
    if (oldWidget.isVisible != widget.isVisible) _isVisible = widget.isVisible;
    if (oldWidget.canView != widget.canView) _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.canEdit)
          SwitchListTile(
            key: Key('admin-product-${widget.productId}-visibility'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              _isVisible ? l10n.productMediaVisible : l10n.productMediaHidden,
            ),
            value: _isVisible,
            onChanged: _busy ? null : _setVisibility,
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.productMediaTitle,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (widget.canEdit)
              IconButton(
                key: Key('admin-product-${widget.productId}-media-upload'),
                tooltip: l10n.productMediaUpload,
                onPressed: _busy || (widget.canView && _loading)
                    ? null
                    : _pickAndUpload,
                icon: const Icon(Icons.add_photo_alternate_outlined),
              ),
          ],
        ),
        if (widget.canView) ...[
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_error == 'load')
            Row(
              children: [
                Expanded(child: Text(l10n.productMediaLoadFailed)),
                IconButton(
                  tooltip: l10n.adminRetry,
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            )
          else if (_media.isEmpty)
            Text(l10n.productMediaEmpty)
          else
            SizedBox(
              height: 190,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _media.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) => _mediaCard(index, l10n),
              ),
            ),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_error == 'save')
          Text(
            l10n.productMediaSaveFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_error == 'delete')
          Text(
            l10n.productMediaDeleteFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_error == 'visibility')
          Text(
            l10n.productMediaVisibilityFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (_error == 'picker')
          Text(
            l10n.storeMediaInvalidFile,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  Widget _mediaCard(int index, AppLocalizations l10n) {
    final item = _media[index];
    return SizedBox(
      width: 160,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              Expanded(
                child: Image.memory(
                  item.bytes,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.broken_image_outlined),
                ),
              ),
              if (item.media.isPrimary)
                Chip(
                  avatar: const Icon(Icons.star, size: 16),
                  label: Text(l10n.productMediaPrimary),
                ),
              if (widget.canEdit)
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    IconButton(
                      key: Key(
                        'admin-product-media-${item.media.mediaId}-primary',
                      ),
                      tooltip: l10n.productMediaSetPrimary,
                      onPressed: _busy || item.media.isPrimary
                          ? null
                          : () => _update(
                              item,
                              position: item.media.position,
                              isPrimary: true,
                            ),
                      icon: const Icon(Icons.star_border),
                    ),
                    IconButton(
                      key: Key('admin-product-media-${item.media.mediaId}-up'),
                      tooltip: l10n.productMediaMoveUp,
                      onPressed: _busy || index == 0
                          ? null
                          : () => _move(index, -1),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    IconButton(
                      key: Key(
                        'admin-product-media-${item.media.mediaId}-down',
                      ),
                      tooltip: l10n.productMediaMoveDown,
                      onPressed: _busy || index == _media.length - 1
                          ? null
                          : () => _move(index, 1),
                      icon: const Icon(Icons.arrow_forward),
                    ),
                    IconButton(
                      key: Key(
                        'admin-product-media-${item.media.mediaId}-delete',
                      ),
                      tooltip: l10n.productMediaDelete,
                      onPressed: _busy ? null : () => _delete(item),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _load() async {
    if (!widget.canView) {
      setState(() {
        _media = const [];
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final metadata = await _service.list(widget.productId);
      final previews = await Future.wait([
        for (final item in metadata)
          _service
              .get(widget.productId, item.mediaId)
              .then((bytes) => _ProductMediaPreview(item, bytes)),
      ]);
      if (!mounted) return;
      previews.sort((a, b) => a.media.position.compareTo(b.media.position));
      setState(() {
        _media = previews;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'load';
      });
    }
  }

  Future<void> _pickAndUpload() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final selection =
          await (widget.picker ?? const FilePickerProductImagePicker())
              .pickImage();
      if (selection == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await _service.upload(
        widget.productId,
        selection.bytes,
        selection.contentType,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await _load();
    } on ProductImagePickerException {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'picker';
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'save';
        });
    }
  }

  Future<void> _update(
    _ProductMediaPreview item, {
    required int position,
    required bool isPrimary,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.update(
        productId: widget.productId,
        mediaId: item.media.mediaId,
        position: position,
        isPrimary: isPrimary,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'save';
        });
    }
  }

  Future<void> _move(int index, int delta) async {
    final target = index + delta;
    if (target < 0 || target >= _media.length) return;
    final current = _media[index];
    final adjacent = _media[target];
    final temporaryPosition =
        _media
            .map((item) => item.media.position)
            .fold<int>(
              -1,
              (maximum, value) => value > maximum ? value : maximum,
            ) +
        1;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.update(
        productId: widget.productId,
        mediaId: current.media.mediaId,
        position: temporaryPosition,
        isPrimary: current.media.isPrimary,
      );
      await _service.update(
        productId: widget.productId,
        mediaId: adjacent.media.mediaId,
        position: current.media.position,
        isPrimary: adjacent.media.isPrimary,
      );
      await _service.update(
        productId: widget.productId,
        mediaId: current.media.mediaId,
        position: adjacent.media.position,
        isPrimary: current.media.isPrimary,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'save';
        });
    }
  }

  Future<void> _delete(_ProductMediaPreview item) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.delete(widget.productId, item.media.mediaId);
      if (!mounted) return;
      setState(() => _busy = false);
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'delete';
        });
    }
  }

  Future<void> _setVisibility(bool value) async {
    final oldValue = _isVisible;
    setState(() {
      _isVisible = value;
      _busy = true;
      _error = null;
    });
    try {
      final saved = await _service.setVisible(widget.productId, value);
      if (!mounted) return;
      setState(() {
        _isVisible = saved;
        _busy = false;
      });
      widget.onVisibilityChanged?.call(saved);
    } catch (_) {
      if (mounted)
        setState(() {
          _isVisible = oldValue;
          _busy = false;
          _error = 'visibility';
        });
    }
  }
}

final class ProductImageSelection {
  const ProductImageSelection(this.bytes, this.contentType);
  final Uint8List bytes;
  final String contentType;
}

abstract interface class ProductImagePicker {
  Future<ProductImageSelection?> pickImage();
}

final class ProductImagePickerException implements Exception {
  const ProductImagePickerException();
}

final class FilePickerProductImagePicker implements ProductImagePicker {
  const FilePickerProductImagePicker();

  @override
  Future<ProductImageSelection?> pickImage() async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file == null) return null;
    final extension = (file.extension ?? file.name.split('.').last)
        .toLowerCase();
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
    final bytes = await file.readAsBytes();
    if (contentType == null || bytes.isEmpty)
      throw const ProductImagePickerException();
    return ProductImageSelection(bytes, contentType);
  }
}

final class _ProductMediaPreview {
  const _ProductMediaPreview(this.media, this.bytes);
  final ProductMedia media;
  final Uint8List bytes;
}
