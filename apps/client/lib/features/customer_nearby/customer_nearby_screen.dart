import 'package:delivery_marketplace_client/features/customer_addresses/customer_addresses_service.dart';
import 'package:delivery_marketplace_client/features/customer_nearby/customer_nearby_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class CustomerNearbyScreen extends StatefulWidget {
  const CustomerNearbyScreen({super.key, required this.service});

  final CustomerNearbyGateway service;

  @override
  State<CustomerNearbyScreen> createState() => _CustomerNearbyScreenState();
}

final class _CustomerNearbyScreenState extends State<CustomerNearbyScreen> {
  List<CustomerAddress> _addresses = const [];
  List<CustomerNearbyStore> _stores = const [];
  int? _selectedAddressId;
  int? _selectedBranchId;
  bool _loadingAddresses = true;
  bool _loadingBranches = false;
  bool _showAddressError = false;
  bool _showBranchError = false;

  CustomerAddress? get _selectedAddress {
    for (final address in _addresses) {
      if (address.addressId == _selectedAddressId) return address;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  Future<void> _loadAddresses() async {
    setState(() {
      _loadingAddresses = true;
      _showAddressError = false;
      _selectedAddressId = null;
      _stores = const [];
      _selectedBranchId = null;
    });
    try {
      final addresses = await widget.service.listOwnAddresses();
      if (!mounted) return;
      setState(() {
        _addresses = addresses;
        _loadingAddresses = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _addresses = const [];
        _loadingAddresses = false;
        _showAddressError = true;
      });
    }
  }

  Future<void> _selectAddress(int? addressId) async {
    setState(() {
      _selectedAddressId = addressId;
      _selectedBranchId = null;
      _stores = const [];
      _showBranchError = false;
      _loadingBranches = addressId != null;
    });
    if (addressId == null) return;
    try {
      final stores = await widget.service.listNearbyStores(addressId);
      if (!mounted || _selectedAddressId != addressId) return;
      setState(() {
        _stores = stores;
        _loadingBranches = false;
      });
    } catch (_) {
      if (!mounted || _selectedAddressId != addressId) return;
      setState(() {
        _loadingBranches = false;
        _showBranchError = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageCode = Localizations.localeOf(context).languageCode;
    final selectedAddress = _selectedAddress;
    final mayShowDistance =
        selectedAddress?.latitude != null && selectedAddress?.longitude != null;
    final closestMeasuredBranchId = mayShowDistance
        ? _firstMeasuredBranchId()
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.customerNearbyTitle)),
      body: _loadingAddresses
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('customer-nearby-addresses-loading'),
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: ListView(
                    key: const Key('customer-nearby-list'),
                    padding: EdgeInsets.symmetric(
                      horizontal: constraints.maxWidth < 600 ? 16 : 28,
                      vertical: 20,
                    ),
                    children: [
                      if (_showAddressError)
                        _RetryCard(
                          key: const Key('customer-nearby-address-error'),
                          text: l10n.customerNearbyAddressesFailed,
                          retryText: l10n.adminRetry,
                          onRetry: _loadAddresses,
                        )
                      else if (_addresses.isEmpty)
                        Text(
                          l10n.customerNearbyNoAddresses,
                          key: const Key('customer-nearby-no-addresses'),
                        )
                      else ...[
                        DropdownButtonFormField<int>(
                          key: const Key('customer-nearby-address'),
                          initialValue: _selectedAddressId,
                          decoration: InputDecoration(
                            labelText: l10n.customerNearbyChooseAddress,
                          ),
                          items: [
                            for (final address in _addresses)
                              DropdownMenuItem(
                                value: address.addressId,
                                child: Text(
                                  '${address.label} · ${address.addressText}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _loadingBranches ? null : _selectAddress,
                        ),
                        if (_selectedAddressId == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: Text(
                              l10n.customerNearbyAddressRequired,
                              key: const Key(
                                'customer-nearby-address-required',
                              ),
                            ),
                          ),
                        if (_loadingBranches)
                          const Padding(
                            padding: EdgeInsets.all(28),
                            child: Center(
                              child: CircularProgressIndicator(
                                key: Key('customer-nearby-branches-loading'),
                              ),
                            ),
                          ),
                        if (_showBranchError)
                          _RetryCard(
                            key: const Key('customer-nearby-branches-error'),
                            text: l10n.customerNearbyBranchesFailed,
                            retryText: l10n.adminRetry,
                            onRetry: () => _selectAddress(_selectedAddressId),
                          ),
                        if (_selectedAddressId != null &&
                            !_loadingBranches &&
                            !_showBranchError &&
                            _stores.isEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: Text(
                              l10n.customerNearbyBranchesEmpty,
                              key: const Key('customer-nearby-branches-empty'),
                            ),
                          ),
                        for (final store in _stores) ...[
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              top: 22,
                              bottom: 4,
                            ),
                            child: Text(
                              store.localizedName(languageCode),
                              style: Theme.of(context).textTheme.titleLarge,
                              key: Key(
                                'customer-nearby-store-${store.storeId}',
                              ),
                            ),
                          ),
                          for (final branch in store.branches)
                            _BranchCard(
                              branch: branch,
                              selected: _selectedBranchId == branch.branchId,
                              showDistance: mayShowDistance,
                              isClosestMeasured:
                                  branch.branchId == closestMeasuredBranchId,
                              distanceLabel:
                                  l10n.customerNearbyStraightLineDistance,
                              closestLabel:
                                  l10n.customerNearbyClosestApproximateBranch,
                              chooseLabel: l10n.customerNearbyChooseBranch,
                              selectedLabel: l10n.customerNearbyBranchSelected,
                              onSelect: () => setState(
                                () => _selectedBranchId = branch.branchId,
                              ),
                            ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  int? _firstMeasuredBranchId() {
    for (final store in _stores) {
      for (final branch in store.branches) {
        if (branch.approximateDistanceMeters != null) return branch.branchId;
      }
    }
    return null;
  }
}

final class _BranchCard extends StatelessWidget {
  const _BranchCard({
    required this.branch,
    required this.selected,
    required this.showDistance,
    required this.isClosestMeasured,
    required this.distanceLabel,
    required this.closestLabel,
    required this.chooseLabel,
    required this.selectedLabel,
    required this.onSelect,
  });

  final CustomerNearbyBranch branch;
  final bool selected;
  final bool showDistance;
  final bool isClosestMeasured;
  final String distanceLabel;
  final String closestLabel;
  final String chooseLabel;
  final String selectedLabel;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final distance = branch.approximateDistanceMeters;
    final showThisDistance = showDistance && distance != null;
    return Card(
      key: Key('customer-nearby-branch-${branch.branchId}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              branch.address,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(branch.deliveryZone),
            if (showThisDistance && isClosestMeasured) ...[
              const SizedBox(height: 8),
              Text(
                closestLabel,
                key: Key('customer-nearby-closest-branch-${branch.branchId}'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ],
            if (showThisDistance) ...[
              const SizedBox(height: 8),
              Text(
                '$distanceLabel: ${_formatDistance(distance)}',
                key: Key('customer-nearby-distance-${branch.branchId}'),
              ),
            ],
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                key: Key('customer-nearby-branch-select-${branch.branchId}'),
                onPressed: onSelect,
                icon: Icon(
                  selected ? Icons.check_circle : Icons.circle_outlined,
                ),
                label: Text(selected ? selectedLabel : chooseLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatDistance(double meters) => meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.round()} m';
}

final class _RetryCard extends StatelessWidget {
  const _RetryCard({
    super.key,
    required this.text,
    required this.retryText,
    required this.onRetry,
  });

  final String text;
  final String retryText;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text),
          const SizedBox(height: 8),
          TextButton(onPressed: onRetry, child: Text(retryText)),
        ],
      ),
    ),
  );
}
