import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_service.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class LoyaltySelfScreen extends StatefulWidget {
  const LoyaltySelfScreen({super.key, required this.service});
  final LoyaltyAdminService service;
  @override
  State<LoyaltySelfScreen> createState() => _LoyaltySelfScreenState();
}

final class _LoyaltySelfScreenState extends State<LoyaltySelfScreen> {
  Map<String, dynamic>? _balance;
  List<Map<String, dynamic>> _entries = const [];
  bool _loading = true;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        widget.service.ownBalance(),
        widget.service.ownEntries(),
      ]);
      if (mounted)
        setState(() {
          _balance = results[0] as Map<String, dynamic>;
          _entries = results[1] as List<Map<String, dynamic>>;
          _loading = false;
          _error = null;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = featureCopy(
            context,
            'Your loyalty information is unavailable.',
            'معلومات الولاء الخاصة بك غير متاحة.',
          );
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Center(
        child: CircularProgressIndicator(key: Key('loyalty-self-loading')),
      );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const Key('loyalty-self-entries'),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            featureCopy(context, 'My loyalty balance', 'رصيد الولاء الخاص بي'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (_error != null)
            Text(_error!, key: const Key('loyalty-self-error')),
          if (_balance != null)
            Card(
              key: const Key('loyalty-self-balance'),
              child: ListTile(
                title: Text(
                  featureCopy(context, 'Points balance', 'رصيد النقاط'),
                ),
                trailing: Text('${_balance!['points'] ?? '0'}'),
              ),
            ),
          Text(
            featureCopy(context, 'Read-only activity', 'سجل للقراءة فقط'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (_entries.isEmpty)
            Text(
              featureCopy(context, 'No entries.', 'لا توجد حركات.'),
              key: const Key('loyalty-self-empty'),
            ),
          for (final entry in _entries)
            Card(
              child: ListTile(
                title: Text('${entry['kind']} · ${entry['pointsDelta']}'),
                subtitle: Text(
                  '${entry['sourceReference'] ?? ''} · ${entry['occurredAtUtc'] ?? ''}',
                ),
                trailing: Text('${entry['balanceAfter'] ?? ''}'),
              ),
            ),
        ],
      ),
    );
  }
}
