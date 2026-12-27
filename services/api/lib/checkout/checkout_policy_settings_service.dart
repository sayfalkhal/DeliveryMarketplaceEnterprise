import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';

import 'checkout_policy_settings.dart';
import 'checkout_policy_settings_repository.dart';

final class CheckoutPolicySettingsService
    implements CheckoutPolicySettingsReader {
  CheckoutPolicySettingsService({
    required CheckoutPolicySettingsRepository repository,
    required AuthorizationService authorization,
  }) : _repository = repository,
       _authorization = authorization;

  static const screenKey = CheckoutPolicySettings.screenKey;
  static const resourceKey = CheckoutPolicySettings.resourceKey;
  static const recordKey = CheckoutPolicySettings.recordKey;
  static const listAuditKey = 'admin.checkout.settings.list';
  static const updateAuditKey = 'admin.checkout.settings.update';

  final CheckoutPolicySettingsRepository _repository;
  final AuthorizationService _authorization;

  Future<CheckoutPolicySettings> list({required int actorAccountId}) async {
    await _requireScopedAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.view,
      operationKey: listAuditKey,
    );
    try {
      final settings = await _repository.read();
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: listAuditKey,
        resultKey: 'success',
      );
      return settings;
    } catch (_) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: listAuditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
  }

  /// Customer-facing options are a read-only view. A missing row is returned
  /// as a disabled configuration by the repository/model; a corrupt or
  /// unavailable database value is allowed to fail the request.
  @override
  Future<CustomerCheckoutPolicyOptions> readCustomerOptions() async {
    final settings = await _repository.read();
    return CustomerCheckoutPolicyOptions(
      settingsRevision: settings.revision,
      paymentMethods: settings.cashOnDeliveryCurrencies.isEmpty
          ? const []
          : const ['cash_on_delivery'],
      paymentCurrencies: settings.cashOnDeliveryCurrencies,
      deliveryTimingModes: [
        if (settings.immediateEnabled) 'immediate',
        if (settings.effectiveScheduledEnabled) 'scheduled',
      ],
      deliverySchedule: {
        'timezone': settings.timezone,
        'windows': settings.effectiveScheduledEnabled
            ? [for (final window in settings.windows) window.toJson()]
            : <Map<String, Object?>>[],
        'minimumLeadMinutes': settings.effectiveScheduledEnabled
            ? settings.minimumLeadMinutes
            : null,
        'maximumBookingDays': settings.effectiveScheduledEnabled
            ? settings.maximumBookingDays
            : null,
      },
      // The admin selection is persisted for T058, but pending pricing must
      // remain unavailable to customers until its full workflow is live.
      customItemPricingPolicy:
          CheckoutCustomItemPricingPolicy.block_confirmation,
    );
  }

  Future<CheckoutPolicySettings> update({
    required int actorAccountId,
    required int expectedRevision,
    required CheckoutPolicySettings settings,
  }) async {
    await _requireScopedAction(
      actorAccountId: actorAccountId,
      action: AuthorizationAction.edit,
      operationKey: updateAuditKey,
    );
    if (expectedRevision < 0 || !_valid(settings)) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: updateAuditKey,
        resultKey: 'failure',
      );
      throw const CheckoutPolicySettingsValidationException();
    }
    CheckoutPolicySettings? updated;
    late ({bool authorized, CheckoutPolicySettings? settings}) updateResult;
    try {
      updateResult = await _repository.updateAuthorized(
        actorAccountId: actorAccountId,
        screenKey: screenKey,
        actionKey: AuthorizationAction.edit.name,
        resourceKey: resourceKey,
        recordKey: recordKey,
        expectedRevision: expectedRevision,
        settings: settings,
      );
    } catch (_) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: updateAuditKey,
        resultKey: 'failure',
      );
      rethrow;
    }
    if (!updateResult.authorized) {
      throw const CheckoutPolicySettingsAuthorizationException();
    }
    updated = updateResult.settings;
    if (updated == null) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: updateAuditKey,
        resultKey: 'failure',
      );
      throw const CheckoutPolicySettingsConflictException();
    }
    return updated;
  }

  Future<void> _requireScopedAction({
    required int actorAccountId,
    required AuthorizationAction action,
    required String operationKey,
  }) async {
    if (actorAccountId <= 0) {
      throw const CheckoutPolicySettingsAuthorizationException();
    }
    final allowed = await _authorization.allowsRecordAction(
      accountId: actorAccountId,
      screenKey: screenKey,
      action: action,
      resourceKey: resourceKey,
      recordKey: recordKey,
    );
    if (!allowed) {
      await _repository.appendAudit(
        actorAccountId: actorAccountId,
        operationKey: operationKey,
        resultKey: 'denied',
      );
      throw const CheckoutPolicySettingsAuthorizationException();
    }
  }

  static bool _valid(CheckoutPolicySettings settings) {
    if (CheckoutPolicySettings.fromJson(
              settings.toJson(includeRevision: false),
              revision: settings.revision,
            ) ==
            null ||
        settings.revision < 0 ||
        settings.timezone != CheckoutPolicySettings.timezoneKey ||
        settings.cashOnDeliveryCurrencies.toSet().length !=
            settings.cashOnDeliveryCurrencies.length ||
        settings.cashOnDeliveryCurrencies.any(
          (currency) => currency != 'USD' && currency != 'LBP',
        )) {
      return false;
    }
    if (settings.scheduledEnabled && !settings.scheduledConfigurationComplete) {
      return false;
    }
    return true;
  }
}

final class CheckoutPolicySettingsAuthorizationException implements Exception {
  const CheckoutPolicySettingsAuthorizationException();
}

final class CheckoutPolicySettingsConflictException implements Exception {
  const CheckoutPolicySettingsConflictException();
}

final class CheckoutPolicySettingsValidationException implements Exception {
  const CheckoutPolicySettingsValidationException();
}
