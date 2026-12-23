import 'dart:convert';

import 'package:delivery_marketplace_client/features/promotions_admin/feature_copy.dart';
import 'package:delivery_marketplace_client/features/promotions_admin/promotion_definitions_service.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

final class PromotionDefinitionsScreen extends StatefulWidget {
  const PromotionDefinitionsScreen({
    super.key,
    required this.service,
    required this.canView,
    required this.canCreate,
    required this.canEdit,
  });
  final PromotionDefinitionsService service;
  final bool canView, canCreate, canEdit;
  @override
  State<PromotionDefinitionsScreen> createState() =>
      _PromotionDefinitionsScreenState();
}

final class _PromotionDefinitionsScreenState
    extends State<PromotionDefinitionsScreen> {
  final _json = TextEditingController();
  List<Map<String, dynamic>> _versions = const [];
  bool _loading = true, _busy = false;
  String? _error, _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _json.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!widget.canView) {
      setState(() {
        _loading = false;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.service.list();
      if (mounted)
        setState(() {
          _versions = rows;
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = featureCopy(
            context,
            'Could not load promotion versions.',
            'تعذر تحميل إصدارات العروض.',
          );
        });
    }
  }

  Future<void> _create() async {
    final terms = _readTerms();
    if (terms == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.service.create(terms);
      _json.clear();
      _message = featureCopy(context, 'Draft created.', 'تم إنشاء المسودة.');
      await _load();
    } catch (_) {
      if (mounted)
        setState(() {
          _error = featureCopy(
            context,
            'The server rejected these terms or the request failed.',
            'رفض الخادم الشروط أو تعذر تنفيذ الطلب.',
          );
        });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic>? _readTerms() {
    try {
      final value = jsonDecode(_json.text);
      if (value is Map<String, dynamic>) return value;
    } on FormatException {
      // Report the same localized validation message for malformed JSON.
    }
    setState(
      () => _error = featureCopy(
        context,
        'Enter a JSON object with explicit promotion terms.',
        'أدخل كائن JSON يتضمن شروط العرض صراحةً.',
      ),
    );
    return null;
  }

  Future<void> _appendVersion(int definitionId) async {
    final terms = _readTerms();
    if (terms == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.service.append(definitionId, terms);
      _json.clear();
      _message = featureCopy(
        context,
        'New draft version created.',
        'تم إنشاء إصدار مسودة جديد.',
      );
      await _load();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = featureCopy(
            context,
            'The new version was rejected by the server.',
            'رفض الخادم الإصدار الجديد.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestApproval(int id) async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await widget.service.requestApproval(id);
      if (mounted)
        setState(
          () => _message = featureCopy(
            context,
            'Approval requested. Activation remains pending approval.',
            'تم طلب الموافقة. يظل التفعيل معلقاً حتى الموافقة.',
          ),
        );
      await _load();
    } catch (_) {
      if (mounted)
        setState(
          () => _error = featureCopy(
            context,
            'Could not request approval.',
            'تعذر طلب الموافقة.',
          ),
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = featureCopy(
      context,
      'Promotion definitions',
      'تعريفات العروض',
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            key: const Key('promotion-definitions-refresh'),
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: !_loading && !widget.canView && !widget.canCreate
          ? Center(
              child: Text(
                featureCopy(
                  context,
                  'View permission required.',
                  'يلزم إذن العرض.',
                ),
              ),
            )
          : _loading
          ? const Center(
              child: CircularProgressIndicator(
                key: Key('promotion-definitions-loading'),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                key: const Key('promotion-definitions-list'),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_error != null)
                    Text(
                      _error!,
                      key: const Key('promotion-definitions-error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  if (_message != null)
                    Text(
                      _message!,
                      key: const Key('promotion-definitions-message'),
                    ),
                  if (widget.canCreate) ...[
                    Text(
                      featureCopy(
                        context,
                        'Create a draft from explicit terms',
                        'إنشاء مسودة من شروط صريحة',
                      ),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      featureCopy(
                        context,
                        'No values are inferred. Include the complete terms accepted by the API.',
                        'لا تُستنتج أي قيم. أدرج الشروط الكاملة التي تقبلها الواجهة.',
                      ),
                    ),
                    TextField(
                      key: const Key('promotion-definition-create-json'),
                      controller: _json,
                      minLines: 4,
                      maxLines: 10,
                      decoration: const InputDecoration(labelText: 'JSON'),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton(
                        key: const Key('promotion-definition-create'),
                        onPressed: _busy ? null : _create,
                        child: Text(
                          featureCopy(context, 'Create draft', 'إنشاء مسودة'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (!widget.canView)
                    Text(
                      featureCopy(
                        context,
                        'Version listing requires view permission.',
                        'يتطلب عرض الإصدارات إذن العرض.',
                      ),
                    ),
                  if (widget.canView && _versions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        featureCopy(
                          context,
                          'No promotion versions.',
                          'لا توجد إصدارات عروض.',
                        ),
                        key: const Key('promotion-definitions-empty'),
                      ),
                    ),
                  if (widget.canView)
                    for (final item in _versions) _versionCard(item),
                ],
              ),
            ),
    );
  }

  Widget _versionCard(Map<String, dynamic> item) {
    final id = item['promotionVersionId'];
    final state = '${item['state'] ?? 'unknown'}';
    return Card(
      key: Key('promotion-version-$id'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${item['name'] ?? featureCopy(context, 'Promotion', 'عرض')} · ${featureCopy(context, 'version', 'الإصدار')} ${item['versionNumber'] ?? id}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${featureCopy(context, 'Status', 'الحالة')}: $state'),
            Text(
              '${featureCopy(context, 'Scope', 'النطاق')}: ${item['scopeKind'] ?? ''} / ${item['scopeRefId'] ?? ''}',
            ),
            Text(
              '${featureCopy(context, 'Window', 'الفترة')}: ${item['startsAtUtc'] ?? ''} — ${item['endsAtUtc'] ?? featureCopy(context, 'open', 'مفتوح')}',
            ),
            Text(
              '${featureCopy(context, 'Funding source', 'مصدر التمويل')}: ${item['fundingSource'] ?? ''}',
            ),
            if (state == 'draft' && widget.canEdit && id is int)
              OutlinedButton(
                key: Key('promotion-request-approval-$id'),
                onPressed: _busy ? null : () => _requestApproval(id),
                child: Text(
                  featureCopy(context, 'Request approval', 'طلب الموافقة'),
                ),
              ),
            if (widget.canCreate &&
                widget.canEdit &&
                item['promotionDefinitionId'] is int)
              OutlinedButton(
                key: Key(
                  'promotion-append-version-${item['promotionDefinitionId']}',
                ),
                onPressed: _busy
                    ? null
                    : () =>
                          _appendVersion(item['promotionDefinitionId'] as int),
                child: Text(
                  featureCopy(
                    context,
                    'Append explicit version terms',
                    'إضافة شروط إصدار صريحة',
                  ),
                ),
              ),
            if (state == 'pending')
              Text(
                featureCopy(
                  context,
                  'Awaiting independent approval.',
                  'بانتظار موافقة مستقلة.',
                ),
                key: Key('promotion-pending-$id'),
              ),
            ExpansionTile(
              title: Text(featureCopy(context, 'Full terms', 'كامل الشروط')),
              children: [
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(item),
                  textDirection: TextDirection.ltr,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
