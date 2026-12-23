import 'dart:convert';

import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_models.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_repository.dart';
import 'package:postgres/postgres.dart';

export 'loyalty_models.dart';

final class LoyaltyService {
  LoyaltyService({
    required LoyaltyRepository repository,
    required AuthorizationService authorization,
    required AuditEventStore auditEvents,
  }) : _repository = repository,
       _authorization = authorization,
       _auditEvents = auditEvents;

  static const programScreenKey = 'admin.loyalty.programs';

  final LoyaltyRepository _repository;
  final AuthorizationService _authorization;
  final AuditEventStore _auditEvents;

  Future<List<LoyaltyProgramVersion>> listPrograms(int actorAccountId) async {
    await _requireProgramAction(actorAccountId, AuthorizationAction.view);
    return _repository.listProgramVersions();
  }

  Future<LoyaltyProgramVersion> createProgram(
    int actorAccountId,
    LoyaltyProgramTerms terms,
  ) async {
    await _requireProgramAction(actorAccountId, AuthorizationAction.add);
    final configuration = _normalizeConfiguration(terms.configuration);
    return _repository.transaction((transaction) async {
      final version = await _repository.createProgramVersion(
        transaction: transaction,
        actorAccountId: actorAccountId,
        configuration: configuration,
      );
      await _auditEvents.appendInTransaction(
        transaction,
        actorAccountId: actorAccountId,
        operationKey: 'admin.loyalty.programs.create',
        resultKey: 'success',
      );
      return version;
    });
  }

  Future<LoyaltyProgramVersion> getProgram(
    int actorAccountId,
    int programVersionId,
  ) async {
    await _requireProgramAction(actorAccountId, AuthorizationAction.view);
    if (programVersionId <= 0) {
      throw const LoyaltyValidationException('programVersionId');
    }
    final version = await _repository.findProgramVersion(programVersionId);
    if (version == null) throw const LoyaltyProgramNotFoundException();
    return version;
  }

  Future<LoyaltyProgramVersion> setEnabled(
    int actorAccountId,
    int programVersionId,
    bool enabled,
  ) async {
    await _requireProgramAction(
      actorAccountId,
      enabled ? AuthorizationAction.approve : AuthorizationAction.edit,
    );
    if (programVersionId <= 0) {
      throw const LoyaltyValidationException('programVersionId');
    }
    return _repository.transaction((transaction) async {
      final current = await _repository.findProgramVersion(
        programVersionId,
        session: transaction,
        forUpdate: true,
      );
      if (current == null) throw const LoyaltyProgramNotFoundException();
      if (current.enabled == enabled) return current;
      try {
        final updated = await _repository.setProgramVersionEnabled(
          transaction: transaction,
          programVersionId: programVersionId,
          enabled: enabled,
        );
        if (updated == null) throw const LoyaltyProgramNotFoundException();
        await _auditEvents.appendInTransaction(
          transaction,
          actorAccountId: actorAccountId,
          operationKey: 'admin.loyalty.programs.setEnabled',
          resultKey: enabled ? 'approved' : 'success',
        );
        return updated;
      } on Object catch (error) {
        if (error is LoyaltyProgramConflictException) rethrow;
        if (_isUniqueViolation(error)) {
          throw const LoyaltyProgramConflictException();
        }
        rethrow;
      }
    });
  }

  Future<LoyaltyBalance> getOwnBalance(int customerAccountId) async {
    _validateAccountId(customerAccountId);
    final points = await _repository.balanceForCustomer(customerAccountId);
    return LoyaltyBalance(customerAccountId: customerAccountId, points: points);
  }

  Future<List<LoyaltyLedgerEntry>> listOwnEntries(
    int customerAccountId, {
    int limit = 50,
    int? beforeEntryId,
  }) async {
    _validateAccountId(customerAccountId);
    if (limit < 1 || limit > 100) {
      throw const LoyaltyValidationException('limit');
    }
    if (beforeEntryId != null && beforeEntryId <= 0) {
      throw const LoyaltyValidationException('beforeEntryId');
    }
    return _repository.listEntries(
      customerAccountId: customerAccountId,
      limit: limit,
      beforeEntryId: beforeEntryId,
    );
  }

