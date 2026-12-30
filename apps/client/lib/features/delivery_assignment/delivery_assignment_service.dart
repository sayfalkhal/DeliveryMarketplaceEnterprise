import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class DeliveryAssignmentSettings {
  const DeliveryAssignmentSettings({
    required this.revision,
    required this.timeoutSeconds,
  });

  final int revision;
  final int? timeoutSeconds;

  factory DeliveryAssignmentSettings.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'settings'}).isNotEmpty ||
        value['settings'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final settings = value['settings'] as Map<String, dynamic>;
    if (settings.keys.toSet().difference(const {
          'revision',
          'timeoutSeconds',
        }).isNotEmpty ||
        settings['revision'] is! int ||
        (settings['revision'] as int) < 0 ||
        (settings['timeoutSeconds'] != null &&
            (settings['timeoutSeconds'] is! int ||
                (settings['timeoutSeconds'] as int) <= 0))) {
      throw const ApiProtocolException();
    }
    return DeliveryAssignmentSettings(
      revision: settings['revision'] as int,
      timeoutSeconds: settings['timeoutSeconds'] as int?,
    );
  }
}

/// A delivery offer returned for the currently authenticated employee only.
/// The server remains responsible for role and exact resource-scope checks.
final class DeliveryAssignmentOffer {
  const DeliveryAssignmentOffer({
    required this.orderId,
    required this.deliveryUnitId,
    required this.unitNumber,
    required this.offerReference,
    required this.orderStatus,
    required this.unitStatus,
    required this.orderVersion,
    required this.unitVersion,
    required this.offeredAtUtc,
    this.expiresAtUtc,
  });

  final int orderId;
  final int deliveryUnitId;
  final int unitNumber;
  final String offerReference;
  final String orderStatus;
  final String unitStatus;
  final int orderVersion;
  final int unitVersion;
  final DateTime offeredAtUtc;
  final DateTime? expiresAtUtc;

  factory DeliveryAssignmentOffer.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'orderId',
          'deliveryUnitId',
          'unitNumber',
          'offerReference',
          'orderStatus',
          'unitStatus',
          'orderVersion',
          'unitVersion',
          'offeredAtUtc',
          'expiresAtUtc',
        }).isNotEmpty ||
        value['orderId'] is! int ||
        (value['orderId'] as int) <= 0 ||
        value['deliveryUnitId'] is! int ||
        (value['deliveryUnitId'] as int) <= 0 ||
        value['unitNumber'] is! int ||
        (value['unitNumber'] as int) <= 0 ||
        value['offerReference'] is! String ||
        (value['offerReference'] as String).trim().isEmpty ||
        value['orderStatus'] is! String ||
        value['unitStatus'] != 'offered' ||
        value['orderVersion'] is! int ||
        (value['orderVersion'] as int) < 0 ||
        value['unitVersion'] is! int ||
        (value['unitVersion'] as int) < 0 ||
        value['offeredAtUtc'] is! String ||
        (value['expiresAtUtc'] != null && value['expiresAtUtc'] is! String)) {
      throw const ApiProtocolException();
    }
    final offeredAt = DateTime.tryParse(value['offeredAtUtc'] as String);
    final expiresAt = value['expiresAtUtc'] == null
        ? null
        : DateTime.tryParse(value['expiresAtUtc'] as String);
    if (offeredAt == null ||
        !offeredAt.isUtc ||
        !(value['offeredAtUtc'] as String).endsWith('Z') ||
        (expiresAt != null &&
            (!expiresAt.isUtc ||
                !(value['expiresAtUtc'] as String).endsWith('Z') ||
                !expiresAt.isAfter(offeredAt)))) {
      throw const ApiProtocolException();
    }
    return DeliveryAssignmentOffer(
      orderId: value['orderId'] as int,
      deliveryUnitId: value['deliveryUnitId'] as int,
      unitNumber: value['unitNumber'] as int,
      offerReference: value['offerReference'] as String,
      orderStatus: value['orderStatus'] as String,
      unitStatus: 'offered',
      orderVersion: value['orderVersion'] as int,
      unitVersion: value['unitVersion'] as int,
      offeredAtUtc: offeredAt,
      expiresAtUtc: expiresAt,
    );
  }

  factory DeliveryAssignmentOffer.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'offer'}).isNotEmpty ||
        !value.containsKey('offer')) {
      throw const ApiProtocolException();
    }
    return DeliveryAssignmentOffer.fromJson(value['offer']);
  }
}

