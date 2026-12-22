import 'package:delivery_marketplace_client/features/admin_branches/admin_branches_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class AdminBranchesScreen extends StatefulWidget {
  const AdminBranchesScreen({
    super.key,
    required this.service,
    required this.canView,
    required this.canCreate,
    required this.canEdit,
    required this.canDelete,
  });

  final AdminBranchesService service;
  final bool canView;
  final bool canCreate;
  final bool canEdit;
  final bool canDelete;

  @override
  State<AdminBranchesScreen> createState() => _AdminBranchesScreenState();
}

final class _AdminBranchesScreenState extends State<AdminBranchesScreen> {
  final _address = TextEditingController();
  final _latitude = TextEditingController();
  final _longitude = TextEditingController();
  final _phone = TextEditingController();
  final _openingHours = TextEditingController();
  final _deliveryZone = TextEditingController();
  List<BranchStoreSummary> _stores = const [];
  List<AdminBranchSummary> _branches = const [];
  int? _selectedStoreId;
  int? _editingBranchId;
  bool _loading = true;
  bool _saving = false;
  bool _showForm = false;
  bool? _selectedVisibility;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _loadStores();
  }

  @override
  void dispose() {
    _address.dispose();
    _latitude.dispose();
    _longitude.dispose();
    _phone.dispose();
    _openingHours.dispose();
    _deliveryZone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    final textDirection = languageCode == 'ar'
        ? TextDirection.rtl
        : TextDirection.ltr;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.branchesTitle),
        actions: [
          if (widget.canCreate && _selectedStoreId != null)
            IconButton(
              key: const Key('admin-branch-create'),
              tooltip: l10n.branchesCreate,
              onPressed: _saving ? null : _beginCreate,
              icon: const Icon(Icons.add),
            ),
          IconButton(
            key: const Key('admin-branches-refresh'),
            tooltip: l10n.adminRetry,
            onPressed: _loading ? null : _loadStores,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('admin-branches-loading'),
              ),
            )
          : _error == 'load'
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(l10n.branchesLoadFailed),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: _loadStores,
                    child: Text(l10n.adminRetry),
                  ),
                ],
              ),
            )
          : ListView(
              key: const Key('admin-branches-list'),
              padding: const EdgeInsets.all(16),
              children: [
                if (_stores.isEmpty)
                  Text(
                    l10n.branchesNoStores,
                    key: const Key('admin-branches-no-stores'),
                  )
                else ...[
                  DropdownButtonFormField<int>(
                    key: const Key('admin-branches-store'),
                    initialValue: _selectedStoreId,
                    decoration: InputDecoration(labelText: l10n.branchesStore),
                    items: [
                      for (final store in _stores)
                        DropdownMenuItem(
                          value: store.storeId,
                          child: Text(store.localizedName(languageCode)),
                        ),
                    ],
                    onChanged: _loading || _saving
                        ? null
                        : (storeId) {
                            if (storeId != null) _selectStore(storeId);
                          },
                  ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _message!,
                        key: const Key('admin-branches-message'),
                      ),
                    ),
                  if (_showForm) _branchForm(l10n, textDirection),
                  if (_selectedStoreId != null && _branches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        l10n.branchesEmpty,
                        key: const Key('admin-branches-empty'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final branch in _branches) _branchCard(branch, l10n),
                ],
              ],
            ),
    );
  }

  Widget _branchCard(AdminBranchSummary branch, AppLocalizations l10n) => Card(
    key: Key('admin-branch-${branch.branchId}'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(branch.address, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text('${l10n.branchLatitude}: ${branch.latitude}'),
          Text('${l10n.branchLongitude}: ${branch.longitude}'),
          Text('${l10n.branchPhone}: ${branch.phone}'),
          Text('${l10n.branchOpeningHours}: ${branch.openingHours}'),
          Text('${l10n.branchDeliveryZone}: ${branch.deliveryZone}'),
          const SizedBox(height: 8),
          Text(
            branch.isVisible ? l10n.branchVisible : l10n.branchHidden,
            key: Key('admin-branch-visibility-${branch.branchId}'),
          ),
          if (widget.canEdit || widget.canDelete) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (widget.canEdit)
                  OutlinedButton.icon(
                    key: Key('admin-branch-edit-${branch.branchId}'),
                    onPressed: _saving ? null : () => _beginEdit(branch),
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(l10n.branchesEdit),
                  ),
                if (widget.canDelete)
                  OutlinedButton.icon(
                    key: Key('admin-branch-delete-${branch.branchId}'),
                    onPressed: _saving ? null : () => _delete(branch),
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l10n.branchesDelete),
                  ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  Widget _branchForm(
    AppLocalizations l10n,
    TextDirection localeDirection,
  ) => Card(
    key: const Key('admin-branch-form'),
    margin: const EdgeInsets.only(top: 16),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _editingBranchId == null ? l10n.branchesCreate : l10n.branchesEdit,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('admin-branch-address'),
            controller: _address,
            textDirection: localeDirection,
            decoration: InputDecoration(labelText: l10n.branchAddress),
          ),
          TextField(
            key: const Key('admin-branch-latitude'),
            controller: _latitude,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l10n.branchLatitude),
          ),
          TextField(
            key: const Key('admin-branch-longitude'),
            controller: _longitude,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l10n.branchLongitude),
          ),
          TextField(
            key: const Key('admin-branch-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: l10n.branchPhone),
          ),
          TextField(
            key: const Key('admin-branch-opening-hours'),
            controller: _openingHours,
            textDirection: localeDirection,
            decoration: InputDecoration(labelText: l10n.branchOpeningHours),
          ),
          TextField(
            key: const Key('admin-branch-delivery-zone'),
            controller: _deliveryZone,
            textDirection: localeDirection,
            decoration: InputDecoration(labelText: l10n.branchDeliveryZone),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<bool>(
            key: const Key('admin-branch-visible'),
            initialValue: _selectedVisibility,
            decoration: InputDecoration(labelText: l10n.branchVisibility),
            items: [
              DropdownMenuItem(value: true, child: Text(l10n.branchVisible)),
              DropdownMenuItem(value: false, child: Text(l10n.branchHidden)),
            ],
            onChanged: _saving
                ? null
                : (value) => setState(() => _selectedVisibility = value),
          ),
          if (_error == 'validation')
            Text(
              l10n.branchRequiredFields,
              key: const Key('admin-branch-validation-error'),
            ),
          if (_error == 'coordinates')
            Text(
              l10n.branchInvalidCoordinates,
              key: const Key('admin-branch-coordinate-error'),
            ),
          if (_error == 'save')
            Text(
              l10n.branchSaveFailed,
              key: const Key('admin-branch-save-error'),
            ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                key: const Key('admin-branch-cancel'),
                onPressed: _saving ? null : _cancelForm,
                child: Text(l10n.branchCancel),
              ),
              FilledButton(
                key: const Key('admin-branch-save'),
                onPressed: _saving ? null : _saveBranch,
                child: Text(l10n.branchSave),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Future<void> _loadStores() async {
    if (!widget.canView) {
      setState(() {
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _message = null;
    });
    try {
      final stores = await widget.service.listStores();
      final selectedStoreId =
          stores.any((store) => store.storeId == _selectedStoreId)
          ? _selectedStoreId
          : stores.isEmpty
          ? null
          : stores.first.storeId;
      final branches = selectedStoreId == null
          ? const <AdminBranchSummary>[]
          : await widget.service.listBranches(selectedStoreId);
      if (!mounted) return;
      setState(() {
        _stores = stores;
        _selectedStoreId = selectedStoreId;
        _branches = branches;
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

  Future<void> _selectStore(int storeId) async {
    setState(() {
      _selectedStoreId = storeId;
      _branches = const [];
      _loading = true;
      _showForm = false;
      _message = null;
      _error = null;
    });
    try {
      final branches = await widget.service.listBranches(storeId);
      if (!mounted) return;
      setState(() {
        _branches = branches;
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
      _editingBranchId = null;
      _address.clear();
      _latitude.clear();
      _longitude.clear();
      _phone.clear();
      _openingHours.clear();
      _deliveryZone.clear();
      _selectedVisibility = null;
      _showForm = true;
      _error = null;
      _message = null;
    });
  }

  void _beginEdit(AdminBranchSummary branch) {
    setState(() {
      _editingBranchId = branch.branchId;
      _address.text = branch.address;
      _latitude.text = branch.latitude.toString();
      _longitude.text = branch.longitude.toString();
      _phone.text = branch.phone;
      _openingHours.text = branch.openingHours;
      _deliveryZone.text = branch.deliveryZone;
      _selectedVisibility = branch.isVisible;
      _showForm = true;
      _error = null;
      _message = null;
    });
  }

  void _cancelForm() => setState(() {
    _showForm = false;
    _error = null;
  });

  Future<void> _saveBranch() async {
    final storeId = _selectedStoreId;
    if (storeId == null ||
        _address.text.trim().isEmpty ||
        _phone.text.trim().isEmpty ||
        _openingHours.text.trim().isEmpty ||
        _deliveryZone.text.trim().isEmpty ||
        _selectedVisibility == null) {
      setState(() => _error = 'validation');
      return;
    }
    final latitude = double.tryParse(_latitude.text.trim());
    final longitude = double.tryParse(_longitude.text.trim());
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      setState(() => _error = 'coordinates');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
      _message = null;
    });
    try {
      if (_editingBranchId == null) {
        await widget.service.createBranch(
          storeId: storeId,
          address: _address.text,
          latitude: latitude,
          longitude: longitude,
          phone: _phone.text,
          openingHours: _openingHours.text,
          deliveryZone: _deliveryZone.text,
          isVisible: _selectedVisibility!,
        );
      } else {
        await widget.service.updateBranch(
          branchId: _editingBranchId!,
          storeId: storeId,
          address: _address.text,
          latitude: latitude,
          longitude: longitude,
          phone: _phone.text,
          openingHours: _openingHours.text,
          deliveryZone: _deliveryZone.text,
          isVisible: _selectedVisibility!,
        );
      }
      final branches = await widget.service.listBranches(storeId);
      if (!mounted) return;
      setState(() {
        _branches = branches;
        _saving = false;
        _showForm = false;
        _message = AppLocalizations.of(context)!.branchSaved;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _error = 'save';
        });
    }
  }

  Future<void> _delete(AdminBranchSummary branch) async {
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.service.deleteBranch(branch.branchId);
      final branches = await widget.service.listBranches(branch.storeId);
      if (!mounted) return;
      setState(() {
        _branches = branches;
        _saving = false;
        _message = AppLocalizations.of(context)!.branchDeleted;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _message = AppLocalizations.of(context)!.branchDeleteFailed;
        });
    }
  }
}
