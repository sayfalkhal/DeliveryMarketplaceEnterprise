import 'dart:convert';

enum LoyaltyEventKind { earn, redeem, refund }

class LoyaltyAuthorizationException implements Exception {
  const LoyaltyAuthorizationException();
}

class LoyaltyValidationException implements Exception {
  const LoyaltyValidationException(this.field);

  final String field;
}

class LoyaltyProgramConflictException implements Exception {
  const LoyaltyProgramConflictException();
}

class LoyaltyProgramNotFoundException implements Exception {
  const LoyaltyProgramNotFoundException();
}

class LoyaltyCustomerNotFoundException implements Exception {
  const LoyaltyCustomerNotFoundException();
}

class LoyaltyEventConflictException implements Exception {
  const LoyaltyEventConflictException();
}

class LoyaltyProgramInactiveException implements Exception {
  const LoyaltyProgramInactiveException();
}

class LoyaltyInsufficientBalanceException implements Exception {
  const LoyaltyInsufficientBalanceException();
}

class LoyaltyBalanceOverflowException implements Exception {
  const LoyaltyBalanceOverflowException();
}

final class LoyaltyProgramTerms {
  const LoyaltyProgramTerms({required this.configuration});

  final Map<String, Object?> configuration;
}

final class LoyaltyProgramVersion {
  const LoyaltyProgramVersion({
    required this.programVersionId,
    required this.versionNumber,
    required this.configuration,
    required this.enabled,
    required this.createdByAccountId,
    required this.createdAtUtc,
  });

  final int programVersionId;
  final int versionNumber;
  final Map<String, Object?> configuration;
  final bool enabled;
  final int createdByAccountId;
  final DateTime createdAtUtc;

  factory LoyaltyProgramVersion.fromRow(List<Object?> row) {
    final rawConfiguration = row[2];
    final decoded = rawConfiguration is String
        ? jsonDecode(rawConfiguration)
        : rawConfiguration;
    return LoyaltyProgramVersion(
      programVersionId: row[0] as int,
      versionNumber: row[1] as int,
      configuration: _freezeMap(Map<String, Object?>.from(decoded as Map)),
      enabled: row[3] as bool,
      createdByAccountId: row[4] as int,
      createdAtUtc: (row[5] as DateTime).toUtc(),
    );
  }

  Map<String, Object?> toJson() => {
    'programVersionId': programVersionId,
    'versionNumber': versionNumber,
    'configuration': configuration,
    'enabled': enabled,
    'createdByAccountId': createdByAccountId,
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
  };
}

Map<String, Object?> _freezeMap(Map<String, Object?> value) =>
    Map<String, Object?>.unmodifiable({
      for (final entry in value.entries)
        entry.key: _freezeJsonValue(entry.value),
    });

Object? _freezeJsonValue(Object? value) {
  if (value is Map) {
    return _freezeMap(Map<String, Object?>.from(value));
  }
  if (value is List) {
    return List<Object?>.unmodifiable(value.map(_freezeJsonValue));
  }
  return value;
}

final class LoyaltyBalance {
  const LoyaltyBalance({required this.customerAccountId, required this.points});

  final int customerAccountId;
  final BigInt points;

  Map<String, Object?> toJson() => {
    'customerAccountId': customerAccountId,
    'points': points.toString(),
  };
}

final class LoyaltyLedgerEntry {
  const LoyaltyLedgerEntry({
    required this.loyaltyEntryId,
    required this.customerAccountId,
    required this.programVersionId,
    required this.sourceKey,
    required this.sourceReference,
    required this.kind,
    required this.pointsDelta,
    required this.balanceAfter,
    required this.occurredAtUtc,
    required this.createdAtUtc,
  });

  final int loyaltyEntryId;
  final int customerAccountId;
  final int programVersionId;
  final String sourceKey;
  final String sourceReference;
  final LoyaltyEventKind kind;
  final BigInt pointsDelta;
  final BigInt balanceAfter;
  final DateTime occurredAtUtc;
  final DateTime createdAtUtc;

  factory LoyaltyLedgerEntry.fromRow(List<Object?> row) => LoyaltyLedgerEntry(
    loyaltyEntryId: row[0] as int,
    customerAccountId: row[1] as int,
    programVersionId: row[2] as int,
    sourceKey: row[3] as String,
    sourceReference: row[4] as String,
    kind: LoyaltyEventKind.values.byName(row[5] as String),
    pointsDelta: BigInt.parse(row[6] as String),
    balanceAfter: BigInt.parse(row[7] as String),
    occurredAtUtc: (row[8] as DateTime).toUtc(),
    createdAtUtc: (row[9] as DateTime).toUtc(),
  );

  Map<String, Object?> toJson() => {
    'loyaltyEntryId': loyaltyEntryId,
    'customerAccountId': customerAccountId,
    'programVersionId': programVersionId,
    'sourceKey': sourceKey,
    'sourceReference': sourceReference,
    'kind': kind.name,
    'pointsDelta': pointsDelta.toString(),
    'balanceAfter': balanceAfter.toString(),
    'occurredAtUtc': occurredAtUtc.toUtc().toIso8601String(),
    'createdAtUtc': createdAtUtc.toUtc().toIso8601String(),
  };
}