final class DeliveryAssignmentTransition {
  const DeliveryAssignmentTransition({
    required this.orderId,
    required this.deliveryUnitId,
    required this.unitStatus,
    required this.orderStatus,
    required this.unitVersion,
    required this.orderVersion,
    required this.eventId,
    required this.idempotentReplay,
  });

  final int orderId;
  final int deliveryUnitId;
  final String unitStatus;
  final String orderStatus;
  final int unitVersion;
  final int orderVersion;
  final int eventId;
  final bool idempotentReplay;

  factory DeliveryAssignmentTransition.fromResponse(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {'transition'}).isNotEmpty ||
        value['transition'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final transition = value['transition'] as Map<String, dynamic>;
    if (transition.keys.toSet().difference(const {
          'orderId',
          'deliveryUnitId',
          'unitStatus',
          'orderStatus',
          'unitVersion',
          'orderVersion',
          'eventId',
          'idempotentReplay',
        }).isNotEmpty ||
        transition['orderId'] is! int ||
        (transition['orderId'] as int) <= 0 ||
        transition['deliveryUnitId'] is! int ||
        (transition['deliveryUnitId'] as int) <= 0 ||
        transition['unitStatus'] is! String ||
        transition['orderStatus'] is! String ||
        transition['unitVersion'] is! int ||
        (transition['unitVersion'] as int) < 0 ||
        transition['orderVersion'] is! int ||
        (transition['orderVersion'] as int) < 0 ||
        transition['eventId'] is! int ||
        (transition['eventId'] as int) <= 0 ||
        transition['idempotentReplay'] is! bool) {
      throw const ApiProtocolException();
    }
    return DeliveryAssignmentTransition(
      orderId: transition['orderId'] as int,
      deliveryUnitId: transition['deliveryUnitId'] as int,
      unitStatus: transition['unitStatus'] as String,
      orderStatus: transition['orderStatus'] as String,
      unitVersion: transition['unitVersion'] as int,
      orderVersion: transition['orderVersion'] as int,
      eventId: transition['eventId'] as int,
      idempotentReplay: transition['idempotentReplay'] as bool,
    );
  }
}

/// Authenticated API facade for the supervisor offer and courier offer flows.
/// Actor IDs are deliberately omitted from courier actions; the API derives
/// the actor from its verified employee session.
final class DeliveryAssignmentService {
  const DeliveryAssignmentService(this._apiClient);

  final ApiClient _apiClient;

  Future<DeliveryAssignmentOffer> offerUnit({
    required int orderId,
    required int deliveryUnitId,
    required int targetAccountId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String expectedOrderStatus,
    required String expectedUnitStatus,
    required String idempotencyKey,
    required String operationReference,
  }) async {
    _validateMutation(
      orderId: orderId,
      deliveryUnitId: deliveryUnitId,
      expectedOrderVersion: expectedOrderVersion,
      expectedUnitVersion: expectedUnitVersion,
      expectedOrderStatus: expectedOrderStatus,
      expectedUnitStatus: expectedUnitStatus,
      idempotencyKey: idempotencyKey,
      operationReference: operationReference,
    );
    if (targetAccountId <= 0 || expectedUnitStatus != 'available') {
      throw const ApiProtocolException();
    }
    final response = await _apiClient.postJson(
      '/api/admin/orders/$orderId/delivery-units/$deliveryUnitId/offers',
      {
        'targetAccountId': targetAccountId,
        'expectedOrderVersion': expectedOrderVersion,
        'expectedUnitVersion': expectedUnitVersion,
        'expectedOrderStatus': expectedOrderStatus,
        'expectedUnitStatus': expectedUnitStatus,
        'idempotencyKey': idempotencyKey,
        'operationReference': operationReference,
      },
      authenticated: true,
    );
    return DeliveryAssignmentOffer.fromResponse(response);
  }

