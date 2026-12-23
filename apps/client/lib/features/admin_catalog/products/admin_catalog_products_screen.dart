import 'dart:async';

import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_branches/admin_branches_service.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/products/admin_catalog_products_service.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/branch_items/branch_items_panel.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/bulk_prices/bulk_branch_price_panel.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/excel_import/catalog_excel_import_panel.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/product_media/product_media_panel.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/price_history/branch_item_price_history_panel.dart';
import 'package:delivery_marketplace_client/features/admin_catalog/variants/admin_catalog_variants_panel.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class AdminCatalogProductsScreen extends StatelessWidget {
  const AdminCatalogProductsScreen({
    super.key,
    required this.apiClient,
    required this.canViewProducts,
    required this.canAddProduct,
    required this.canEditProducts,
    required this.canDeleteProducts,
    required this.canViewCategories,
    required this.canAddCategories,
    required this.canEditCategories,
    required this.canDeleteCategories,
  });

  final ApiClient apiClient;
  final bool canViewProducts;
  final bool canAddProduct;
  final bool canEditProducts;
  final bool canDeleteProducts;
  final bool canViewCategories;
  final bool canAddCategories;
  final bool canEditCategories;
  final bool canDeleteCategories;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final canSeeCategories =
        canViewCategories ||
        canAddCategories ||
        canEditCategories ||
        canDeleteCategories;
    final canSeeProducts =
        canViewProducts ||
        canAddProduct ||
        canEditProducts ||
        canDeleteProducts;
    if (!canSeeCategories && !canSeeProducts) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.catalogTitle)),
        body: const SizedBox.shrink(),
      );
    }
    return DefaultTabController(
      length: (canSeeCategories ? 1 : 0) + (canSeeProducts ? 1 : 0),
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.catalogTitle),
          bottom: TabBar(
            tabs: [
              if (canSeeCategories) Tab(text: l10n.catalogCategories),
              if (canSeeProducts) Tab(text: l10n.catalogProducts),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            if (canSeeCategories)
              _CategoriesPane(
                service: AdminCatalogProductsService(apiClient),
                canView: canViewCategories,
                canAdd: canAddCategories,
                canEdit: canEditCategories,
                canDelete: canDeleteCategories,
              ),
            if (canSeeProducts)
              _ProductsPane(
                apiClient: apiClient,
                service: AdminCatalogProductsService(apiClient),
                canView: canViewProducts,
                canAdd: canAddProduct,
                canEdit: canEditProducts,
                canDelete: canDeleteProducts,
                canViewCategories: canViewCategories,
              ),
          ],
        ),
      ),
    );
  }
}

final class _CategoriesPane extends StatefulWidget {
  const _CategoriesPane({
    required this.service,
    required this.canView,
    required this.canAdd,
    required this.canEdit,
    required this.canDelete,
  });

  final AdminCatalogProductsService service;
  final bool canView;
  final bool canAdd;
  final bool canEdit;
  final bool canDelete;

  @override
  State<_CategoriesPane> createState() => _CategoriesPaneState();
}

