import 'package:delivery_marketplace_client/features/admin_stores/admin_stores_service.dart';
import 'package:delivery_marketplace_client/features/admin_stores/media/admin_store_media_panel.dart';
import 'package:delivery_marketplace_client/features/admin_stores/media/store_media_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class AdminStoresScreen extends StatefulWidget {
  const AdminStoresScreen({
    super.key,
    required this.service,
    this.mediaService,
    required this.canViewStores,
    required this.canCreate,
    required this.canEdit,
    required this.canDelete,
    required this.canViewCategories,
    required this.canCreateCategory,
    required this.canEditCategory,
    required this.canDeleteCategory,
  });

  final AdminStoresService service;
  final StoreMediaService? mediaService;
  final bool canViewStores;
  final bool canCreate;
  final bool canEdit;
  final bool canDelete;
  final bool canViewCategories;
  final bool canCreateCategory;
  final bool canEditCategory;
  final bool canDeleteCategory;

  @override
  State<AdminStoresScreen> createState() => _AdminStoresScreenState();
}

final class _AdminStoresScreenState extends State<AdminStoresScreen> {
  final _nameAr = TextEditingController();
  final _nameEn = TextEditingController();
  List<AdminStoreSummary> _stores = const [];
  List<StoreCategorySummary> _categories = const [];
  Set<int> _selectedCategoryIds = {};
  bool _loading = true;
  bool _saving = false;
  bool _showForm = false;
  int? _editingStoreId;
  String? _selectedStatus;
  bool? _selectedVisibility;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameAr.dispose();
    _nameEn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.storesTitle),
        actions: [
          if (widget.canViewCategories ||
              widget.canCreateCategory ||
              widget.canEditCategory ||
              widget.canDeleteCategory)
            IconButton(
              key: const Key('admin-store-manage-categories'),
              tooltip: l10n.storeCategoryTitle,
              onPressed: _openCategories,
              icon: const Icon(Icons.category_outlined),
            ),
          if (widget.canCreate)
            IconButton(
              key: const Key('admin-store-create'),
              tooltip: l10n.storeCreate,
              onPressed: _beginCreate,
              icon: const Icon(Icons.add),
            ),
          IconButton(
            key: const Key('admin-store-refresh'),
            tooltip: l10n.adminRetry,
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('admin-stores-loading'),
              ),
            )
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n.storesLoadFailed, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _load, child: Text(l10n.adminRetry)),
                ],
              ),
            )
          : ListView(
              key: const Key('admin-stores-list'),
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null)
                  Text(_message!, key: const Key('admin-store-message')),
                if (_showForm) _storeForm(l10n),
                if (widget.canViewStores && _stores.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      l10n.storesEmpty,
                      key: const Key('admin-stores-empty'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                for (final store in _stores)
                  _storeCard(store, languageCode, l10n),
              ],
            ),
    );
  }

  Widget _storeCard(
    AdminStoreSummary store,
    String languageCode,
    AppLocalizations l10n,
  ) => Card(
    key: Key('admin-store-${store.storeId}'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            store.localizedName(languageCode),
            key: Key('admin-store-localized-name-${store.storeId}'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text('${l10n.storeNameArabic}: ${store.nameAr}'),
          Text('${l10n.storeNameEnglish}: ${store.nameEn}'),
          Text(
            '${l10n.storeStatus}: ${_statusLabel(store.status, l10n)}',
            key: Key('admin-store-status-${store.storeId}'),
          ),
          Text(
            store.isVisible ? l10n.storeVisible : l10n.storeHidden,
            key: Key('admin-store-visibility-${store.storeId}'),
          ),
          if (store.categories.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(l10n.storeCategories),
            for (final category in store.categories)
              Text(category.localizedName(languageCode)),
          ],
          if (widget.mediaService != null && widget.canViewStores)
            AdminStoreMediaPanel(
              storeId: store.storeId,
              service: widget.mediaService!,
              canEdit: widget.canEdit,
            ),
          if (widget.canEdit || widget.canDelete) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (widget.canEdit)
                  OutlinedButton.icon(
                    key: Key('admin-store-edit-${store.storeId}'),
                    onPressed: _saving ? null : () => _beginEdit(store),
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(l10n.storeEdit),
                  ),
                if (widget.canDelete)
                  OutlinedButton.icon(
                    key: Key('admin-store-delete-${store.storeId}'),
                    onPressed: _saving ? null : () => _deleteStore(store),
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l10n.storeDelete),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  Widget _storeForm(AppLocalizations l10n) => Card(
    key: const Key('admin-store-form'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _editingStoreId == null ? l10n.storeCreate : l10n.storeEdit,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('admin-store-name-ar'),
            controller: _nameAr,
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(labelText: l10n.storeNameArabic),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('admin-store-name-en'),
            controller: _nameEn,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l10n.storeNameEnglish),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: const Key('admin-store-status'),
            initialValue: _selectedStatus,
            decoration: InputDecoration(labelText: l10n.storeStatus),
            items: [
              DropdownMenuItem(value: 'open', child: Text(l10n.storeOpen)),
              DropdownMenuItem(value: 'closed', child: Text(l10n.storeClosed)),
              DropdownMenuItem(
                value: 'suspended',
                child: Text(l10n.storeSuspended),
              ),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _selectedStatus = value),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<bool>(
            key: const Key('admin-store-visibility'),
            initialValue: _selectedVisibility,
            decoration: InputDecoration(labelText: l10n.storeVisibility),
            items: [
              DropdownMenuItem(value: true, child: Text(l10n.storeVisible)),
              DropdownMenuItem(value: false, child: Text(l10n.storeHidden)),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _selectedVisibility = value),
          ),
          if (widget.canViewCategories) ...[
            const SizedBox(height: 12),
            Text(l10n.storeCategories),
            if (_categories.isEmpty)
              Text(l10n.storeCategoryEmpty)
            else
              for (final category in _categories)
                CheckboxListTile(
                  key: Key('admin-store-category-${category.categoryId}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    category.localizedName(
                      Localizations.localeOf(context).languageCode,
                    ),
                  ),
                  value: _selectedCategoryIds.contains(category.categoryId),
                  onChanged: _saving
                      ? null
                      : (selected) => setState(() {
                          if (selected ?? false) {
                            _selectedCategoryIds.add(category.categoryId);
                          } else {
                            _selectedCategoryIds.remove(category.categoryId);
                          }
                        }),
                ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error == 'validation'
                    ? l10n.storeRequiredFields
                    : l10n.storeSaveFailed,
                key: const Key('admin-store-save-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                key: const Key('admin-store-cancel'),
                onPressed: _saving ? null : _cancelForm,
                child: Text(l10n.storeCancel),
              ),
              FilledButton(
                key: const Key('admin-store-save'),
                onPressed: _saving ? null : _saveStore,
                child: Text(l10n.storeSave),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  String _statusLabel(String status, AppLocalizations l10n) => switch (status) {
    'open' => l10n.storeOpen,
    'closed' => l10n.storeClosed,
    'suspended' => l10n.storeSuspended,
    _ => l10n.storeStatusUnavailable,
  };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final stores = widget.canViewStores
          ? await widget.service.listStores()
          : const <AdminStoreSummary>[];
      final categories = widget.canViewCategories
          ? await widget.service.listCategories()
          : const <StoreCategorySummary>[];
      if (!mounted) return;
      setState(() {
        _stores = stores;
        _categories = categories;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'load';
        });
      }
    }
  }

  void _beginCreate() {
    setState(() {
      _nameAr.clear();
      _nameEn.clear();
      _editingStoreId = null;
      _selectedCategoryIds = {};
      _selectedStatus = null;
      _selectedVisibility = null;
      _showForm = true;
      _error = null;
      _message = null;
    });
  }

  void _beginEdit(AdminStoreSummary store) {
    setState(() {
      _nameAr.text = store.nameAr;
      _nameEn.text = store.nameEn;
      _editingStoreId = store.storeId;
      _selectedCategoryIds = {
        for (final category in store.categories) category.categoryId,
      };
      _selectedStatus = store.status;
      _selectedVisibility = store.isVisible;
      _showForm = true;
      _error = null;
      _message = null;
    });
  }

  void _cancelForm() {
    setState(() {
      _showForm = false;
      _error = null;
    });
  }

  Future<void> _saveStore() async {
    final status = _selectedStatus;
    final visibility = _selectedVisibility;
    if (_nameAr.text.trim().isEmpty ||
        _nameEn.text.trim().isEmpty ||
        status == null ||
        visibility == null) {
      setState(() => _error = 'validation');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      if (_editingStoreId == null) {
        await widget.service.createStore(
          nameAr: _nameAr.text,
          nameEn: _nameEn.text,
          categoryIds: _selectedCategoryIds.toList()..sort(),
          status: status,
          isVisible: visibility,
        );
      } else {
        await widget.service.updateStore(
          storeId: _editingStoreId!,
          nameAr: _nameAr.text,
          nameEn: _nameEn.text,
          categoryIds: _selectedCategoryIds.toList()..sort(),
          status: status,
          isVisible: visibility,
        );
      }
      await _load();
      if (mounted) {
        setState(() {
          _saving = false;
          _showForm = false;
          _message = AppLocalizations.of(context)!.storeSaved;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _saving = false);
      if (mounted) setState(() => _error = 'save');
    }
  }

  Future<void> _deleteStore(AdminStoreSummary store) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.storeDelete),
        content: Text(
          store.localizedName(Localizations.localeOf(context).languageCode),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppLocalizations.of(context)!.storeCancel),
          ),
          FilledButton(
            key: Key('admin-store-confirm-delete-${store.storeId}'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(AppLocalizations.of(context)!.storeDelete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.service.deleteStore(store.storeId);
      await _load();
      if (mounted)
        setState(() => _message = AppLocalizations.of(context)!.storeDeleted);
    } catch (_) {
      if (mounted)
        setState(
          () => _message = AppLocalizations.of(context)!.storeDeleteFailed,
        );
    }
  }

  void _openCategories() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => AdminStoreCategoriesScreen(
          service: widget.service,
          canView: widget.canViewCategories,
          canCreate: widget.canCreateCategory,
          canEdit: widget.canEditCategory,
          canDelete: widget.canDeleteCategory,
        ),
      ),
    );
  }
}

