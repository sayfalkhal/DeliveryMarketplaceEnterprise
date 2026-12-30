// ignore_for_file: deprecated_member_use

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:delivery_marketplace_client/core/network/api_client.dart';

import 'delivery_assignment_service.dart';

/// A scoped employee surface for manually offering one execution unit to a
/// chosen delivery account and for responding to offers returned for the
/// authenticated session. API authorization and eligibility remain decisive.
final class DeliveryAssignmentScreen extends StatefulWidget {
  const DeliveryAssignmentScreen({
    super.key,
    required this.service,
    required this.canOffer,
    required this.canReviewOffers,
    required this.canViewSettings,
    required this.canEditSettings,
    this.onOfferAccepted,
  });

  final DeliveryAssignmentService service;
  final bool canOffer;
  final bool canReviewOffers;
  final bool canViewSettings;
  final bool canEditSettings;
  final ValueChanged<DeliveryAssignmentOffer>? onOfferAccepted;

  @override
  State<DeliveryAssignmentScreen> createState() =>
      _DeliveryAssignmentScreenState();
}

final class _DeliveryAssignmentScreenState
    extends State<DeliveryAssignmentScreen> {
  final _orderId = TextEditingController();
  final _unitId = TextEditingController();
  final _targetAccountId = TextEditingController();
  final _orderVersion = TextEditingController();
  final _unitVersion = TextEditingController();
  final _orderStatus = TextEditingController(text: 'confirmed');
  final _timeoutSeconds = TextEditingController();
  final _random = Random.secure();
  final Map<String, String> _responseKeys = {};
  List<DeliveryAssignmentOffer> _offers = const [];
  DeliveryAssignmentSettings? _settings;
  bool _loadingOffers = false;
  bool _loadingSettings = false;
  bool _savingSettings = false;
  bool _submittingOffer = false;
  String? _message;
  bool _messageSuccess = false;
  String? _pendingOperationReference;
  String? _pendingIdempotencyKey;
  String? _pendingRequestFingerprint;

  @override
  void initState() {
    super.initState();
    if (widget.canReviewOffers) _loadOffers();
    if (widget.canViewSettings) _loadSettings();
  }

  @override
  void dispose() {
    _orderId.dispose();
    _unitId.dispose();
    _targetAccountId.dispose();
    _orderVersion.dispose();
    _unitVersion.dispose();
    _orderStatus.dispose();
    _timeoutSeconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    return Scaffold(
      appBar: AppBar(
        title: Text(_copy(isArabic, 'Delivery assignment', 'إسناد الدلفري')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_message != null) ...[
            _Notice(
              message: _message!,
              success: _messageSuccess,
              onDismiss: () => setState(() => _message = null),
            ),
            const SizedBox(height: 12),
          ],
          if (widget.canOffer) _offerForm(isArabic),
          if (widget.canViewSettings) ...[
            const SizedBox(height: 12),
            _settingsCard(isArabic),
          ],
          if (widget.canOffer && widget.canReviewOffers)
            const SizedBox(height: 20),
          if (widget.canReviewOffers) _myOffers(isArabic),
          if (!widget.canOffer &&
              !widget.canReviewOffers &&
              !widget.canViewSettings &&
              !widget.canEditSettings)
            _Notice(
              message: _copy(
                isArabic,
                'This session has no delivery assignment scope.',
                'هذه الجلسة لا تملك صلاحية نطاق إسناد الدلفري.',
              ),
              success: false,
            ),
          if (widget.canEditSettings && !widget.canViewSettings)
            _Notice(
              message: _copy(
                isArabic,
                'Timeout settings are unavailable without the settings view scope.',
                'إعداد المهلة مش متاح بلا صلاحية عرض الإعدادات.',
              ),
              success: false,
            ),
        ],
      ),
    );
  }

  Widget _offerForm(bool isArabic) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _copy(isArabic, 'Manual offer', 'عرض يدوي'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            _copy(
              isArabic,
              'Enter one order unit and the delivery account you selected. The API checks exact scope, current state, eligibility, and configured timeout; an ID alone does not establish eligibility.',
              'أدخل وحدة الطلب وحساب الدلفري الذي اخترته. الـAPI يتحقق من النطاق والحالة والأهلية والمهلة المضبوطة؛ المعرّف وحده لا يثبت الأهلية.',
            ),
          ),
          const SizedBox(height: 12),
          _numberField(_orderId, _copy(isArabic, 'Order ID', 'معرّف الطلب')),
          _numberField(
            _unitId,
            _copy(isArabic, 'Delivery unit ID', 'معرّف وحدة التنفيذ'),
          ),
          _numberField(
            _targetAccountId,
            _copy(
              isArabic,
              'Selected delivery account ID',
              'معرّف حساب الدلفري المختار',
            ),
          ),
          _numberField(
            _orderVersion,
            _copy(isArabic, 'Expected order version', 'إصدار الطلب المتوقع'),
          ),
          _numberField(
            _unitVersion,
            _copy(isArabic, 'Expected unit version', 'إصدار الوحدة المتوقع'),
          ),
          TextField(
            controller: _orderStatus,
            decoration: InputDecoration(
              labelText: _copy(
                isArabic,
                'Expected aggregate order status',
                'حالة الطلب الإجمالية المتوقعة',
              ),
              helperText: _copy(
                isArabic,
                'Use the status shown by the trusted order detail.',
                'استخدم الحالة الظاهرة في تفاصيل الطلب الموثوقة.',
              ),
            ),
            textInputAction: TextInputAction.done,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _submittingOffer ? null : _submitOffer,
            icon: _submittingOffer
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_outlined),
            label: Text(_copy(isArabic, 'Offer unit', 'إرسال العرض')),
          ),
        ],
      ),
    ),
  );

  Widget _settingsCard(bool isArabic) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _copy(isArabic, 'Offer timeout setting', 'إعداد مهلة العرض'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (_loadingSettings) const LinearProgressIndicator(),
          if (!_loadingSettings && _settings == null)
            Text(
              _copy(
                isArabic,
                'Could not load the authorized timeout setting. Offers stay fail-closed.',
                'تعذر تحميل إعداد المهلة المصرّح به. إرسال العروض يبقى مقفولاً بأمان.',
              ),
            ),
          if (!_loadingSettings && _settings != null) ...[
            Text(
              _settings!.timeoutSeconds == null
                  ? _copy(
                      isArabic,
                      'Disabled. No offer will be created until an administrator configures a positive timeout.',
                      'معطّلة. ما بينعمل أي عرض قبل ما يضبط مسؤول مهلة موجبة.',
                    )
                  : _copy(
                      isArabic,
                      'Configured timeout: ${_settings!.timeoutSeconds} seconds.',
                      'المهلة المضبوطة: ${_settings!.timeoutSeconds} ثانية.',
                    ),
            ),
            if (widget.canEditSettings) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _timeoutSeconds,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: _copy(
                    isArabic,
                    'Timeout in seconds (blank disables)',
                    'المهلة بالثواني (فارغ لتعطيلها)',
                  ),
                  helperText: _copy(
                    isArabic,
                    'This is an administrator-chosen policy; no default is imposed.',
                    'هذه سياسة يحددها المسؤول؛ ما في قيمة افتراضية مفروضة.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _savingSettings ? null : _saveSettings,
                child: Text(
                  _savingSettings
                      ? _copy(isArabic, 'Saving…', 'عم ينحفظ…')
                      : _copy(
                          isArabic,
                          'Save timeout setting',
                          'حفظ إعداد المهلة',
                        ),
                ),
              ),
            ],
          ],
        ],
      ),
    ),
  );

  Widget _myOffers(bool isArabic) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _copy(
                    isArabic,
                    'Offers for this session',
                    'العروض المرسلة لهذه الجلسة',
                  ),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: _copy(isArabic, 'Refresh offers', 'تحديث العروض'),
                onPressed: _loadingOffers ? null : _loadOffers,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (_loadingOffers) const LinearProgressIndicator(),
          if (!_loadingOffers && _offers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                _copy(
                  isArabic,
                  'No current offers were returned for this session.',
                  'ما في عروض حالية رجعت لهذه الجلسة.',
                ),
              ),
            ),
          for (final offer in _offers) _offerTile(offer, isArabic),
        ],
      ),
    ),
  );

  Widget _offerTile(DeliveryAssignmentOffer offer, bool isArabic) {
    final expiresAt = offer.expiresAtUtc;
    final expired =
        expiresAt != null && !expiresAt.isAfter(DateTime.now().toUtc());
    final canRespond = expiresAt != null && !expired;
    return Card(
      key: ValueKey('delivery-offer-${offer.offerReference}'),
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _copy(
                isArabic,
                'Order ${offer.orderId} · Unit ${offer.unitNumber}',
                'الطلب ${offer.orderId} · الوحدة ${offer.unitNumber}',
              ),
            ),
            const SizedBox(height: 4),
            Text(
              expiresAt == null
                  ? _copy(
                      isArabic,
                      'Blocked: no configured offer deadline is available.',
                      'موقوف: ما في مهلة عرض مضبوطة متاحة.',
                    )
                  : expired
                  ? _copy(
                      isArabic,
                      'Offer deadline passed; refresh for current state.',
                      'انتهت مهلة العرض؛ حدّث لمعرفة الحالة الحالية.',
                    )
                  : _copy(
                      isArabic,
                      'Offer expires ${expiresAt.toLocal()}.',
                      'تنتهي مهلة العرض ${expiresAt.toLocal()}.',
                    ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: canRespond
                      ? () => _respond(offer, accept: false)
                      : null,
                  child: Text(_copy(isArabic, 'Reject', 'رفض')),
                ),
                FilledButton(
                  onPressed: canRespond
                      ? () => _respond(offer, accept: true)
                      : null,
                  child: Text(_copy(isArabic, 'Accept', 'قبول')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _numberField(TextEditingController controller, String label) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: label),
        ),
      );

  Future<void> _submitOffer() async {
    final orderId = int.tryParse(_orderId.text.trim());
    final unitId = int.tryParse(_unitId.text.trim());
    final targetId = int.tryParse(_targetAccountId.text.trim());
    final orderVersion = int.tryParse(_orderVersion.text.trim());
    final unitVersion = int.tryParse(_unitVersion.text.trim());
    final orderStatus = _orderStatus.text.trim();
    if (orderId == null ||
        orderId <= 0 ||
        unitId == null ||
        unitId <= 0 ||
        targetId == null ||
        targetId <= 0 ||
        orderVersion == null ||
        orderVersion < 0 ||
        unitVersion == null ||
        unitVersion < 0 ||
        orderStatus.isEmpty) {
      _showMessage(
        'Enter valid IDs, versions, and expected order status.',
        'أدخل معرّفات وإصدارات وحالة طلب صالحة.',
      );
      return;
    }
    setState(() {
      _submittingOffer = true;
      _message = null;
    });
    try {
      final fingerprint = [
        orderId,
        unitId,
        targetId,
        orderVersion,
        unitVersion,
        orderStatus,
      ].join(':');
      if (_pendingRequestFingerprint != fingerprint) {
        _pendingIdempotencyKey = null;
        _pendingOperationReference = null;
      }
      _pendingRequestFingerprint = fingerprint;
      _pendingIdempotencyKey ??= _newKey('offer');
      _pendingOperationReference ??= _newKey('reference');
      final offer = await widget.service.offerUnit(
        orderId: orderId,
        deliveryUnitId: unitId,
        targetAccountId: targetId,
        expectedOrderVersion: orderVersion,
        expectedUnitVersion: unitVersion,
        expectedOrderStatus: orderStatus,
        expectedUnitStatus: 'available',
        idempotencyKey: _pendingIdempotencyKey!,
        operationReference: _pendingOperationReference!,
      );
      if (!mounted) return;
      setState(() {
        _pendingIdempotencyKey = null;
        _pendingOperationReference = null;
        _pendingRequestFingerprint = null;
        _submittingOffer = false;
        _setBilingualMessage(
          offer.unitStatus == 'offered'
              ? 'Offer recorded. The selected courier must accept it.'
              : 'The API returned an unexpected offer state.',
          offer.unitStatus == 'offered'
              ? 'تسجّل العرض. الدلفري المختار لازم يقبله.'
              : 'رجّع الـAPI حالة عرض غير متوقعة.',
          success: offer.unitStatus == 'offered',
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submittingOffer = false;
        _setBilingualMessage(
          _errorText(error, isArabic: false),
          _errorText(error, isArabic: true),
        );
      });
    }
  }

  Future<void> _loadOffers() async {
    if (!widget.canReviewOffers || _loadingOffers) return;
    setState(() {
      _loadingOffers = true;
      _message = null;
    });
    try {
      final offers = await widget.service.listMyOffers();
      if (!mounted) return;
      setState(() {
        _offers = offers;
        _loadingOffers = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _offers = const [];
        _loadingOffers = false;
        _setBilingualMessage(
          _errorText(error, isArabic: false),
          _errorText(error, isArabic: true),
        );
      });
    }
  }

  Future<void> _loadSettings() async {
    if (!widget.canViewSettings || _loadingSettings) return;
    setState(() {
      _loadingSettings = true;
      _message = null;
    });
    try {
      final settings = await widget.service.readSettings();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _timeoutSeconds.text = settings.timeoutSeconds?.toString() ?? '';
        _loadingSettings = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _settings = null;
        _loadingSettings = false;
        _setBilingualMessage(
          _errorText(error, isArabic: false),
          _errorText(error, isArabic: true),
        );
      });
    }
  }

  Future<void> _saveSettings() async {
    final current = _settings;
    if (!widget.canEditSettings || current == null || _savingSettings) return;
    final raw = _timeoutSeconds.text.trim();
    final timeoutSeconds = raw.isEmpty ? null : int.tryParse(raw);
    if (raw.isNotEmpty && (timeoutSeconds == null || timeoutSeconds <= 0)) {
      _showMessage(
        'Enter a positive timeout in seconds or leave it blank to disable offers.',
        'أدخل مهلة موجبة بالثواني أو اتركها فارغة لتعطيل العروض.',
      );
      return;
    }
    setState(() {
      _savingSettings = true;
      _message = null;
    });
    try {
      final saved = await widget.service.saveSettings(
        expectedRevision: current.revision,
        timeoutSeconds: timeoutSeconds,
      );
      if (!mounted) return;
      setState(() {
        _settings = saved;
        _timeoutSeconds.text = saved.timeoutSeconds?.toString() ?? '';
        _savingSettings = false;
        _setBilingualMessage(
          'Timeout setting saved at revision ${saved.revision}.',
          'تم حفظ إعداد المهلة بالإصدار ${saved.revision}.',
          success: true,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savingSettings = false;
        _setBilingualMessage(
          _errorText(error, isArabic: false),
          _errorText(error, isArabic: true),
        );
      });
    }
  }

  Future<void> _respond(
    DeliveryAssignmentOffer offer, {
    required bool accept,
  }) async {
    final action = accept ? 'accept' : 'reject';
    final key = _responseKeys.putIfAbsent(
      '${offer.offerReference}:$action:${offer.orderVersion}:${offer.unitVersion}',
      () => _newKey(action),
    );
    setState(() {
      _message = null;
    });
    try {
      final transition = accept
          ? await widget.service.acceptOffer(offer, idempotencyKey: key)
          : await widget.service.rejectOffer(offer, idempotencyKey: key);
      if (!mounted) return;
      _responseKeys.remove(
        '${offer.offerReference}:$action:${offer.orderVersion}:${offer.unitVersion}',
      );
      _showMessage(
        accept
            ? 'Offer accepted. Unit state: ${transition.unitStatus}.'
            : 'Offer rejected. Unit state: ${transition.unitStatus}.',
        accept
            ? 'تم قبول العرض. حالة الوحدة: ${transition.unitStatus}.'
            : 'تم رفض العرض. حالة الوحدة: ${transition.unitStatus}.',
        success: true,
      );
      if (accept) widget.onOfferAccepted?.call(offer);
      await _loadOffers();
    } catch (error) {
      if (!mounted) return;
      _showMessage(
        _errorText(error, isArabic: false),
        _errorText(error, isArabic: true),
      );
    }
  }

  String _newKey(String prefix) {
    final suffix = List.generate(
      24,
      (_) => _random.nextInt(16).toRadixString(16),
    ).join();
    return 'delivery-$prefix-$suffix';
  }

  void _showMessage(String english, String arabic, {bool success = false}) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    setState(() => _setMessage(isArabic ? arabic : english, success: success));
  }

  void _setMessage(String message, {bool success = false}) {
    _message = message;
    _messageSuccess = success;
  }

  void _setBilingualMessage(
    String english,
    String arabic, {
    bool success = false,
  }) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    _setMessage(isArabic ? arabic : english, success: success);
  }

  String _copy(bool isArabic, String english, String arabic) =>
      isArabic ? arabic : english;

  String _errorText(Object error, {required bool isArabic}) {
    if (error is ApiClientException) {
      final message = switch (error.code) {
        'forbidden' => _copy(
          isArabic,
          'This session lacks the required scope.',
          'الجلسة ما عندها النطاق المطلوب.',
        ),
        'courier_ineligible' ||
        'eligibility_unavailable' ||
        'eligibility_provider_unavailable' => _copy(
          isArabic,
          'The API could not verify an eligible delivery account; no offer was recorded.',
          'ما قدر الـAPI يتحقق من أهلية حساب الدلفري؛ ما تسجّل أي عرض.',
        ),
        'offer_timeout_not_configured' => _copy(
          isArabic,
          'Offer timeout policy is not configured; no offer was recorded.',
          'سياسة مهلة العرض غير مضبوطة؛ ما تسجّل أي عرض.',
        ),
        'state_changed' || 'offer_expired' => _copy(
          isArabic,
          'The offer or order state changed. Refresh before trying again.',
          'تغيّرت حالة العرض أو الطلب. حدّث قبل المحاولة.',
        ),
        _ => _copy(
          isArabic,
          'The API rejected the operation (${error.code}).',
          'رفض الـAPI العملية (${error.code}).',
        ),
      };
      return message;
    }
    if (error is SessionRequiredException) {
      return _copy(
        isArabic,
        'A valid employee session is required.',
        'بدها جلسة موظف صالحة.',
      );
    }
    return _copy(
      isArabic,
      'Could not complete the request. Refresh and retry.',
      'تعذّر إكمال الطلب. حدّث وأعد المحاولة.',
    );
  }
}

final class _Notice extends StatelessWidget {
  const _Notice({required this.message, required this.success, this.onDismiss});

  final String message;
  final bool success;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) => MaterialBanner(
    content: Text(message),
    leading: Icon(success ? Icons.check_circle_outline : Icons.info_outline),
    actions: [
      TextButton(
        onPressed: onDismiss ?? () {},
        child: Text(
          Localizations.localeOf(context).languageCode == 'ar'
              ? 'إغلاق'
              : 'Dismiss',
        ),
      ),
    ],
  );
}