final class _CategoriesPaneState extends State<_CategoriesPane> {
  List<CatalogCategory> _categories = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    if (!widget.canView) {
      return Center(
        child: widget.canAdd
            ? FilledButton.icon(
                key: const Key('admin-catalog-category-create'),
                onPressed: _saving ? null : () => _editCategory(),
                icon: const Icon(Icons.add),
                label: Text(l10n.catalogCreateCategory),
              )
            : Text(l10n.catalogCategories),
      );
    }
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error == 'load') {
      return _loadError(context, l10n, _load);
    }
    return ListView(
      key: const Key('admin-catalog-categories'),
      padding: const EdgeInsets.all(16),
      children: [
        if (_message != null) Text(_message!),
        if (_error == 'save' || _error == 'delete')
          Text(
            _error == 'delete'
                ? l10n.catalogDeleteFailed
                : l10n.catalogSaveFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (widget.canAdd)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.icon(
              key: const Key('admin-catalog-category-create'),
              onPressed: _saving ? null : () => _editCategory(),
              icon: const Icon(Icons.add),
              label: Text(l10n.catalogCreateCategory),
            ),
          ),
        if (_categories.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(l10n.catalogEmpty, textAlign: TextAlign.center),
          ),
        for (final category in _categories.where(
          (item) => item.parentCategoryId == null,
        ))
          Card(
            key: Key('admin-catalog-category-${category.categoryId}'),
            child: Column(
              children: [
                ListTile(
                  title: Text(category.localizedName(languageCode)),
                  subtitle: Text('${category.nameAr} · ${category.nameEn}'),
                  trailing: _categoryActions(category, l10n),
                ),
                for (final child in _categories.where(
                  (item) => item.parentCategoryId == category.categoryId,
                ))
                  ListTile(
                    key: Key('admin-catalog-category-${child.categoryId}'),
                    contentPadding: const EdgeInsetsDirectional.only(
                      start: 32,
                      end: 16,
                    ),
                    leading: const Icon(Icons.subdirectory_arrow_right),
                    title: Text(child.localizedName(languageCode)),
                    subtitle: Text('${child.nameAr} · ${child.nameEn}'),
                    trailing: _categoryActions(child, l10n),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget? _categoryActions(CatalogCategory category, AppLocalizations l10n) {
    if (!widget.canEdit && !widget.canDelete) return null;
    return Wrap(
      spacing: 4,
      children: [
        if (widget.canEdit)
          IconButton(
            key: Key('admin-catalog-category-edit-${category.categoryId}'),
            tooltip: l10n.catalogEditCategory,
            onPressed: _saving ? null : () => _editCategory(category),
            icon: const Icon(Icons.edit_outlined),
          ),
        if (widget.canDelete)
          IconButton(
            key: Key('admin-catalog-category-delete-${category.categoryId}'),
            tooltip: l10n.catalogDeleteCategory,
            onPressed: _saving ? null : () => _deleteCategory(category),
            icon: const Icon(Icons.delete_outline),
          ),
      ],
    );
  }

  Future<void> _editCategory([CatalogCategory? category]) async {
    final l10n = AppLocalizations.of(context)!;
    final nameAr = TextEditingController(text: category?.nameAr ?? '');
    final nameEn = TextEditingController(text: category?.nameEn ?? '');
    int? parentId = category?.parentCategoryId;
    final roots = _categories
        .where(
          (item) =>
              item.parentCategoryId == null &&
              item.categoryId != category?.categoryId,
        )
        .toList(growable: false);
    final formKey = GlobalKey<FormState>();
    try {
      final result = await showDialog<({int? parentId})>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text(
              category == null
                  ? l10n.catalogCreateCategory
                  : l10n.catalogEditCategory,
            ),
            content: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      key: const Key('admin-catalog-category-name-ar'),
                      controller: nameAr,
                      textDirection: TextDirection.rtl,
                      decoration: InputDecoration(
                        labelText: l10n.catalogNameArabic,
                      ),
                      validator: _requiredValidator(l10n),
                    ),
                    TextFormField(
                      key: const Key('admin-catalog-category-name-en'),
                      controller: nameEn,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: l10n.catalogNameEnglish,
                      ),
                      validator: _requiredValidator(l10n),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      key: const Key('admin-catalog-category-parent'),
                      initialValue: parentId,
                      decoration: InputDecoration(
                        labelText: l10n.catalogParentCategory,
                      ),
                      items: [
                        DropdownMenuItem<int?>(
                          value: null,
                          child: Text(l10n.catalogCategories),
                        ),
                        for (final root in roots)
                          DropdownMenuItem<int?>(
                            value: root.categoryId,
                            child: Text(
                              root.localizedName(
                                Localizations.localeOf(context).languageCode,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setDialogState(() => parentId = value),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(
                  MaterialLocalizations.of(context).cancelButtonLabel,
                ),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) {
                    Navigator.of(dialogContext).pop((parentId: parentId));
                  }
                },
                child: Text(MaterialLocalizations.of(context).saveButtonLabel),
              ),
            ],
          ),
        ),
      );
      if (result == null || !mounted) return;
      setState(() {
        _saving = true;
        _error = null;
        _message = null;
      });
      try {
        await widget.service.saveCategory(
          categoryId: category?.categoryId,
          nameAr: nameAr.text,
          nameEn: nameEn.text,
          parentCategoryId: result.parentId,
        );
        if (mounted) {
          setState(() {
            _saving = false;
            _message = l10n.catalogCategories;
          });
          if (widget.canView) await _load();
        }
      } catch (_) {
        if (mounted)
          setState(() {
            _saving = false;
            _error = 'save';
          });
      }
    } finally {
      nameAr.dispose();
      nameEn.dispose();
    }
  }

  Future<void> _deleteCategory(CatalogCategory category) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.catalogDeleteCategory),
        content: Text(
          category.localizedName(Localizations.localeOf(context).languageCode),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.catalogDeleteCategory),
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
      await widget.service.deleteCategory(category.categoryId);
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _error = 'delete';
          _saving = false;
        });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.service.listCategories();
      if (!mounted) return;
      setState(() {
        _categories = items;
        _loading = false;
        _saving = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _saving = false;
        _error = 'load';
      });
    }
  }
}

