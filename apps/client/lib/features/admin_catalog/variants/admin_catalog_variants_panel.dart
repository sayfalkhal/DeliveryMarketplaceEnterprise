import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/variants/admin_catalog_variants_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class AdminCatalogVariantsPanel extends StatefulWidget {
  const AdminCatalogVariantsPanel({
    super.key,
    required this.apiClient,
    required this.productId,
    required this.canView,
    required this.canAdd,
    required this.canEdit,
    required this.canDelete,
  });

  final ApiClient apiClient;
  final int productId;
  final bool canView;
  final bool canAdd;
  final bool canEdit;
  final bool canDelete;

  @override
  State<AdminCatalogVariantsPanel> createState() =>
      _AdminCatalogVariantsPanelState();
}

final class _AdminCatalogVariantsPanelState
    extends State<AdminCatalogVariantsPanel> {
  late final AdminCatalogVariantsService _service;
  List<CatalogVariant> _variants = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _service = AdminCatalogVariantsService(widget.apiClient);
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminCatalogVariantsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.productId != widget.productId ||
        oldWidget.canView != widget.canView) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 8, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.catalogVariants,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              if (widget.canAdd)
                IconButton(
                  key: Key('admin-catalog-variant-create-${widget.productId}'),
                  tooltip: l10n.catalogCreateVariant,
                  onPressed: _saving ? null : () => _editVariant(),
                  icon: const Icon(Icons.add),
                ),
            ],
          ),
          if (_saving) const LinearProgressIndicator(),
          if (widget.canView && _loading)
            const LinearProgressIndicator()
          else if (widget.canView && _error == 'load')
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.catalogVariantLoadFailed,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.catalogRetry,
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            )
          else if (widget.canView && _variants.isEmpty)
            Text(l10n.catalogVariantEmpty)
          else if (widget.canView)
            for (final variant in _variants)
              ListTile(
                key: Key('admin-catalog-variant-${variant.variantId}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(_kindLabel(variant.kind, l10n)),
                subtitle: Text(variant.localizedName(languageCode)),
                trailing: _actions(variant, l10n),
              ),
          if (_error == 'save')
            Text(
              l10n.catalogVariantSaveFailed,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_error == 'conflict')
            Text(
              l10n.catalogVariantConflict,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_error == 'delete')
            Text(
              l10n.catalogVariantDeleteFailed,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    );
  }

  Widget? _actions(CatalogVariant variant, AppLocalizations l10n) {
    if (!widget.canEdit && !widget.canDelete) return null;
    return Wrap(
      spacing: 0,
      children: [
        if (widget.canEdit)
          IconButton(
            key: Key('admin-catalog-variant-edit-${variant.variantId}'),
            tooltip: l10n.catalogEditVariant,
            onPressed: _saving ? null : () => _editVariant(variant),
            icon: const Icon(Icons.edit_outlined),
          ),
        if (widget.canDelete)
          IconButton(
            key: Key('admin-catalog-variant-delete-${variant.variantId}'),
            tooltip: l10n.catalogDeleteVariant,
            onPressed: _saving ? null : () => _deleteVariant(variant),
            icon: const Icon(Icons.delete_outline),
          ),
      ],
    );
  }

  Future<void> _editVariant([CatalogVariant? variant]) async {
    final l10n = AppLocalizations.of(context)!;
    final result =
        await showDialog<
          ({CatalogVariantKind kind, String nameAr, String nameEn})
        >(
          context: context,
          builder: (_) =>
              _CatalogVariantEditDialog(variant: variant, l10n: l10n),
        );
    if (result == null || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = variant == null
          ? await _service.createVariant(
              productId: widget.productId,
              kind: result.kind,
              nameAr: result.nameAr,
              nameEn: result.nameEn,
            )
          : await _service.updateVariant(
              productId: widget.productId,
              variantId: variant.variantId,
              kind: result.kind,
              nameAr: result.nameAr,
              nameEn: result.nameEn,
            );
      if (!mounted) return;
      setState(() {
        _variants = [
          ..._variants.where((item) => item.variantId != saved.variantId),
          saved,
        ];
        _saving = false;
      });
    } on ApiClientException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = error.code == 'conflict' ? 'conflict' : 'save';
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'save';
        });
    }
  }

  Future<void> _deleteVariant(CatalogVariant variant) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.catalogDeleteVariant),
        content: Text(
          variant.localizedName(Localizations.localeOf(context).languageCode),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.catalogDeleteVariant),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _service.deleteVariant(
        productId: widget.productId,
        variantId: variant.variantId,
      );
      if (mounted) {
        setState(() {
          _variants = _variants
              .where((item) => item.variantId != variant.variantId)
              .toList(growable: false);
          _saving = false;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'delete';
        });
    }
  }

  Future<void> _load() async {
    if (!widget.canView) {
      if (mounted)
        setState(() {
          _loading = false;
          _variants = const [];
        });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final variants = await _service.listVariants(widget.productId);
      if (!mounted) return;
      setState(() {
        _variants = variants;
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
}

String _kindLabel(CatalogVariantKind kind, AppLocalizations l10n) =>
    switch (kind) {
      CatalogVariantKind.size => l10n.catalogVariantSize,
      CatalogVariantKind.color => l10n.catalogVariantColor,
      CatalogVariantKind.flavor => l10n.catalogVariantFlavor,
    };

String? Function(String?) _requiredValidator(AppLocalizations l10n) =>
    (value) => value == null || value.trim().isEmpty
    ? l10n.catalogVariantRequired
    : null;

final class _CatalogVariantEditDialog extends StatefulWidget {
  const _CatalogVariantEditDialog({required this.variant, required this.l10n});

  final CatalogVariant? variant;
  final AppLocalizations l10n;

  @override
  State<_CatalogVariantEditDialog> createState() =>
      _CatalogVariantEditDialogState();
}

final class _CatalogVariantEditDialogState
    extends State<_CatalogVariantEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameAr;
  late final TextEditingController _nameEn;
  late CatalogVariantKind _kind;

  @override
  void initState() {
    super.initState();
    _nameAr = TextEditingController(text: widget.variant?.nameAr ?? '');
    _nameEn = TextEditingController(text: widget.variant?.nameEn ?? '');
    _kind = widget.variant?.kind ?? CatalogVariantKind.size;
  }

  @override
  void dispose() {
    _nameAr.dispose();
    _nameEn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    return AlertDialog(
      title: Text(
        widget.variant == null
            ? l10n.catalogCreateVariant
            : l10n.catalogEditVariant,
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<CatalogVariantKind>(
                key: const Key('admin-catalog-variant-kind'),
                initialValue: _kind,
                decoration: InputDecoration(labelText: l10n.catalogVariants),
                items: [
                  for (final value in CatalogVariantKind.values)
                    DropdownMenuItem(
                      value: value,
                      child: Text(_kindLabel(value, l10n)),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _kind = value);
                },
              ),
              TextFormField(
                key: const Key('admin-catalog-variant-name-ar'),
                controller: _nameAr,
                textDirection: TextDirection.rtl,
                decoration: InputDecoration(labelText: l10n.catalogNameArabic),
                validator: _requiredValidator(l10n),
              ),
              TextFormField(
                key: const Key('admin-catalog-variant-name-en'),
                controller: _nameEn,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l10n.catalogNameEnglish),
                validator: _requiredValidator(l10n),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          key: const Key('admin-catalog-variant-save'),
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.of(
                context,
              ).pop((kind: _kind, nameAr: _nameAr.text, nameEn: _nameEn.text));
            }
          },
          child: Text(MaterialLocalizations.of(context).saveButtonLabel),
        ),
      ],
    );
  }
}
