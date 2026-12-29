import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_addresses/customer_location_provider.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class CustomerAddressesScreen extends StatefulWidget {
  const CustomerAddressesScreen({
    super.key,
    required this.service,
    required this.locationProvider,
    this.onAddressSelected,
  });

  final CustomerAddressesGateway service;
  final CustomerLocationProvider locationProvider;
  final ValueChanged<CustomerAddress?>? onAddressSelected;

  @override
  State<CustomerAddressesScreen> createState() =>
      _CustomerAddressesScreenState();
}

final class _CustomerAddressesScreenState
    extends State<CustomerAddressesScreen> {
  List<CustomerAddress> _addresses = const [];
  List<String> _deliveryRegions = const [];
  int? _selectedAddressId;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _regionsError;
  String? _mutationError;

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.customerAddressesTitle)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('customer-address-add'),
        onPressed: _saving || _deliveryRegions.isEmpty ? null : _addAddress,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: Text(l10n.customerAddressAdd),
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('customer-addresses-loading'),
              ),
            )
          : _loadError != null
          ? _LoadError(
              message: l10n.customerAddressLoadFailed,
              onRetry: _loadAddresses,
            )
          : _addresses.isEmpty
          ? Column(
              children: [
                if (_regionsError != null)
                  _RegionLoadError(
                    message: _regionsError!,
                    onRetry: _loadAddresses,
                  ),
                Expanded(
                  child: Center(
                    child: Text(
                      l10n.customerAddressesEmpty,
                      key: const Key('customer-addresses-empty'),
                    ),
                  ),
                ),
              ],
            )
          : LayoutBuilder(
              builder: (context, constraints) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: ListView(
                    key: const Key('customer-addresses-list'),
                    padding: EdgeInsets.fromLTRB(
                      constraints.maxWidth < 600 ? 12 : 24,
                      12,
                      constraints.maxWidth < 600 ? 12 : 24,
                      96,
                    ),
                    children: [
                      if (_regionsError != null)
                        _RegionLoadError(
                          message: _regionsError!,
                          onRetry: _loadAddresses,
                        ),
                      if (_mutationError != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            _mutationError!,
                            key: const Key('customer-address-mutation-error'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      for (final address in _addresses)
                        _AddressCard(
                          key: ValueKey(
                            'customer-address-item-${address.addressId}',
                          ),
                          address: address,
                          selected: address.addressId == _selectedAddressId,
                          busy: _saving,
                          onSelect: () => _selectAddress(address),
                          onEdit: () => _editAddress(address),
                          onDelete: () => _deleteAddress(address),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Future<void> _loadAddresses() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _mutationError = null;
    });
    List<String> deliveryRegions = const [];
    String? regionsError;
    try {
      deliveryRegions = await widget.service.listDeliveryRegions();
    } catch (_) {
      regionsError = AppLocalizations.of(context)!.customerAddressRegionsFailed;
    }
    try {
      final addresses = await widget.service.listOwnAddresses();
      if (!mounted) return;
      final selectionWasRemoved = _selectedAddressId != null &&
          !addresses.any((address) => address.addressId == _selectedAddressId);
      setState(() {
        _addresses = addresses;
        _deliveryRegions = deliveryRegions;
        _regionsError = regionsError;
        if (selectionWasRemoved) {
          _selectedAddressId = null;
        }
        _loading = false;
      });
      if (selectionWasRemoved) widget.onAddressSelected?.call(null);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = AppLocalizations.of(context)!.customerAddressLoadFailed;
      });
    }
  }

  Future<void> _addAddress() async {
    final draft = await _showAddressForm();
    if (draft == null || !mounted) return;
    await _mutate(
      () => widget.service.createAddress(
        label: draft.label,
        addressText: draft.addressText,
        latitude: draft.latitude,
        longitude: draft.longitude,
        locationSource: draft.locationSource,
        deliveryRegionKey: draft.deliveryRegionKey,
      ),
      successMessage: AppLocalizations.of(context)!.customerAddressSaved,
    );
  }

  Future<void> _editAddress(CustomerAddress address) async {
    final draft = await _showAddressForm(initialAddress: address);
    if (draft == null || !mounted) return;
    await _mutate(
      () => widget.service.updateAddress(
        address.addressId,
        label: draft.label,
        addressText: draft.addressText,
        latitude: draft.latitude,
        longitude: draft.longitude,
        locationSource: draft.locationSource,
        deliveryRegionKey: draft.deliveryRegionKey,
      ),
      successMessage: AppLocalizations.of(context)!.customerAddressSaved,
    );
  }

  Future<_AddressDraft?> _showAddressForm({CustomerAddress? initialAddress}) =>
      showDialog<_AddressDraft>(
        context: context,
        builder: (dialogContext) => _AddressFormDialog(
          initialAddress: initialAddress,
          deliveryRegions: _deliveryRegions,
          locationProvider: widget.locationProvider,
        ),
      );

  void _selectAddress(CustomerAddress address) {
    setState(() => _selectedAddressId = address.addressId);
    widget.onAddressSelected?.call(address);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.customerAddressSelected),
      ),
    );
  }

  Future<void> _deleteAddress(CustomerAddress address) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l10n.customerAddressDeleteConfirm),
        actions: [
          TextButton(
            key: const Key('customer-address-delete-cancel'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.customerAddressCancel),
          ),
          FilledButton(
            key: Key('customer-address-delete-confirm-${address.addressId}'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.customerAddressDelete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final removedSelectedAddress = _selectedAddressId == address.addressId;
    setState(() => _saving = true);
    try {
      await widget.service.deleteAddress(address.addressId);
      if (!mounted) return;
      setState(() {
        _addresses = _addresses
            .where((item) => item.addressId != address.addressId)
            .toList(growable: false);
        if (_selectedAddressId == address.addressId) {
          _selectedAddressId = null;
        }
        _saving = false;
        _mutationError = null;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.customerAddressDeleted)));
      if (removedSelectedAddress) widget.onAddressSelected?.call(null);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _mutationError = l10n.customerAddressDeleteFailed;
      });
    }
  }

  Future<void> _mutate(
    Future<CustomerAddress> Function() operation, {
    required String successMessage,
  }) async {
    setState(() {
      _saving = true;
      _mutationError = null;
    });
    try {
      final address = await operation();
      if (!mounted) return;
      final index = _addresses.indexWhere(
        (item) => item.addressId == address.addressId,
      );
      setState(() {
        _addresses = index < 0
            ? [..._addresses, address]
            : [
                for (var i = 0; i < _addresses.length; i++)
                  if (i == index) address else _addresses[i],
              ];
        _saving = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(successMessage)));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _mutationError = AppLocalizations.of(context)!
            .customerAddressSaveFailed;
      });
    }
  }
}