final class _ProductsPane extends StatefulWidget {
  const _ProductsPane({
    required this.apiClient,
    required this.service,
    required this.canView,
    required this.canAdd,
    required this.canEdit,
    required this.canDelete,
    required this.canViewCategories,
  });

  final ApiClient apiClient;
  final AdminCatalogProductsService service;
  final bool canView;
  final bool canAdd;
  final bool canEdit;
  final bool canDelete;
  final bool canViewCategories;

  @override
  State<_ProductsPane> createState() => _ProductsPaneState();
}

final class _ProductsPaneState extends State<_ProductsPane> {
  List<CatalogProduct> _products = const [];
  List<CatalogCategory> _categories = const [];
  List<BranchItemBranchOption> _branchOptions = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _message;
  CatalogProduct? _editing;
  final _nameAr = TextEditingController();
  final _nameEn = TextEditingController();
  final _barcode = TextEditingController();
  final _internalCode = TextEditingController();
  final _description = TextEditingController();
  final _categoryIdText = TextEditingController();
  final _subcategoryIdText = TextEditingController();
  final _weightValue = TextEditingController();
  final _weightUnit = TextEditingController();
  final _sizeValue = TextEditingController();
  final _sizeUnit = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  int? _categoryId;
  int? _subcategoryId;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.canView || widget.canAdd || widget.canEdit || widget.canDelete) {
      unawaited(_loadBranchOptions());
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _nameAr,
      _nameEn,
      _barcode,
      _internalCode,
      _description,
      _categoryIdText,
      _subcategoryIdText,
      _weightValue,
      _weightUnit,
      _sizeValue,
      _sizeUnit,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    if (!widget.canView) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.canAdd)
            CatalogExcelImportPanel(
              apiClient: widget.apiClient,
              canImport: widget.canAdd,
            ),
          if (widget.canAdd && !_showForm)
            FilledButton.icon(
              key: const Key('admin-catalog-product-create'),
              onPressed: _beginCreate,
              icon: const Icon(Icons.add),
              label: Text(l10n.catalogCreateProduct),
            ),
          if (_showForm) _productForm(l10n),
        ],
      );
    }
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error == 'load') return _loadError(context, l10n, _load);
    return ListView(
      key: const Key('admin-catalog-products'),
      padding: const EdgeInsets.all(16),
      children: [
        if (_message != null) Text(_message!),
        if (_error == 'delete')
          Text(
            l10n.catalogDeleteFailed,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (widget.canAdd && _editing == null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FilledButton.icon(
              key: const Key('admin-catalog-product-create'),
              onPressed: _saving ? null : _beginCreate,
              icon: const Icon(Icons.add),
              label: Text(l10n.catalogCreateProduct),
            ),
          ),
        if (_editing != null || (widget.canAdd && _showForm))
          _productForm(l10n),
        if (widget.canAdd)
          CatalogExcelImportPanel(
            apiClient: widget.apiClient,
            canImport: widget.canAdd,
          ),
        if (widget.canView || widget.canEdit)
          BulkBranchPricePanel(
            apiClient: widget.apiClient,
            branches: [
              for (final branch in _branchOptions)
                BulkBranchPriceOption(id: branch.id, name: branch.name),
            ],
            products: [
              for (final product in _products)
                BulkBranchPriceProductOption(
                  productId: product.productId,
                  name: product.localizedName(languageCode),
                ),
            ],
            canView: widget.canView,
            canEdit: widget.canEdit,
          ),
        if (_products.isEmpty && _editing == null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(l10n.catalogEmpty, textAlign: TextAlign.center),
          ),
        for (final product in _products)
          Card(
            key: Key('admin-catalog-product-${product.productId}'),
            child: Column(
              children: [
                ListTile(
                  title: Text(product.localizedName(languageCode)),
                  subtitle: Text(
                    [
                      '${l10n.catalogBarcode}: ${product.barcode}',
                      if (product.internalCode.isNotEmpty)
                        '${l10n.catalogInternalCode}: ${product.internalCode}',
                      '${l10n.catalogCategory}: ${_categoryName(product.categoryId, languageCode)}',
                      if (product.subcategoryId != null)
                        '${l10n.catalogSubcategory}: ${_categoryName(product.subcategoryId!, languageCode)}',
                    ].join('\n'),
                  ),
                  isThreeLine: true,
                  trailing: Wrap(
                    children: [
                      if (widget.canEdit)
                        IconButton(
                          key: Key(
                            'admin-catalog-product-edit-${product.productId}',
                          ),
                          tooltip: l10n.catalogEditProduct,
                          onPressed: _saving ? null : () => _beginEdit(product),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                      if (widget.canDelete)
                        IconButton(
                          key: Key(
                            'admin-catalog-product-delete-${product.productId}',
                          ),
                          tooltip: l10n.catalogDeleteProduct,
                          onPressed: _saving
                              ? null
                              : () => _deleteProduct(product),
                          icon: const Icon(Icons.delete_outline),
                        ),
                    ],
                  ),
                ),
                AdminCatalogVariantsPanel(
                  key: Key('admin-catalog-variants-${product.productId}'),
                  apiClient: widget.apiClient,
                  productId: product.productId,
                  canView: widget.canView,
                  canAdd: widget.canAdd,
                  canEdit: widget.canEdit,
                  canDelete: widget.canDelete,
                ),
                ProductMediaPanel(
                  key: Key('admin-catalog-product-media-${product.productId}'),
                  apiClient: widget.apiClient,
                  productId: product.productId,
                  isVisible: product.isVisible,
                  canView: widget.canView,
                  canEdit: widget.canEdit,
                  onVisibilityChanged: (_) => _load(),
                ),
                if (widget.canView ||
                    widget.canAdd ||
                    widget.canEdit ||
                    widget.canDelete)
                  BranchItemsPanel(
                    key: Key('admin-branch-items-${product.productId}'),
                    apiClient: widget.apiClient,
                    productId: product.productId,
                    branches: _branchOptions,
                    canView: widget.canView,
                    canAdd: widget.canAdd,
                    canEdit: widget.canEdit,
                    canDelete: widget.canDelete,
                  ),
                if (widget.canView)
                  for (final branch in _branchOptions)
                    BranchItemPriceHistoryPanel(
                      key: Key(
                        'admin-catalog-price-history-${branch.id}-${product.productId}',
                      ),
                      apiClient: widget.apiClient,
                      branchId: branch.id,
                      productId: product.productId,
                    ),
              ],
            ),
          ),
      ],
    );
  }

  bool _showForm = false;

  Widget _productForm(AppLocalizations l10n) => Card(
    key: const Key('admin-catalog-product-form'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _editing == null
                  ? l10n.catalogCreateProduct
                  : l10n.catalogEditProduct,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            TextFormField(
              key: const Key('admin-catalog-product-name-ar'),
              controller: _nameAr,
              textDirection: TextDirection.rtl,
              decoration: InputDecoration(labelText: l10n.catalogNameArabic),
              validator: _requiredValidator(l10n),
            ),
            TextFormField(
              key: const Key('admin-catalog-product-name-en'),
              controller: _nameEn,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l10n.catalogNameEnglish),
              validator: _requiredValidator(l10n),
            ),
            TextFormField(
              key: const Key('admin-catalog-product-barcode'),
              controller: _barcode,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(labelText: l10n.catalogBarcode),
              validator: _requiredValidator(l10n),
            ),
            TextFormField(
              key: const Key('admin-catalog-product-internal-code'),
              controller: _internalCode,
              decoration: InputDecoration(labelText: l10n.catalogInternalCode),
            ),
            TextFormField(
              key: const Key('admin-catalog-product-description'),
              controller: _description,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(labelText: l10n.catalogDescription),
            ),
            if (widget.canViewCategories) ...[
              DropdownButtonFormField<int>(
                key: const Key('admin-catalog-product-category'),
                initialValue: _categoryId,
                decoration: InputDecoration(labelText: l10n.catalogCategory),
                items: [
                  for (final category in _categories.where(
                    (item) => item.parentCategoryId == null,
                  ))
                    DropdownMenuItem(
                      value: category.categoryId,
                      child: Text(
                        category.localizedName(
                          Localizations.localeOf(context).languageCode,
                        ),
                      ),
                    ),
                ],
                validator: (value) =>
                    value == null ? l10n.catalogRequired : null,
                onChanged: _saving
                    ? null
                    : (value) => setState(() {
                        _categoryId = value;
                        _subcategoryId = null;
                      }),
              ),
              if (_categoryId != null &&
                  _categories.any(
                    (item) => item.parentCategoryId == _categoryId,
                  ))
                DropdownButtonFormField<int?>(
                  key: const Key('admin-catalog-product-subcategory'),
                  initialValue: _subcategoryId,
                  decoration: InputDecoration(
                    labelText: l10n.catalogSubcategory,
                  ),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(l10n.catalogSubcategory),
                    ),
                    for (final category in _categories.where(
                      (item) => item.parentCategoryId == _categoryId,
                    ))
                      DropdownMenuItem<int?>(
                        value: category.categoryId,
                        child: Text(
                          category.localizedName(
                            Localizations.localeOf(context).languageCode,
                          ),
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _subcategoryId = value),
                ),
            ] else ...[
              _numericIdField(
                _categoryIdText,
                l10n.catalogCategory,
                l10n,
                required: true,
              ),
              _numericIdField(
                _subcategoryIdText,
                l10n.catalogSubcategory,
                l10n,
              ),
            ],
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('admin-catalog-product-weight-value'),
                    controller: _weightValue,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.catalogWeightValue,
                    ),
                    validator: _optionalNumberValidator(l10n),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: const Key('admin-catalog-product-weight-unit'),
                    controller: _weightUnit,
                    decoration: InputDecoration(
                      labelText: l10n.catalogWeightUnit,
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('admin-catalog-product-size-value'),
                    controller: _sizeValue,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.catalogSizeValue,
                    ),
                    validator: _optionalNumberValidator(l10n),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextFormField(
                    key: const Key('admin-catalog-product-size-unit'),
                    controller: _sizeUnit,
                    decoration: InputDecoration(
                      labelText: l10n.catalogSizeUnit,
                    ),
                  ),
                ),
              ],
            ),
            if (_error == 'save')
              Text(
                l10n.catalogSaveFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: const Key('admin-catalog-product-save'),
                  onPressed: _saving ? null : _saveProduct,
                  child: Text(
                    MaterialLocalizations.of(context).saveButtonLabel,
                  ),
                ),
                TextButton(
                  onPressed: _saving ? null : _cancelForm,
                  child: Text(
                    MaterialLocalizations.of(context).cancelButtonLabel,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _numericIdField(
    TextEditingController controller,
    String label,
    AppLocalizations l10n, {
    bool required = false,
  }) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(labelText: label),
    validator: (value) {
      if (value == null || value.trim().isEmpty)
        return required ? l10n.catalogRequired : null;
      return int.tryParse(value.trim()) == null ? l10n.catalogRequired : null;
    },
  );

  String? Function(String?) _optionalNumberValidator(AppLocalizations l10n) =>
      (value) {
        if (value == null || value.trim().isEmpty) return null;
        return num.tryParse(value.trim()) == null ? l10n.catalogRequired : null;
      };

  void _beginCreate() {
    _editing = null;
    _showForm = true;
    _clearForm();
    setState(() {
      _error = null;
      _message = null;
    });
  }

  void _beginEdit(CatalogProduct product) {
    _editing = product;
    _showForm = true;
    _nameAr.text = product.nameAr;
    _nameEn.text = product.nameEn;
    _barcode.text = product.barcode;
    _internalCode.text = product.internalCode;
    _description.text = product.description ?? '';
    _categoryId = product.categoryId;
    _subcategoryId = product.subcategoryId;
    _categoryIdText.text = '${product.categoryId}';
    _subcategoryIdText.text = product.subcategoryId?.toString() ?? '';
    _weightValue.text = product.weightValue?.toString() ?? '';
    _weightUnit.text = product.weightUnit ?? '';
    _sizeValue.text = product.sizeValue?.toString() ?? '';
    _sizeUnit.text = product.sizeUnit ?? '';
    setState(() {
      _error = null;
      _message = null;
    });
  }

  Future<void> _saveProduct() async {
    if (!_formKey.currentState!.validate()) return;
    final categoryId = widget.canViewCategories
        ? _categoryId
        : int.tryParse(_categoryIdText.text.trim());
    final subcategoryId = widget.canViewCategories
        ? _subcategoryId
        : int.tryParse(_subcategoryIdText.text.trim());
    if (categoryId == null) {
      setState(() => _error = 'save');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final product = await widget.service.saveProduct(
        productId: _editing?.productId,
        fields: {
          'nameAr': _nameAr.text.trim(),
          'nameEn': _nameEn.text.trim(),
          'barcode': _barcode.text.trim(),
          'internalCode': _internalCode.text.trim(),
          'description': _description.text.trim().isEmpty
              ? null
              : _description.text.trim(),
          'categoryId': categoryId,
          'subcategoryId': subcategoryId,
          'weightValue': _weightValue.text.trim().isEmpty
              ? null
              : num.parse(_weightValue.text.trim()),
          'weightUnit': _weightUnit.text.trim().isEmpty
              ? null
              : _weightUnit.text.trim(),
          'sizeValue': _sizeValue.text.trim().isEmpty
              ? null
              : num.parse(_sizeValue.text.trim()),
          'sizeUnit': _sizeUnit.text.trim().isEmpty
              ? null
              : _sizeUnit.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() {
        _products = [
          ..._products.where((item) => item.productId != product.productId),
          product,
        ];
        _saving = false;
        _editing = null;
        _showForm = false;
        _message = AppLocalizations.of(context)!.catalogProducts;
      });
      _clearForm();
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'save';
        });
    }
  }

  Future<void> _deleteProduct(CatalogProduct product) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.catalogDeleteProduct),
        content: Text(
          product.localizedName(Localizations.localeOf(context).languageCode),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.catalogDeleteProduct),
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
      await widget.service.deleteProduct(product.productId);
      if (mounted)
        setState(() {
          _products = _products
              .where((item) => item.productId != product.productId)
              .toList();
          _saving = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'delete';
        });
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final categories = widget.canViewCategories
          ? await widget.service.listCategories()
          : <CatalogCategory>[];
      final products = widget.canView
          ? await widget.service.listProducts()
          : <CatalogProduct>[];
      if (!mounted) return;
      setState(() {
        _products = products;
        _categories = categories;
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

  Future<void> _loadBranchOptions() async {
    try {
      final service = AdminBranchesService(widget.apiClient);
      final stores = await service.listStores();
      final languageCode = Localizations.localeOf(context).languageCode;
      final branchesByStore = await Future.wait(
        stores.map((store) => service.listBranches(store.storeId)),
      );
      if (!mounted) return;
      setState(() {
        _branchOptions = [
          for (var index = 0; index < stores.length; index++)
            for (final branch in branchesByStore[index])
              BranchItemBranchOption(
                id: branch.branchId,
                name:
                    '${stores[index].localizedName(languageCode)} — ${branch.address}',
              ),
        ];
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _branchOptions = const []);
    }
  }

  String _categoryName(int id, String languageCode) {
    final matches = _categories.where((item) => item.categoryId == id);
    return matches.isEmpty ? '$id' : matches.first.localizedName(languageCode);
  }

  void _cancelForm() {
    setState(() {
      _editing = null;
      _showForm = false;
      _error = null;
    });
    _clearForm();
  }

  void _clearForm() {
    for (final controller in [
      _nameAr,
      _nameEn,
      _barcode,
      _internalCode,
      _description,
      _categoryIdText,
      _subcategoryIdText,
      _weightValue,
      _weightUnit,
      _sizeValue,
      _sizeUnit,
    ]) {
      controller.clear();
    }
    _categoryId = null;
    _subcategoryId = null;
  }
}

String? Function(String?) _requiredValidator(AppLocalizations l10n) =>
    (value) =>
        value == null || value.trim().isEmpty ? l10n.catalogRequired : null;

Widget _loadError(
  BuildContext context,
  AppLocalizations l10n,
  VoidCallback retry,
) => Center(
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(l10n.catalogLoadFailed),
      const SizedBox(height: 12),
      FilledButton(onPressed: retry, child: Text(l10n.catalogRetry)),
    ],
  ),
);
