import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:delivery_marketplace_client/features/admin_stores/media/store_media_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class AdminStoreMediaPanel extends StatelessWidget {
  const AdminStoreMediaPanel({
    super.key,
    required this.storeId,
    required this.service,
    required this.canEdit,
    this.picker,
  });

  final int storeId;
  final StoreMediaService service;
  final bool canEdit;
  final StoreMediaPicker? picker;

  @override
  Widget build(BuildContext context) => Column(
    key: ValueKey('admin-store-media-panel-$storeId'),
    children: [
      _StoreMediaSlot(
        key: ValueKey('admin-store-media-logo-$storeId'),
        storeId: storeId,
        kind: StoreMediaKind.logo,
        service: service,
        canEdit: canEdit,
        picker: picker ?? const FilePickerStoreMediaPicker(),
      ),
      _StoreMediaSlot(
        key: ValueKey('admin-store-media-cover-$storeId'),
        storeId: storeId,
        kind: StoreMediaKind.cover,
        service: service,
        canEdit: canEdit,
        picker: picker ?? const FilePickerStoreMediaPicker(),
      ),
    ],
  );
}

final class _StoreMediaSlot extends StatefulWidget {
  const _StoreMediaSlot({
    super.key,
    required this.storeId,
    required this.kind,
    required this.service,
    required this.canEdit,
    required this.picker,
  });

  final int storeId;
  final StoreMediaKind kind;
  final StoreMediaService service;
  final bool canEdit;
  final StoreMediaPicker picker;

  @override
  State<_StoreMediaSlot> createState() => _StoreMediaSlotState();
}

final class _StoreMediaSlotState extends State<_StoreMediaSlot> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _message;
  bool _hasMedia = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _StoreMediaSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId != widget.storeId || oldWidget.kind != widget.kind) {
      _bytes = null;
      _hasMedia = false;
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final title = widget.kind == StoreMediaKind.logo
        ? l10n.storeLogo
        : l10n.storeCover;
    return Card(
      key: Key('admin-store-media-${widget.kind.name}'),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (_loading)
              SizedBox(
                height: 100,
                child: Center(
                  child: CircularProgressIndicator(
                    key: Key('admin-store-media-${widget.kind.name}-loading'),
                  ),
                ),
              )
            else if (_bytes != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: 100,
                    maxHeight: 220,
                  ),
                  child: Image.memory(
                    _bytes!,
                    key: Key('admin-store-media-${widget.kind.name}-preview'),
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) =>
                        Center(child: Text(l10n.storeMediaLoadFailed)),
                  ),
                ),
              )
            else
              Container(
                key: Key('admin-store-media-${widget.kind.name}-empty'),
                alignment: Alignment.center,
                constraints: const BoxConstraints(minHeight: 100),
                child: Text(l10n.storeMediaMissing),
              ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _message!,
                  key: Key('admin-store-media-${widget.kind.name}-message'),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error == 'load'
                    ? l10n.storeMediaLoadFailed
                    : _error == 'picker'
                    ? l10n.storeMediaInvalidFile
                    : _error == 'delete'
                    ? l10n.storeMediaDeleteFailed
                    : l10n.storeMediaUploadFailed,
                key: Key('admin-store-media-${widget.kind.name}-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              if (_error == 'load')
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: Key('admin-store-media-${widget.kind.name}-retry'),
                    onPressed: _busy ? null : _load,
                    child: Text(l10n.adminRetry),
                  ),
                ),
            ],
            if (_busy) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                key: Key('admin-store-media-${widget.kind.name}-progress'),
              ),
              const SizedBox(height: 4),
              Text(l10n.storeMediaUploading),
            ],
            if (widget.canEdit) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: Key('admin-store-media-${widget.kind.name}-upload'),
                    onPressed: _busy || _loading ? null : _pickAndUpload,
                    icon: const Icon(Icons.upload_file_outlined),
                    label: Text(
                      _hasMedia
                          ? l10n.storeMediaReplace
                          : l10n.storeMediaUpload,
                    ),
                  ),
                  if (_hasMedia)
                    TextButton.icon(
                      key: Key('admin-store-media-${widget.kind.name}-delete'),
                      onPressed: _busy || _loading ? null : _delete,
                      icon: const Icon(Icons.delete_outline),
                      label: Text(l10n.storeMediaDelete),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final bytes = await widget.service.getMedia(
        storeId: widget.storeId,
        kind: widget.kind,
      );
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _hasMedia = bytes != null;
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
      _message = null;
    });
    try {
      final selection = await widget.picker.pickImage();
      if (selection == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      await widget.service.uploadMedia(
        storeId: widget.storeId,
        kind: widget.kind,
        selection: selection,
      );
      if (!mounted) return;
      setState(() {
        _bytes = selection.bytes;
        _hasMedia = true;
        _busy = false;
        _message = AppLocalizations.of(context)!.storeMediaSaved;
      });
    } on StoreMediaPickerException {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'picker';
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'upload';
        });
    }
  }

  Future<void> _delete() async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.service.deleteMedia(
        storeId: widget.storeId,
        kind: widget.kind,
      );
      if (!mounted) return;
      setState(() {
        _bytes = null;
        _hasMedia = false;
        _busy = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = 'delete';
        });
    }
  }
}

final class FilePickerStoreMediaPicker implements StoreMediaPicker {
  const FilePickerStoreMediaPicker();

  @override
  Future<StoreMediaSelection?> pickImage() async {
    final result = await FilePicker.pickFiles(
      type: FileType.image,
      allowMultiple: false,
      withData: true,
    );
    if (result == null) return null;
    final file = result.files.single;
    final bytes = file.bytes;
    final mimeType = _mimeType(file.extension ?? file.name.split('.').last);
    if (bytes == null || bytes.isEmpty || mimeType == null) {
      throw const StoreMediaPickerException();
    }
    return StoreMediaSelection(
      name: file.name,
      bytes: bytes,
      mimeType: mimeType,
    );
  }

  String? _mimeType(String extension) => switch (extension.toLowerCase()) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'webp' => 'image/webp',
    _ => null,
  };
}