  Future<List<DeliveryAssignmentOffer>> listMyOffers() async {
    final response = await _apiClient.getJson(
      '/api/delivery/offers',
      authenticated: true,
    );
    if (response.keys.toSet().difference(const {'offers'}).isNotEmpty ||
        response['offers'] is! List) {
      throw const ApiProtocolException();
    }
    final offers = (response['offers'] as List)
        .map(DeliveryAssignmentOffer.fromJson)
        .toList(growable: false);
    final references = offers.map((offer) => offer.offerReference).toSet();
    if (references.length != offers.length) throw const ApiProtocolException();
    return List.unmodifiable(offers);
  }

  Future<DeliveryAssignmentSettings> readSettings() async =>
      DeliveryAssignmentSettings.fromResponse(
        await _apiClient.getJson(
          '/api/admin/delivery-assignment/settings',
          authenticated: true,
        ),
      );

  Future<DeliveryAssignmentSettings> saveSettings({
    required int expectedRevision,
    required int? timeoutSeconds,
  }) async {
    if (expectedRevision < 0 ||
        (timeoutSeconds != null && timeoutSeconds <= 0)) {
      throw const ApiProtocolException();
    }
    return DeliveryAssignmentSettings.fromResponse(
      await _apiClient.putJson('/api/admin/delivery-assignment/settings', {
        'expectedRevision': expectedRevision,
        'timeoutSeconds': timeoutSeconds,
      }, authenticated: true),
    );
  }

  Future<DeliveryAssignmentTransition> acceptOffer(
    DeliveryAssignmentOffer offer, {
    required String idempotencyKey,
  }) =>
      _respondToOffer(offer, action: 'accept', idempotencyKey: idempotencyKey);

  Future<DeliveryAssignmentTransition> rejectOffer(
    DeliveryAssignmentOffer offer, {
    required String idempotencyKey,
  }) =>
      _respondToOffer(offer, action: 'reject', idempotencyKey: idempotencyKey);

  Future<DeliveryAssignmentTransition> _respondToOffer(
    DeliveryAssignmentOffer offer, {
    required String action,
    required String idempotencyKey,
  }) async {
    if (offer.orderId <= 0 ||
        offer.deliveryUnitId <= 0 ||
        offer.offerReference.trim().isEmpty ||
        idempotencyKey.trim().isEmpty ||
        offer.unitStatus != 'offered' ||
        offer.expiresAtUtc == null ||
        !offer.expiresAtUtc!.isAfter(DateTime.now().toUtc())) {
      throw const ApiProtocolException();
    }
    final reference = Uri.encodeComponent(offer.offerReference);
    final response = await _apiClient.postJson(
      '/api/delivery/orders/${offer.orderId}/units/${offer.deliveryUnitId}'
      '/offers/$reference/$action',
      {
        'expectedOrderVersion': offer.orderVersion,
        'expectedUnitVersion': offer.unitVersion,
        'expectedOrderStatus': offer.orderStatus,
        'expectedUnitStatus': offer.unitStatus,
        'idempotencyKey': idempotencyKey,
      },
      authenticated: true,
    );
    return DeliveryAssignmentTransition.fromResponse(response);
  }

  void _validateMutation({
    required int orderId,
    required int deliveryUnitId,
    required int expectedOrderVersion,
    required int expectedUnitVersion,
    required String expectedOrderStatus,
    required String expectedUnitStatus,
    required String idempotencyKey,
    required String operationReference,
  }) {
    if (orderId <= 0 ||
        deliveryUnitId <= 0 ||
        expectedOrderVersion < 0 ||
        expectedUnitVersion < 0 ||
        expectedOrderStatus.trim().isEmpty ||
        expectedUnitStatus.trim().isEmpty ||
        idempotencyKey.trim().isEmpty ||
        operationReference.trim().isEmpty) {
      throw const ApiProtocolException();
    }
  }
}