  /// Internal bridge for trusted order, promotion, or support events.
  /// There is deliberately no customer-facing write route for this method.
  Future<LoyaltyLedgerEntry> applyTrustedEvent({
    required int customerAccountId,
    required int programVersionId,
    required String sourceKey,
    required String sourceReference,
    required LoyaltyEventKind kind,
    required BigInt pointsDelta,
    required DateTime occurredAtUtc,
  }) async {
    _validateAccountId(customerAccountId);
    if (programVersionId <= 0) {
      throw const LoyaltyValidationException('programVersionId');
    }
    final normalizedSourceKey = sourceKey.trim();
    final normalizedReference = sourceReference.trim();
    if (normalizedSourceKey.isEmpty || normalizedSourceKey.runes.length > 128) {
      throw const LoyaltyValidationException('sourceKey');
    }
    if (normalizedReference.isEmpty || normalizedReference.runes.length > 256) {
      throw const LoyaltyValidationException('sourceReference');
    }
    if (!occurredAtUtc.isUtc) {
      throw const LoyaltyValidationException('occurredAtUtc');
    }
    _validateDelta(kind, pointsDelta);

    return _repository.transaction((transaction) async {
      final recorded = await _repository.applyTrustedEvent(
        transaction: transaction,
        customerAccountId: customerAccountId,
        programVersionId: programVersionId,
        sourceKey: normalizedSourceKey,
        sourceReference: normalizedReference,
        kind: kind,
        pointsDelta: pointsDelta,
        occurredAtUtc: occurredAtUtc,
      );
      if (recorded.created) {
        await _auditEvents.appendInTransaction(
          transaction,
          subjectAccountId: customerAccountId,
          operationKey: 'loyalty.trusted_event.apply',
          resultKey: 'success',
        );
      }
      return recorded.entry;
    });
  }

  Future<void> _requireProgramAction(
    int actorAccountId,
    AuthorizationAction action,
  ) async {
    if (actorAccountId <= 0 ||
        !await _authorization.allowsAction(
          accountId: actorAccountId,
          screenKey: programScreenKey,
          action: action,
        )) {
      throw const LoyaltyAuthorizationException();
    }
  }

  void _validateAccountId(int accountId) {
    if (accountId <= 0) throw const LoyaltyValidationException('accountId');
  }

  void _validateDelta(LoyaltyEventKind kind, BigInt delta) {
    if (delta == BigInt.zero ||
        delta < _minSignedBigInt ||
        delta > _maxSignedBigInt ||
        ((kind == LoyaltyEventKind.earn || kind == LoyaltyEventKind.refund) &&
            delta <= BigInt.zero) ||
        (kind == LoyaltyEventKind.redeem && delta >= BigInt.zero)) {
      throw const LoyaltyValidationException('pointsDelta');
    }
  }

  Map<String, Object?> _normalizeConfiguration(
    Map<String, Object?> configuration,
  ) {
    late final Object? decoded;
    try {
      decoded = jsonDecode(jsonEncode(configuration));
    } on Object {
      throw const LoyaltyValidationException('configuration');
    }
    if (decoded is! Map) {
      throw const LoyaltyValidationException('configuration');
    }
    _validateConfigurationValue(decoded);
    return Map<String, Object?>.unmodifiable(
      Map<String, Object?>.from(decoded),
    );
  }

  void _validateConfigurationValue(Object? value) {
    if (value is double) {
      throw const LoyaltyValidationException('configuration');
    }
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key;
        if (key is! String || _looksSecret(key)) {
          throw const LoyaltyValidationException('configuration');
        }
        _validateConfigurationValue(entry.value);
      }
      return;
    }
    if (value is List) {
      for (final item in value) {
        _validateConfigurationValue(item);
      }
      return;
    }
    if (value == null || value is String || value is bool || value is int) {
      return;
    }
    throw const LoyaltyValidationException('configuration');
  }

  bool _looksSecret(String key) {
    final normalized = key.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
    return normalized.contains('password') ||
        normalized.contains('secret') ||
        normalized.contains('token') ||
        normalized.contains('privatekey') ||
        normalized.contains('accesskey') ||
        normalized.contains('credential');
  }

  bool _isUniqueViolation(Object error) =>
      error is ServerException && error.code == '23505';

  static final _minSignedBigInt = BigInt.parse('-9223372036854775808');
  static final _maxSignedBigInt = BigInt.parse('9223372036854775807');
}