final class AdminStoreCategoriesScreen extends StatefulWidget {
  const AdminStoreCategoriesScreen({
    super.key,
    required this.service,
    required this.canView,
    required this.canCreate,
    required this.canEdit,
    required this.canDelete,
  });

  final AdminStoresService service;
  final bool canView;
  final bool canCreate;
  final bool canEdit;
  final bool canDelete;

  @override
  State<AdminStoreCategoriesScreen> createState() =>
      _AdminStoreCategoriesScreenState();
}

final class _AdminStoreCategoriesScreenState
    extends State<AdminStoreCategoriesScreen> {
  final _nameAr = TextEditingController();
  final _nameEn = TextEditingController();
  List<StoreCategorySummary> _categories = const [];
  bool _loading = true;
  bool _saving = false;
  bool _showForm = false;
  int? _editingId;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameAr.dispose();
    _nameEn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.storeCategoryTitle),
        actions: [
          if (widget.canCreate)
            IconButton(
              key: const Key('admin-store-category-create'),
              tooltip: l10n.storeCategoryCreate,
              onPressed: _beginCreate,
              icon: const Icon(Icons.add),
            ),
          IconButton(
            key: const Key('admin-store-category-refresh'),
            tooltip: l10n.adminRetry,
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('admin-store-categories-loading'),
              ),
            )
          : _error == 'load'
          ? Center(child: Text(l10n.storeCategoryLoadFailed))
          : ListView(
              key: const Key('admin-store-categories-list'),
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null)
                  Text(
                    _message!,
                    key: const Key('admin-store-category-message'),
                  ),
                if (_showForm) _categoryForm(l10n),
                if (widget.canView && _categories.isEmpty)
                  Text(
                    l10n.storeCategoryEmpty,
                    key: const Key('admin-store-categories-empty'),
                  ),
                if (widget.canView)
                  for (final category in _categories)
                    _categoryCard(category, languageCode, l10n),
              ],
            ),
    );
  }

  Widget _categoryCard(
    StoreCategorySummary category,
    String languageCode,
    AppLocalizations l10n,
  ) => Card(
    key: Key('admin-store-category-${category.categoryId}'),
    child: ListTile(
      title: Text(category.localizedName(languageCode)),
      subtitle: Text('${category.nameAr} / ${category.nameEn}'),
      trailing: Wrap(
        children: [
          if (widget.canEdit)
            IconButton(
              key: Key('admin-store-category-edit-${category.categoryId}'),
              tooltip: l10n.storeCategoryEdit,
              onPressed: () => _beginEdit(category),
              icon: const Icon(Icons.edit_outlined),
            ),
          if (widget.canDelete)
            IconButton(
              key: Key('admin-store-category-delete-${category.categoryId}'),
              tooltip: l10n.storeCategoryDelete,
              onPressed: () => _delete(category),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
    ),
  );

  Widget _categoryForm(AppLocalizations l10n) => Card(
    key: const Key('admin-store-category-form'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _editingId == null
                ? l10n.storeCategoryCreate
                : l10n.storeCategoryEdit,
          ),
          TextField(
            key: const Key('admin-category-name-ar'),
            controller: _nameAr,
            textDirection: TextDirection.rtl,
            decoration: InputDecoration(
              labelText: l10n.storeCategoryNameArabic,
            ),
          ),
          TextField(
            key: const Key('admin-category-name-en'),
            controller: _nameEn,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: l10n.storeCategoryNameEnglish,
            ),
          ),
          if (_error == 'save' || _error == 'validation')
            Text(
              _error == 'validation'
                  ? l10n.storeCategoryRequiredFields
                  : l10n.storeCategorySaveFailed,
              key: const Key('admin-category-save-error'),
            ),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                key: const Key('admin-category-cancel'),
                onPressed: _saving ? null : _cancel,
                child: Text(l10n.storeCancel),
              ),
              FilledButton(
                key: const Key('admin-category-save'),
                onPressed: _saving ? null : _save,
                child: Text(l10n.storeSave),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Future<void> _load() async {
    if (!widget.canView) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final categories = await widget.service.listCategories();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _loading = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = 'load';
        });
    }
  }

  void _beginCreate() {
    setState(() {
      _nameAr.clear();
      _nameEn.clear();
      _editingId = null;
      _showForm = true;
      _error = null;
    });
  }

  void _beginEdit(StoreCategorySummary category) {
    setState(() {
      _nameAr.text = category.nameAr;
      _nameEn.text = category.nameEn;
      _editingId = category.categoryId;
      _showForm = true;
      _error = null;
    });
  }

  void _cancel() => setState(() {
    _showForm = false;
    _error = null;
  });

  Future<void> _save() async {
    if (_nameAr.text.trim().isEmpty || _nameEn.text.trim().isEmpty) {
      setState(() => _error = 'validation');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_editingId == null) {
        await widget.service.createCategory(
          nameAr: _nameAr.text,
          nameEn: _nameEn.text,
        );
      } else {
        await widget.service.updateCategory(
          categoryId: _editingId!,
          nameAr: _nameAr.text,
          nameEn: _nameEn.text,
        );
      }
      await _load();
      if (mounted)
        setState(() {
          _saving = false;
          _showForm = false;
          _message = AppLocalizations.of(context)!.storeCategorySaved;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'save';
        });
    }
  }

  Future<void> _delete(StoreCategorySummary category) async {
    try {
      await widget.service.deleteCategory(category.categoryId);
      await _load();
      if (mounted)
        setState(
          () => _message = AppLocalizations.of(context)!.storeCategoryDeleted,
        );
    } catch (_) {
      if (mounted)
        setState(
          () =>
              _message = AppLocalizations.of(context)!
                  .storeCategoryDeleteFailed,
        );
    }
  }
}
