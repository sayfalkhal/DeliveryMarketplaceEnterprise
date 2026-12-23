import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class PromotionCouponsService {
  const PromotionCouponsService(this.apiClient);
  final ApiClient apiClient;
  static const _base = '/api/admin/promotions/coupons';

  Future<List<Map<String, dynamic>>> list() async => _objects(
    (await apiClient.getJson(_base, authenticated: true))['coupons'],
  );

  Future<Map<String, dynamic>> create(Map<String, Object?> terms) async =>
      _object(
        (await apiClient.postJson(_base, terms, authenticated: true))['coupon'],
      );

  Future<Map<String, dynamic>> setEnabled(int id, bool enabled) async =>
      _object(
        (await apiClient.patchJson('$_base/$id', {
          'enabled': enabled,
        }, authenticated: true))['coupon'],
      );

  Future<List<Map<String, dynamic>>> uses(int id) async => _objects(
    (await apiClient.getJson('$_base/$id/uses', authenticated: true))['uses'],
  );

  Future<Map<String, dynamic>> preview(
    String code,
    DateTime atUtc,
  ) async => _object(
    (await apiClient.getJson(
      '$_base/preview?code=${Uri.encodeQueryComponent(code)}&atUtc=${Uri.encodeQueryComponent(atUtc.toUtc().toIso8601String())}',
      authenticated: true,
    ))['preview'],
  );
}

List<Map<String, dynamic>> _objects(Object? value) => value is List
    ? value.whereType<Map<String, dynamic>>().toList(growable: false)
    : throw const ApiProtocolException();
Map<String, dynamic> _object(Object? value) =>
    value is Map<String, dynamic> ? value : throw const ApiProtocolException();
