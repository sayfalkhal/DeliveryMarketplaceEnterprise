// ignore_for_file: deprecated_member_use

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:delivery_marketplace_client/features/customer_catalog/customer_catalog_service.dart';
import 'package:delivery_marketplace_client/features/purchase_checklist/delivery_purchase_checklist_service.dart';

import 'purchase_change_approval_service.dart';

/// Assigned courier view for requesting a server-priced proposal from a
/// previously recorded T064 actual. No price or replacement item is editable.
final class CourierPurchaseChangeProposalScreen extends StatefulWidget {
  const CourierPurchaseChangeProposalScreen({
    super.key,
    required this.service,
    required this.checklistService,
    this.catalogService,
    required this.orderId,
    required this.deliveryUnitId,
  });

  final PurchaseChangeApprovalService service;
  final DeliveryPurchaseChecklistService checklistService;
  final CustomerCatalogService? catalogService;
  final int orderId;
  final int deliveryUnitId;

  @override
  State<CourierPurchaseChangeProposalScreen> createState() =>
      _CourierPurchaseChangeProposalScreenState();
}

final class _CourierPurchaseChangeProposalScreenState
    extends State<CourierPurchaseChangeProposalScreen> {
  final _random = Random.secure();
  final Map<String, String> _requestKeys = {};
  final Map<int, List<CustomerCatalogProduct>> _productsByBranch = {};
  final Set<int> _loadingBranches = {};
  final Set<int> _failedBranches = {};
  final Map<String, int> _selectedReplacementIds = {};
  DeliveryPurchaseChecklist? _checklist;
  List<PurchaseChangeProposal> _proposals = const [];
  bool _loading = true;
  String? _message;
  bool _messageSuccess = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _copy(
            isArabic,
            'Request purchase change approval',
            'طلب موافقة على تغيير الشراء',
          ),
        ),
        actions: [
          IconButton(
            tooltip: _copy(isArabic, 'Refresh', 'تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && _checklist == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null && _checklist != null)
                  _Notice(message: _message!, success: _messageSuccess),
                if (_checklist == null)
                  _Notice(
                    message: _copy(
                      isArabic,
                      'Could not load this assigned unit. The server has not confirmed your access.',
                      'تعذر تحميل هالوحدة المسندة. الخادم ما أكّد صلاحية وصولك.',
                    ),
                    success: false,
                  )
                else ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _copy(
                              isArabic,
                              'Order ${widget.orderId} · unit ${widget.deliveryUnitId}',
                              'الطلب ${widget.orderId} · الوحدة ${widget.deliveryUnitId}',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _copy(
                              isArabic,
                              'The customer must approve a versioned change in the app before the affected item can be purchased. Proposals and prices are computed by the server from the confirmed snapshot, T064 actuals, and B05 pricing.',
                              'لازم الزبون يوافق على تغيير بإصدار محدد داخل التطبيق قبل شراء الصنف المتأثر. الخادم بيحسب الطلب والسعر من لقطة الطلب المؤكدة والفعلي من T064 وتسعير B05.',
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _copy(
                              isArabic,
                              'Prices are never entered here. A replacement can only be selected from the original branch catalog; this screen does not complete a purchase.',
                              'ما في إدخال أسعار هون. البديل بينختار بس من كتالوج الفرع الأصلي؛ هالشاشة ما بتكمل عملية شراء.',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final branch in _checklist!.branches)
                    for (final line in branch.lines)
                      _courierLine(branch, line, isArabic),
                  if (_checklist!.unresolvedLines.isNotEmpty)
                    _Notice(
                      message: _copy(
                        isArabic,
                        'Custom items without confirmed store and price details cannot be proposed here.',
                        'الأصناف الخاصة اللي ما إلها متجر وسعر مؤكدين ما فينا نطلب موافقة عليها هون.',
                      ),
                      success: false,
                    ),
                  const SizedBox(height: 12),
                  for (final proposal in _proposals) ...[
                    _ProposalCard(proposal: proposal, isArabic: isArabic),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),
    );
  }

  Widget _courierLine(
    DeliveryPurchaseChecklistBranch branch,
    DeliveryPurchaseChecklistLine line,
    bool isArabic,
  ) {
    final active = _proposals.any(
      (proposal) =>
          proposal.sourceLineKey == line.lineKey &&
          proposal.status == 'pending',
    );
    final hasActual = line.actual != null;
    final canRequest = hasActual && line.requiresCustomerApproval && !active;
    final name = isArabic ? line.productNameAr : line.productNameEn;
    final storeName = isArabic ? branch.storeNameAr : branch.storeNameEn;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(name, style: Theme.of(context).textTheme.titleSmall),
            Text(
              _copy(
                isArabic,
                '$storeName · branch ${branch.branchId}',
                '$storeName · الفرع ${branch.branchId}',
              ),
            ),
            Text(
              !hasActual
                  ? _copy(
                      isArabic,
                      'No T064 actual is recorded for this item.',
                      'ما تسجلت قيمة فعلية لهالصنف ضمن T064.',
                    )
                  : line.actual!.quantity == 0
                  ? _copy(
                      isArabic,
                      'T064 actual: unavailable (quantity 0).',
                      'الفعلي من T064: غير متوفر (الكمية 0).',
                    )
                  : _copy(
                      isArabic,
                      'T064 actual: ${line.actual!.quantity} × ${line.actual!.unitPriceMinor} minor ${line.actual!.currency}.',
                      'الفعلي من T064: ${line.actual!.quantity} × ${line.actual!.unitPriceMinor} وحدة صغرى ${line.actual!.currency}.',
                    ),
            ),
            if (!line.requiresCustomerApproval && hasActual)
              Text(
                _copy(
                  isArabic,
                  'Current actual matches the confirmed B05 price rules; no change request is needed.',
                  'الفعلي الحالي مطابق لقواعد سعر B05 المؤكدة؛ ما في داعي لطلب تغيير.',
                ),
              ),
            if (active)
              Text(
                _copy(
                  isArabic,
                  'A proposal is pending. Purchase of this item remains blocked.',
                  'في طلب موافقة معلّق. شراء هالصنف بعده ممنوع.',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (canRequest)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  onPressed: _loading ? null : () => _request(line),
                  child: Text(
                    _copy(
                      isArabic,
                      line.actual!.quantity == 0
                          ? 'Request unavailability approval'
                          : 'Request quantity / price approval',
                      line.actual!.quantity == 0
                          ? 'طلب موافقة على عدم التوفر'
                          : 'طلب موافقة على الكمية / السعر',
                    ),
                  ),
                ),
              ),
            if (widget.catalogService != null &&
                hasActual &&
                line.requiresCustomerApproval &&
                line.allocatedQuantity > 0 &&
                !active)
              _replacementPicker(branch, line, isArabic),
            Text(
              _copy(
                isArabic,
                widget.catalogService == null
                    ? 'Replacement proposals are unavailable because the authenticated branch catalog is not connected.'
                    : 'The server validates and prices a selected replacement from this original branch.',
                widget.catalogService == null
                    ? 'طلبات البدائل غير متاحة لأن كتالوج الفرع الموثّق مش موصول.'
                    : 'الخادم بيتحقق وبيسعّر البديل المختار من هالفرع الأصلي.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _replacementPicker(
    DeliveryPurchaseChecklistBranch branch,
    DeliveryPurchaseChecklistLine line,
    bool isArabic,
  ) {
    final products = _productsByBranch[branch.branchId];
    final selectedId = _selectedReplacementIds[line.lineKey];
    final loading = _loadingBranches.contains(branch.branchId);
    final failed = _failedBranches.contains(branch.branchId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (products == null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: loading
                  ? null
                  : () => _loadBranchProducts(branch.branchId),
              child: Text(
                loading
                    ? _copy(
                        isArabic,
                        'Loading branch catalog…',
                        'عم نحمل كتالوج الفرع…',
                      )
                    : _copy(
                        isArabic,
                        'Choose replacement from original branch',
                        'اختيار بديل من الفرع الأصلي',
                      ),
              ),
            ),
          )
        else if (products.isEmpty)
          Text(
            _copy(
              isArabic,
              'No available products were returned for this branch.',
              'ما رجع الخادم أصناف متاحة لهالفرع.',
            ),
          )
        else ...[
          DropdownButtonFormField<int>(
            key: Key('replacement-product-${line.lineKey}'),
            value: products.any((product) => product.productId == selectedId)
                ? selectedId
                : null,
            decoration: InputDecoration(
              labelText: _copy(
                isArabic,
                'Replacement from this branch',
                'بديل من هالفرع',
              ),
            ),
            items: [
              for (final product in products)
                DropdownMenuItem<int>(
                  value: product.productId,
                  child: Text(product.localizedName(isArabic ? 'ar' : 'en')),
                ),
            ],
            onChanged: (value) => setState(() {
              if (value == null) {
                _selectedReplacementIds.remove(line.lineKey);
              } else {
                _selectedReplacementIds[line.lineKey] = value;
              }
            }),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonal(
              onPressed: selectedId == null || _loading
                  ? null
                  : () => _requestReplacement(line, selectedId),
              child: Text(
                _copy(
                  isArabic,
                  'Request replacement approval',
                  'طلب موافقة على البديل',
                ),
              ),
            ),
          ),
        ],
        if (failed)
          Text(
            _copy(
              isArabic,
              'Branch catalog unavailable. Replacement is blocked.',
              'كتالوج الفرع غير متاح. البديل ممنوع حالياً.',
            ),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }

  Future<void> _loadBranchProducts(int branchId) async {
    final catalog = widget.catalogService;
    if (catalog == null || _loadingBranches.contains(branchId)) return;
    setState(() {
      _loadingBranches.add(branchId);
      _failedBranches.remove(branchId);
    });
    try {
      final products = await catalog.listProducts(branchId);
      if (!mounted) return;
      setState(() {
        _productsByBranch[branchId] = products;
        _loadingBranches.remove(branchId);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingBranches.remove(branchId);
        _failedBranches.add(branchId);
      });
    }
  }

  Future<void> _requestReplacement(
    DeliveryPurchaseChecklistLine line,
    int productId,
  ) async {
    final checklist = _checklist!;
    final actual = line.actual;
    final quantity = line.allocatedQuantity;
    if (actual == null || quantity <= 0) return;
    final fingerprint =
        '${line.lineKey}:${checklist.orderVersion}:${checklist.unitVersion}:${actual.revision}:replacement:$productId:$quantity';
    final idempotencyKey = _requestKeys.putIfAbsent(fingerprint, _newKey);
    setState(() => _loading = true);
    try {
      await widget.service.requestCourierProposal(
        orderId: checklist.orderId,
        deliveryUnitId: checklist.deliveryUnitId,
        expectedOrderVersion: checklist.orderVersion,
        expectedUnitVersion: checklist.unitVersion,
        sourceLineKey: line.lineKey,
        expectedActualRevision: actual.revision,
        changeKind: 'replacement',
        proposedQuantity: quantity,
        proposedProductId: productId,
        idempotencyKey: idempotencyKey,
      );
      _requestKeys.remove(fingerprint);
      if (mounted) {
        setState(() {
          _messageSuccess = true;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            'Replacement proposal submitted. The server will price it and the affected purchase remains blocked until the customer decides.',
            'تم إرسال طلب البديل. الخادم بيسعّره وشراء الصنف بيضل ممنوع لحد قرار الزبون.',
          );
        });
      }
      await _load(keepMessage: true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _messageSuccess = false;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            'Replacement was not accepted. Refresh and retry only if the original branch catalog still offers it.',
            'ما انقبل البديل. حدّث الصفحة وحاول بس إذا كتالوج الفرع الأصلي بعده بيعرضه.',
          );
        });
      }
    }
  }

  Future<void> _request(DeliveryPurchaseChecklistLine line) async {
    final checklist = _checklist!;
    final actual = line.actual!;
    final changeKind = actual.quantity == 0 ? 'unavailable' : 'quantity';
    final fingerprint =
        '${line.lineKey}:${checklist.orderVersion}:${checklist.unitVersion}:${actual.revision}:$changeKind';
    final idempotencyKey = _requestKeys.putIfAbsent(fingerprint, _newKey);
    setState(() => _loading = true);
    try {
      await widget.service.requestCourierProposal(
        orderId: checklist.orderId,
        deliveryUnitId: checklist.deliveryUnitId,
        expectedOrderVersion: checklist.orderVersion,
        expectedUnitVersion: checklist.unitVersion,
        sourceLineKey: line.lineKey,
        expectedActualRevision: actual.revision,
        changeKind: changeKind,
        proposedQuantity: actual.quantity,
        idempotencyKey: idempotencyKey,
      );
      _requestKeys.remove(fingerprint);
      if (mounted)
        setState(() {
          _messageSuccess = true;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            'Proposal submitted. The affected purchase remains blocked until the customer decides.',
            'تم إرسال الطلب. شراء الصنف المتأثر بيضل ممنوع لحد ما الزبون يقرر.',
          );
        });
      await _load(keepMessage: true);
    } catch (_) {
      if (mounted)
        setState(() {
          _messageSuccess = false;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            'The server did not accept the proposal. Refresh the assigned unit and review the latest actual before retrying.',
            'الخادم ما قبل الطلب. حدّث الوحدة المسندة وراجع آخر كمية وسعر فعلي قبل إعادة المحاولة.',
          );
        });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _load({bool keepMessage = false}) async {
    if (mounted) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        widget.checklistService.load(
          orderId: widget.orderId,
          deliveryUnitId: widget.deliveryUnitId,
        ),
        widget.service.listForCourier(
          orderId: widget.orderId,
          deliveryUnitId: widget.deliveryUnitId,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _checklist = results[0] as DeliveryPurchaseChecklist;
        _proposals = results[1] as List<PurchaseChangeProposal>;
        if (!keepMessage) _message = null;
      });
    } catch (_) {
      if (mounted) setState(() => _checklist = null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _newKey() => List.generate(
    24,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// Customer-owned proposal view. The API checks the customer session against
/// order ownership and accepts only the exact proposal revision on screen.
final class CustomerPurchaseChangeApprovalScreen extends StatefulWidget {
  const CustomerPurchaseChangeApprovalScreen({
    super.key,
    required this.service,
    required this.orderId,
    required this.deliveryUnitId,
  });

  final PurchaseChangeApprovalService service;
  final int orderId;
  final int deliveryUnitId;

  @override
  State<CustomerPurchaseChangeApprovalScreen> createState() =>
      _CustomerPurchaseChangeApprovalScreenState();
}

final class _CustomerPurchaseChangeApprovalScreenState
    extends State<CustomerPurchaseChangeApprovalScreen> {
  final _random = Random.secure();
  final Map<String, String> _decisionKeys = {};
  List<PurchaseChangeProposal> _proposals = const [];
  bool _loading = true;
  String? _message;
  bool _messageSuccess = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _copy(isArabic, 'Purchase change approvals', 'موافقات تغيير الشراء'),
        ),
        actions: [
          IconButton(
            tooltip: _copy(isArabic, 'Refresh', 'تحديث'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading && _proposals.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_message != null)
                  _Notice(message: _message!, success: _messageSuccess),
                if (!_loading && _proposals.isEmpty)
                  _Notice(
                    message: _copy(
                      isArabic,
                      'There are no purchase change proposals for this unit.',
                      'ما في طلبات تغيير شراء لهالوحدة.',
                    ),
                    success: true,
                  ),
                for (final proposal in _proposals) ...[
                  _ProposalCard(
                    proposal: proposal,
                    isArabic: isArabic,
                    onApprove: proposal.status == 'pending' && !_loading
                        ? () => _decide(proposal, true)
                        : null,
                    onReject: proposal.status == 'pending' && !_loading
                        ? () => _decide(proposal, false)
                        : null,
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
    );
  }

  Future<void> _decide(PurchaseChangeProposal proposal, bool approve) async {
    final decision = approve ? 'approved' : 'rejected';
    final fingerprint =
        '${proposal.proposalId}:${proposal.proposalRevision}:$decision';
    final key = _decisionKeys.putIfAbsent(fingerprint, _newKey);
    setState(() => _loading = true);
    try {
      await widget.service.decideForCustomer(
        orderId: widget.orderId,
        deliveryUnitId: widget.deliveryUnitId,
        proposal: proposal,
        approve: approve,
        idempotencyKey: key,
      );
      _decisionKeys.remove(fingerprint);
      if (mounted) {
        setState(() {
          _messageSuccess = true;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            approve
                ? 'Approval recorded for this proposal revision.'
                : 'Rejection recorded for this proposal revision.',
            approve
                ? 'تم تسجيل الموافقة على هالإصدار.'
                : 'تم تسجيل الرفض على هالإصدار.',
          );
        });
      }
      await _load(keepMessage: true);
    } catch (_) {
      if (mounted)
        setState(() {
          _messageSuccess = false;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            'The decision was not accepted. Refresh to check the current proposal revision.',
            'ما انقبل القرار. حدّث الصفحة لتتأكد من إصدار الطلب الحالي.',
          );
        });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _load({bool keepMessage = false}) async {
    if (mounted) setState(() => _loading = true);
    try {
      final value = await widget.service.listForCustomer(
        orderId: widget.orderId,
        deliveryUnitId: widget.deliveryUnitId,
      );
      if (!mounted) return;
      setState(() {
        _proposals = value;
        if (!keepMessage) _message = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _proposals = const [];
          _messageSuccess = false;
          _message = _copy(
            Localizations.localeOf(context).languageCode == 'ar',
            'Could not load the proposals for your order.',
            'تعذر تحميل طلبات التغيير لطلبك.',
          );
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _newKey() => List.generate(
    24,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

final class _ProposalCard extends StatelessWidget {
  const _ProposalCard({
    required this.proposal,
    required this.isArabic,
    this.onApprove,
    this.onReject,
  });

  final PurchaseChangeProposal proposal;
  final bool isArabic;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final source = proposal.source;
    final quote = proposal.quote;
    final sourceStore = isArabic ? source.storeNameAr : source.storeNameEn;
    final sourceItem = isArabic ? source.productNameAr : source.productNameEn;
    final label = switch (proposal.changeKind) {
      'quantity' => _copy(
        isArabic,
        'Quantity / price change',
        'تغيير كمية / سعر',
      ),
      'unavailable' => _copy(isArabic, 'Item unavailable', 'الصنف غير متوفر'),
      'replacement' => _copy(isArabic, 'Replacement item', 'صنف بديل'),
      _ => proposal.changeKind,
    };
    final status = switch (proposal.status) {
      'pending' => _copy(
        isArabic,
        'Pending customer decision',
        'بانتظار قرار الزبون',
      ),
      'approved' => _copy(isArabic, 'Approved', 'موافق عليه'),
      'rejected' => _copy(isArabic, 'Rejected', 'مرفوض'),
      'superseded' => _copy(
        isArabic,
        'Superseded by a newer actual update',
        'استُبدل بتحديث فعلي أحدث',
      ),
      _ => proposal.status,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _copy(
                isArabic,
                'Proposal #${proposal.proposalId} · revision ${proposal.proposalRevision}',
                'طلب #${proposal.proposalId} · الإصدار ${proposal.proposalRevision}',
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('$label · $status'),
            const SizedBox(height: 8),
            Text(
              _copy(
                isArabic,
                'Original item: $sourceItem · $sourceStore · branch ${source.branchId} · requested ${source.requestedQuantity}${source.allocatedQuantity == null ? '' : ' · assigned ${source.allocatedQuantity}'}',
                'الصنف الأصلي: $sourceItem · $sourceStore · الفرع ${source.branchId} · المطلوب ${source.requestedQuantity}${source.allocatedQuantity == null ? '' : ' · المخصص ${source.allocatedQuantity}'}',
              ),
            ),
            Text(
              proposal.actual.quantity == 0
                  ? _copy(
                      isArabic,
                      'T064 actual: unavailable (quantity 0).',
                      'الفعلي من T064: غير متوفر (كمية 0).',
                    )
                  : _copy(
                      isArabic,
                      'T064 actual: ${proposal.actual.quantity} × ${proposal.actual.unitPriceMinor} minor ${proposal.actual.currency}.',
                      'الفعلي من T064: ${proposal.actual.quantity} × ${proposal.actual.unitPriceMinor} وحدة صغرى ${proposal.actual.currency}.',
                    ),
            ),
            const Divider(height: 24),
            Text(
              _copy(
                isArabic,
                'Server-computed B05 quote · quote ${proposal.quoteId} · revision ${proposal.proposalRevision}',
                'عرض سعر B05 المحسوب من الخادم · العرض ${proposal.quoteId} · الإصدار ${proposal.proposalRevision}',
              ),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final line in quote.itemLines)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  (isArabic ? line.nameAr : line.nameEn) ??
                      _copy(isArabic, 'Quoted item', 'صنف مسعّر'),
                ),
                subtitle: Text(
                  _copy(
                    isArabic,
                    'Quantity ${line.quantity ?? '—'} · ${line.lineSubtotalMinor} minor ${line.currency}',
                    'الكمية ${line.quantity ?? '—'} · ${line.lineSubtotalMinor} وحدة صغرى ${line.currency}',
                  ),
                ),
              ),
            Text(
              _copy(
                isArabic,
                'Items ${quote.itemSubtotalMinor} · delivery ${quote.deliveryFeeMinor} · discount ${quote.discountMinor} · total ${quote.totalMinor} ${quote.currency}',
                'الأصناف ${quote.itemSubtotalMinor} · التوصيل ${quote.deliveryFeeMinor} · الخصم ${quote.discountMinor} · الإجمالي ${quote.totalMinor} ${quote.currency}',
              ),
            ),
            if (proposal.status == 'pending') ...[
              const SizedBox(height: 8),
              Text(
                _copy(
                  isArabic,
                  'Purchase of the affected item is blocked until you decide on this exact revision.',
                  'شراء الصنف المتأثر ممنوع لحد ما تقرر بهالإصدار المحدد.',
                ),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: onApprove,
                    child: Text(
                      _copy(isArabic, 'Approve quote', 'الموافقة على السعر'),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: onReject,
                    child: Text(_copy(isArabic, 'Reject', 'رفض')),
                  ),
                ],
              ),
            ],
            if (proposal.decision != null)
              Text(
                _copy(
                  isArabic,
                  'Decision recorded: ${proposal.decision!.decision} · ${proposal.decision!.occurredAtUtc.toLocal()}',
                  'القرار مسجّل: ${proposal.decision!.decision} · ${proposal.decision!.occurredAtUtc.toLocal()}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

final class _Notice extends StatelessWidget {
  const _Notice({required this.message, required this.success});

  final String message;
  final bool success;

  @override
  Widget build(BuildContext context) => Card(
    color: success
        ? Theme.of(context).colorScheme.secondaryContainer
        : Theme.of(context).colorScheme.errorContainer,
    child: Padding(padding: const EdgeInsets.all(14), child: Text(message)),
  );
}

String _copy(bool isArabic, String en, String ar) => isArabic ? ar : en;
