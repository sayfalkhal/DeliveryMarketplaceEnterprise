import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class DeliveryUnitSplitSettings {
  const DeliveryUnitSplitSettings({
    required this.enabled,
    required this.revision,
  });

  final bool enabled;
  final int revision;

  factory DeliveryUnitSplitSettings.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'settings'}).isNotEmpty ||
        value['settings'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final settings = value['settings'] as Map<String, dynamic>;
    if (settings.keys.toSet().difference(const {
          'enabled',
          'revision',
        }).isNotEmpty ||
        settings['enabled'] is! bool ||
        settings['revision'] is! int ||
        (settings['revision'] as int) < 0) {
      throw const ApiProtocolException();
    }
    return DeliveryUnitSplitSettings(
      enabled: settings['enabled'] as bool,
      revision: settings['revision'] as int,
    );
  }
}

final class DeliveryUnitSplitLine {
  const DeliveryUnitSplitLine({
    required this.lineId,
    required this.quantity,
    required this.storeId,
    required this.storeNameAr,
    required this.storeNameEn,
    required this.branchId,
    required this.itemNameAr,
    required this.itemNameEn,
  });

  final String lineId;
  final int quantity;
  final int? storeId;
  final String? storeNameAr;
  final String? storeNameEn;
  final int? branchId;
  final String? itemNameAr;
  final String? itemNameEn;

  factory DeliveryUnitSplitLine.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'lineId',
          'quantity',
          'storeId',
          'storeNameAr',
          'storeNameEn',
          'branchId',
          'itemNameAr',
          'itemNameEn',
        }).isNotEmpty ||
        value['lineId'] is! String ||
        !RegExp(r'^(catalog|custom):[1-9]\d*$')
            .hasMatch(value['lineId'] as String) ||
        value['quantity'] is! int ||
        (value['quantity'] as int) <= 0 ||
        (value['storeId'] != null &&
            (value['storeId'] is! int || (value['storeId'] as int) <= 0)) ||
        (value['storeNameAr'] != null && value['storeNameAr'] is! String) ||
        (value['storeNameEn'] != null && value['storeNameEn'] is! String) ||
        (value['branchId'] != null &&
            (value['branchId'] is! int || (value['branchId'] as int) <= 0)) ||
        (value['itemNameAr'] != null && value['itemNameAr'] is! String) ||
        (value['itemNameEn'] != null && value['itemNameEn'] is! String)) {
      throw const ApiProtocolException();
    }
    return DeliveryUnitSplitLine(
      lineId: value['lineId'] as String,
      quantity: value['quantity'] as int,
      storeId: value['storeId'] as int?,
      storeNameAr: value['storeNameAr'] as String?,
      storeNameEn: value['storeNameEn'] as String?,
      branchId: value['branchId'] as int?,
      itemNameAr: value['itemNameAr'] as String?,
      itemNameEn: value['itemNameEn'] as String?,
    );
  }
}

final class DeliveryUnitSplitPreview {
  const DeliveryUnitSplitPreview({
    required this.orderId,
    required this.orderVersion,
    required this.settingsRevision,
    required this.enabled,
    required this.sourceDeliveryUnitId,
    required this.sourceUnitVersion,
    required this.lines,
  });

  final int orderId;
  final int orderVersion;
  final int settingsRevision;
  final bool enabled;
  final int sourceDeliveryUnitId;
  final int sourceUnitVersion;
  final List<DeliveryUnitSplitLine> lines;