final class _AddressCard extends StatelessWidget {
  const _AddressCard({
    super.key,
    required this.address,
    required this.selected,
    required this.busy,
    required this.onSelect,
    required this.onEdit,
    required this.onDelete,
  });

  final CustomerAddress address;
  final bool selected;
  final bool busy;
  final VoidCallback onSelect;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locationSource = address.locationSource == 'device'
        ? l10n.customerAddressLocationSourceDevice
        : l10n.customerAddressLocationSourceManual;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(address.label),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  Text(address.addressText),
                  const SizedBox(height: 4),
                  Text(
                    '${l10n.customerAddressRegion}: '
                    '${address.deliveryRegionKey}',
                  ),
                  const SizedBox(height: 4),
                  Text(locationSource),
                  if (address.latitude != null && address.longitude != null)
                    Text(
                      '${address.latitude!.toStringAsFixed(5)}, '
                      '${address.longitude!.toStringAsFixed(5)}',
                    ),
                  if (selected) ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.customerAddressSelected,
                      key: Key(
                        'customer-address-selected-${address.addressId}',
                      ),
                    ),
                  ],
                ],
              ),
              leading: Icon(
                selected ? Icons.check_circle : Icons.location_on_outlined,
                color: selected ? Theme.of(context).colorScheme.primary : null,
              ),
            ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton.icon(
                  key: Key('customer-address-select-${address.addressId}'),
                  onPressed: busy ? null : onSelect,
                  icon: const Icon(Icons.check),
                  label: Text(l10n.customerAddressSelect),
                ),
                IconButton(
                  key: Key('customer-address-edit-${address.addressId}'),
                  tooltip: l10n.customerAddressEdit,
                  onPressed: busy ? null : onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  key: Key('customer-address-delete-${address.addressId}'),
                  tooltip: l10n.customerAddressDelete,
                  onPressed: busy ? null : onDelete,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class _AddressFormDialog extends StatefulWidget {
  const _AddressFormDialog({
    required this.locationProvider,
    required this.deliveryRegions,
    this.initialAddress,
  });

  final CustomerLocationProvider locationProvider;
  final List<String> deliveryRegions;
  final CustomerAddress? initialAddress;

  @override
  State<_AddressFormDialog> createState() => _AddressFormDialogState();
}

final class _AddressFormDialogState extends State<_AddressFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _labelController;
  late final TextEditingController _addressController;
  late final TextEditingController _latitudeController;
  late final TextEditingController _longitudeController;
  late String _locationSource;
  String? _deliveryRegionKey;
  bool _gettingLocation = false;
  String? _locationMessage;
  CustomerLocationFailure? _locationFailure;

  @override
  void initState() {
    super.initState();
    final address = widget.initialAddress;
    _labelController = TextEditingController(text: address?.label ?? '');
    _addressController = TextEditingController(
      text: address?.addressText ?? '',
    );
    _latitudeController = TextEditingController(
      text: address?.latitude?.toString() ?? '',
    );
    _longitudeController = TextEditingController(
      text: address?.longitude?.toString() ?? '',
    );
    _locationSource = address?.locationSource ?? 'manual';
    _deliveryRegionKey =
        widget.deliveryRegions.contains(address?.deliveryRegionKey)
        ? address?.deliveryRegionKey
        : null;
  }

  @override
  void dispose() {
    _labelController.dispose();
    _addressController.dispose();
    _latitudeController.dispose();
    _longitudeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(
        widget.initialAddress == null
            ? l10n.customerAddressAdd
            : l10n.customerAddressEdit,
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('customer-address-label'),
                  controller: _labelController,
                  textInputAction: TextInputAction.next,
                  maxLength: 40,
                  decoration: InputDecoration(
                    labelText: l10n.customerAddressLabel,
                  ),
                  validator: _requiredText,
                ),
                TextFormField(
                  key: const Key('customer-address-text'),
                  controller: _addressController,
                  textInputAction: TextInputAction.newline,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: InputDecoration(
                    labelText: l10n.customerAddressText,
                  ),
                  validator: _requiredText,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const Key('customer-address-region'),
                  initialValue: _deliveryRegionKey,
                  decoration: InputDecoration(
                    labelText: l10n.customerAddressDeliveryRegion,
                  ),
                  items: [
                    for (final region in widget.deliveryRegions)
                      DropdownMenuItem(value: region, child: Text(region)),
                  ],
                  onChanged: (value) =>
                      setState(() => _deliveryRegionKey = value),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? l10n.customerAddressRegionRequired
                      : null,
                ),
                OutlinedButton.icon(
                  key: const Key('customer-address-use-device-location'),
                  onPressed: _gettingLocation ? null : _useDeviceLocation,
                  icon: _gettingLocation
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                  label: Text(
                    _gettingLocation
                        ? l10n.customerAddressFetchingLocation
                        : l10n.customerAddressUseDevice,
                  ),
                ),
                if (_locationMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _locationMessage!,
                      key: const Key('customer-address-location-message'),
                      style: TextStyle(
                        color: _locationFailure == null
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('customer-address-latitude'),
                  controller: _latitudeController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: InputDecoration(
                    labelText: l10n.customerAddressLatitude,
                  ),
                  onChanged: (_) => _locationSource = 'manual',
                ),
                TextFormField(
                  key: const Key('customer-address-longitude'),
                  controller: _longitudeController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: InputDecoration(
                    labelText: l10n.customerAddressLongitude,
                  ),
                  onChanged: (_) => _locationSource = 'manual',
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('customer-address-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.customerAddressCancel),
        ),
        FilledButton(
          key: const Key('customer-address-save'),
          onPressed: _save,
          child: Text(l10n.customerAddressSave),
        ),
      ],
    );
  }

  String? _requiredText(String? value) =>
      value == null || value.trim().isEmpty ? '' : null;

  Future<void> _useDeviceLocation() async {
    setState(() {
      _gettingLocation = true;
      _locationMessage = null;
      _locationFailure = null;
    });
    try {
      final location = await widget.locationProvider.getCurrentLocation();
      if (!mounted) return;
      _latitudeController.text = location.latitude.toString();
      _longitudeController.text = location.longitude.toString();
      setState(() {
        _gettingLocation = false;
        _locationSource = 'device';
        _locationMessage = AppLocalizations.of(context)!
            .customerAddressDeviceLocated;
      });
    } on CustomerLocationException catch (error) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context)!;
      setState(() {
        _gettingLocation = false;
        _locationFailure = error.failure;
        _locationMessage = switch (error.failure) {
          CustomerLocationFailure.permissionDenied =>
            l10n.customerAddressPermissionDenied,
          CustomerLocationFailure.permissionDeniedForever =>
            l10n.customerAddressPermissionDeniedForever,
          CustomerLocationFailure.serviceDisabled =>
            l10n.customerAddressServiceDisabled,
          CustomerLocationFailure.unavailable =>
            l10n.customerAddressLocationUnavailable,
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _gettingLocation = false;
        _locationFailure = CustomerLocationFailure.unavailable;
        _locationMessage = AppLocalizations.of(context)!
            .customerAddressLocationUnavailable;
      });
    }
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final latitudeText = _latitudeController.text.trim();
    final longitudeText = _longitudeController.text.trim();
    final latitude = latitudeText.isEmpty
        ? null
        : double.tryParse(latitudeText);
    final longitude = longitudeText.isEmpty
        ? null
        : double.tryParse(longitudeText);
    if ((latitudeText.isEmpty) != (longitudeText.isEmpty) ||
        (latitudeText.isNotEmpty && latitude == null) ||
        (longitudeText.isNotEmpty && longitude == null) ||
        (latitude != null &&
            (!latitude.isFinite || latitude < -90 || latitude > 90)) ||
        (longitude != null &&
            (!longitude.isFinite || longitude < -180 || longitude > 180))) {
      setState(() {
        _locationFailure = CustomerLocationFailure.unavailable;
        _locationMessage = AppLocalizations.of(context)!.customerAddressInvalid;
      });
      return;
    }
    Navigator.of(context).pop(
      _AddressDraft(
        label: _labelController.text.trim(),
        addressText: _addressController.text.trim(),
        latitude: latitude,
        longitude: longitude,
        locationSource: _locationSource,
        deliveryRegionKey: _deliveryRegionKey!,
      ),
    );
  }
}

final class _AddressDraft {
  const _AddressDraft({
    required this.label,
    required this.addressText,
    required this.latitude,
    required this.longitude,
    required this.locationSource,
    required this.deliveryRegionKey,
  });

  final String label;
  final String addressText;
  final double? latitude;
  final double? longitude;
  final String locationSource;
  final String deliveryRegionKey;
}

final class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, key: const Key('customer-addresses-error')),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('customer-addresses-retry'),
              onPressed: onRetry,
              child: Text(l10n.adminRetry),
            ),
          ],
        ),
      ),
    );
  }
}

final class _RegionLoadError extends StatelessWidget {
  const _RegionLoadError({required this.message, required this.onRetry});

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('customer-address-regions-error'),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const Key('customer-address-regions-retry'),
              onPressed: onRetry,
              child: Text(AppLocalizations.of(context)!.adminRetry),
            ),
          ),
        ],
      ),
    ),
  );
}
