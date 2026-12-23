import 'dart:convert';

import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
import 'package:delivery_marketplace_client/features/loyalty_admin/loyalty_service.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class LoyaltyProgramsScreen extends StatefulWidget {
  const LoyaltyProgramsScreen({
    super.key,
    required this.service,
    required this.canView,
    required this.canCreate,
    required this.canEdit,
    required this.canApprove,
  });
  final LoyaltyAdminService service;
  final bool canView, canCreate, canEdit, canApprove;
  @override
  State<LoyaltyProgramsScreen> createState() => _LoyaltyProgramsScreenState();
}

final class _LoyaltyProgramsScreenState extends State<LoyaltyProgramsScreen> {
  final _configuration = TextEditingController();
  List<Map<String, dynamic>> _programs = const [];
  bool _loading = true, _busy = false;
  String? _error, _message;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _configuration.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!widget.canView) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final rows = await widget.service.listPrograms();
      if (mounted) {
        setState(() {
          _programs = rows;
          _loading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = featureCopy(
            context,
            'Could not load loyalty program versions.',
            'تعذر تحميل إصدارات برنامج الولاء.',
          );
        });
    }
  }

  Future<void> _create() async {
    final Object? parsed;
    try {
      parsed = jsonDecode(_configuration.text);
    } on FormatException {
      setState(
        () => _error = featureCopy(
          context,
          'Enter explicit configuration as a JSON object.',
          'أدخل إعدادات صريحة على شكل كائن JSON.',
        ),
      );
      return;
    }
    if (parsed is! Map<String, dynamic>) {
      setState(
        () => _error = featureCopy(
          context,
          'Configuration must be a JSON object.',
          'يجب أن تكون الإعدادات كائن JSON.',
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.createProgram(parsed);
      _configuration.clear();
      _message = featureCopy(
        context,
        'Disabled version created.',
        'تم إنشاء إصدار معطل.',
      );
      await _load();
    } catch (_) {
      if (mounted)
        setState(
          () => _error = featureCopy(
            context,
            'Program configuration was rejected.',
            'رُفض إعداد البرنامج.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enable(Map<String, dynamic> row, bool enabled) async {
    final id = row['programVersionId'];
    if (id is! int) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.setEnabled(id, enabled);
      _message = enabled
          ? featureCopy(
              context,
              'Enable request accepted by the approval-authorized API.',
              'قبلت الواجهة المخولة بالموافقة طلب التفعيل.',
            )
          : featureCopy(
              context,
              'Program version disabled.',
              'تم تعطيل إصدار البرنامج.',
            );
      await _load();
    } catch (_) {
      if (mounted)
        setState(
          () => _error = featureCopy(
            context,
            enabled
                ? 'Approval permission or server validation is required to enable.'
                : 'Could not disable this version.',
            'يتطلب التفعيل إذن الموافقة أو تحقق الخادم.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading)
      return const Center(
        child: CircularProgressIndicator(key: Key('loyalty-programs-loading')),
      );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        key: const Key('loyalty-programs-list'),
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Text(
              _error!,
              key: const Key('loyalty-programs-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_message != null)
            Text(_message!, key: const Key('loyalty-programs-message')),
          if (widget.canCreate)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      featureCopy(
                        context,
                        'Create an explicit program version',
                        'إنشاء إصدار برنامج بإعدادات صريحة',
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      featureCopy(
                        context,
                        'No earning or conversion policy is assumed. New versions are disabled.',
                        'لا تُفترض سياسة كسب أو تحويل. تُنشأ الإصدارات معطلة.',
                      ),
                    ),
                    TextField(
                      key: const Key('loyalty-program-create-json'),
                      controller: _configuration,
                      minLines: 4,
                      maxLines: 10,
                      decoration: const InputDecoration(labelText: 'JSON'),
                    ),
                    FilledButton(
                      key: const Key('loyalty-program-create'),
                      onPressed: _busy ? null : _create,
                      child: Text(
                        featureCopy(
                          context,
                          'Create disabled version',
                          'إنشاء إصدار معطل',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (!widget.canView)
            Text(
              featureCopy(
                context,
                'Program listing requires view permission.',
                'يتطلب عرض البرامج إذن العرض.',
              ),
            ),
          if (widget.canView && _programs.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                featureCopy(
                  context,
                  'No program versions.',
                  'لا توجد إصدارات برنامج.',
                ),
                key: const Key('loyalty-programs-empty'),
              ),
            ),
          if (widget.canView)
            for (final row in _programs) _card(row),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> row) {
    final id = row['programVersionId'];
    final enabled = row['enabled'] == true;
    return Card(
      key: Key('loyalty-program-$id'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${featureCopy(context, 'Version', 'الإصدار')} ${row['versionNumber']} · #$id',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text(
              '${featureCopy(context, 'Created', 'أُنشئ')}: ${row['createdAtUtc'] ?? ''}',
            ),
            SelectableText(
              const JsonEncoder.withIndent('  ')
                  .convert(row['configuration'] ?? const {}),
              textDirection: TextDirection.ltr,
            ),
            if (!enabled && widget.canApprove && id is int)
              FilledButton(
                key: Key('loyalty-program-enable-$id'),
                onPressed: _busy ? null : () => _enable(row, true),
                child: Text(
                  featureCopy(
                    context,
                    'Enable with approval permission',
                    'تفعيل بإذن الموافقة',
                  ),
                ),
              ),
            if (enabled && widget.canEdit && id is int)
              OutlinedButton(
                key: Key('loyalty-program-disable-$id'),
                onPressed: _busy ? null : () => _enable(row, false),
                child: Text(
                  featureCopy(context, 'Disable version', 'تعطيل الإصدار'),
                ),
              ),
            if (enabled)
              Text(
                featureCopy(context, 'Enabled', 'مفعل'),
                key: Key('loyalty-program-enabled-$id'),
              ),
          ],
        ),
      ),
    );
  }
}