  factory DeliveryUnitSplitPreview.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'preview'}).isNotEmpty ||
        value['preview'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final preview = value['preview'] as Map<String, dynamic>;
    if (preview.keys.toSet().difference(const {
          'orderId',
          'orderVersion',
          'settingsRevision',
          'enabled',
          'sourceDeliveryUnitId',
          'sourceUnitVersion',
          'lines',
        }).isNotEmpty ||
        preview['orderId'] is! int ||
        (preview['orderId'] as int) <= 0 ||
        preview['orderVersion'] is! int ||
        (preview['orderVersion'] as int) < 0 ||
        preview['settingsRevision'] is! int ||
        (preview['settingsRevision'] as int) < 0 ||
        preview['enabled'] is! bool ||
        preview['sourceDeliveryUnitId'] is! int ||
        (preview['sourceDeliveryUnitId'] as int) <= 0 ||
        preview['sourceUnitVersion'] is! int ||
        (preview['sourceUnitVersion'] as int) < 0 ||
        preview['lines'] is! List) {
      throw const ApiProtocolException();
    }
    final lines = (preview['lines'] as List)
        .map(DeliveryUnitSplitLine.fromJson)
        .toList(growable: false);
    if (lines.isEmpty ||
        lines.map((line) => line.lineId).toSet().length != lines.length) {
      throw const ApiProtocolException();
    }
    return DeliveryUnitSplitPreview(
      orderId: preview['orderId'] as int,
      orderVersion: preview['orderVersion'] as int,
      settingsRevision: preview['settingsRevision'] as int,
      enabled: preview['enabled'] as bool,
      sourceDeliveryUnitId: preview['sourceDeliveryUnitId'] as int,
      sourceUnitVersion: preview['sourceUnitVersion'] as int,
      lines: List.unmodifiable(lines),
    );
  }
}

final class DeliveryUnitSplitAllocation {
  const DeliveryUnitSplitAllocation({
    required this.lineId,
    required this.quantity,
  });

  final String lineId;
  final int quantity;

  Map<String, Object?> toJson() => {'lineId': lineId, 'quantity': quantity};
}

final class DeliveryUnitSplitGroup {
  const DeliveryUnitSplitGroup({required this.lines});

  final List<DeliveryUnitSplitAllocation> lines;

  Map<String, Object?> toJson() => {
    'lines': lines.map((line) => line.toJson()).toList(growable: false),
  };
}

final class DeliveryUnitSplitAdminService {
  const DeliveryUnitSplitAdminService(this._apiClient);
  final ApiClient _apiClient;

  static const _settingsPath = '/api/admin/delivery-unit-split/settings';

  Future<DeliveryUnitSplitSettings> readSettings() async =>
      DeliveryUnitSplitSettings.fromResponse(
        await _apiClient.getJson(_settingsPath, authenticated: true),
      );

  Future<DeliveryUnitSplitSettings> saveSettings({
    required int expectedRevision,
    required bool enabled,
  }) async {
    if (expectedRevision < 0) throw ArgumentError.value(expectedRevision);
    return DeliveryUnitSplitSettings.fromResponse(
      await _apiClient.putJson(_settingsPath, {
        'expectedRevision': expectedRevision,
        'enabled': enabled,
      }, authenticated: true),
    );
  }

  Future<DeliveryUnitSplitPreview> readSplitPreview(int orderId) async {
    if (orderId <= 0) throw ArgumentError.value(orderId, 'orderId');
    return DeliveryUnitSplitPreview.fromResponse(
      await _apiClient.getJson(
        '/api/admin/orders/$orderId/split-preview',
        authenticated: true,
      ),
    );
  }

  Future<Map<String, dynamic>> splitOrder({
    required int orderId,
    required int expectedOrderVersion,
    required int expectedSettingsRevision,
    required int sourceDeliveryUnitId,
    required int expectedSourceUnitVersion,
    required String idempotencyKey,
    required List<DeliveryUnitSplitGroup> groups,
  }) {
    if (orderId <= 0 ||
        expectedOrderVersion < 0 ||
        expectedSettingsRevision < 0 ||
        sourceDeliveryUnitId <= 0 ||
        expectedSourceUnitVersion < 0 ||
        idempotencyKey.trim().isEmpty ||
        groups.length < 2 ||
        groups.any((group) => group.lines.isEmpty)) {
      throw ArgumentError('A complete explicit split plan is required.');
    }
    return _apiClient.postJson('/api/admin/orders/$orderId/split', {
      'expectedOrderVersion': expectedOrderVersion,
      'expectedSettingsRevision': expectedSettingsRevision,
      'sourceDeliveryUnitId': sourceDeliveryUnitId,
      'expectedSourceUnitVersion': expectedSourceUnitVersion,
      'idempotencyKey': idempotencyKey,
      'groups': groups.map((group) => group.toJson()).toList(),
    }, authenticated: true);
  }
}
