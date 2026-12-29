import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_service.dart';

final class CustomerAddressesRoutes {
  CustomerAddressesRoutes(this._service);

  static const _basePath = '/api/customer/addresses';
  static const _regionsPath = '/api/customer/addresses/regions';
  static const _addressPattern = r'^/api/customer/addresses/([0-9]+)$';
  static const _maximumBodyBytes = 16384;

  final CustomerAddressService _service;

  bool matches(HttpRequest request) {
    final method = request.method;
    return (request.uri.path == _basePath &&
            const {'GET', 'POST'}.contains(method)) ||
        (request.uri.path == _regionsPath && method == 'GET') ||
        (RegExp(_addressPattern).hasMatch(request.uri.path) &&
            const {'PATCH', 'DELETE'}.contains(method));
  }

  Future<void> handle(
    HttpRequest request, {
    required SessionClaims claims,
  }) async {
    if (!matches(request)) return await _notFound(request.response);
    if (claims.principalKind != SessionPrincipalKind.customer ||
        claims.accountId <= 0) {
      return await _unauthorized(request.response);
    }

    try {
      final path = request.uri.path;
      if (request.uri.queryParametersAll.isNotEmpty) {
        return await _invalid(request.response);
      }
      if (path == _regionsPath && request.method == 'GET') {
        final regions = await _service.listAvailableRegions(claims.accountId);
        return await _respond(request.response, HttpStatus.ok, {
          'regions': regions,
        });
      }
      if (path == _basePath && request.method == 'GET') {
        final addresses = await _service.listOwn(claims.accountId);
        return await _respond(request.response, HttpStatus.ok, {
          'addresses': [for (final address in addresses) address.toJson()],
        });
      }
      if (path == _basePath && request.method == 'POST') {
        final input = _readInput(await _readJsonObject(request));
        if (input == null) return await _invalid(request.response);
        final address = await _service.createOwn(
          customerAccountId: claims.accountId,
          input: input,
        );
        return await _respond(request.response, HttpStatus.created, {
          'address': address.toJson(),
        });
      }

      final match = RegExp(_addressPattern).firstMatch(path);
      if (match == null) return await _notFound(request.response);
      final addressId = int.tryParse(match.group(1)!);
      if (addressId == null || addressId <= 0) {
        return await _invalid(request.response);
      }
      if (request.method == 'DELETE') {
        if (!await _isEmptyJsonBody(request)) {
          return await _invalid(request.response);
        }
        await _service.deleteOwn(
          customerAccountId: claims.accountId,
          addressId: addressId,
        );
        return await _respond(request.response, HttpStatus.ok, {
          'deleted': true,
        });
      }
      final input = _readInput(await _readJsonObject(request));
      if (input == null) return await _invalid(request.response);
      final address = await _service.updateOwn(
        customerAccountId: claims.accountId,
        addressId: addressId,
        input: input,
      );
      return await _respond(request.response, HttpStatus.ok, {
        'address': address.toJson(),
      });
    } on CustomerAddressNotFoundException {
      return await _notFound(request.response);
    } on CustomerAddressValidationException {
      return await _invalid(request.response);
    } on FormatException {
      return await _invalid(request.response);
    } catch (_) {
      return await _respond(request.response, HttpStatus.internalServerError, {
        'error': 'internal_error',
      });
    }
  }

  static CustomerAddressInput? _readInput(Map<String, dynamic>? body) {
    if (body == null ||
        !_hasExactKeys(body, const {
          'label',
          'addressText',
          'deliveryRegionKey',
          'latitude',
          'longitude',
          'locationSource',
        })) {
      return null;
    }
    final label = body['label'];
    final addressText = body['addressText'];
    final deliveryRegionKey = body['deliveryRegionKey'];
    final latitude = body['latitude'];
    final longitude = body['longitude'];
    final locationSource = _source(body['locationSource']);
    if (label is! String ||
        addressText is! String ||
        deliveryRegionKey is! String ||
        (latitude != null && latitude is! num) ||
        (longitude != null && longitude is! num) ||
        locationSource == null) {
      return null;
    }
    final latitudeValue = (latitude as num?)?.toDouble();
    final longitudeValue = (longitude as num?)?.toDouble();
    if (latitudeValue != null && !latitudeValue.isFinite ||
        longitudeValue != null && !longitudeValue.isFinite) {
      return null;
    }
    return CustomerAddressInput(
      label: label,
      addressText: addressText,
      deliveryRegionKey: deliveryRegionKey,
      latitude: latitudeValue,
      longitude: longitudeValue,
      locationSource: locationSource,
    );
  }

  static CustomerAddressLocationSource? _source(Object? value) =>
      value is String
      ? CustomerAddressLocationSource.values
            .where((source) => source.name == value)
            .firstOrNull
      : null;

  static bool _hasExactKeys(Map<String, dynamic> body, Set<String> keys) =>
      body.keys.toSet().length == keys.length &&
      body.keys.toSet().containsAll(keys);

  static Future<Map<String, dynamic>?> _readJsonObject(
    HttpRequest request,
  ) async {
    if (request.contentLength > _maximumBodyBytes) return null;
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        if (bytes.length + chunk.length > _maximumBodyBytes) return null;
        bytes.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Future<bool> _isEmptyJsonBody(HttpRequest request) async {
    if (request.contentLength == 0) return true;
    final bytes = <int>[];
    try {
      await for (final chunk in request) {
        if (bytes.length + chunk.length > 1024) return false;
        bytes.addAll(chunk);
      }
      if (bytes.isEmpty) return true;
      final decoded = jsonDecode(utf8.decode(bytes));
      return decoded is Map && decoded.isEmpty;
    } on FormatException {
      return false;
    }
  }

  static Future<void> _respond(
    HttpResponse response,
    int status,
    Map<String, Object?> body,
  ) async {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(body));
    await response.close();
  }

  static Future<void> _invalid(HttpResponse response) =>
      _respond(response, HttpStatus.badRequest, {'error': 'invalid_request'});

  static Future<void> _unauthorized(HttpResponse response) =>
      _respond(response, HttpStatus.unauthorized, {'error': 'unauthorized'});

  static Future<void> _notFound(HttpResponse response) =>
      _respond(response, HttpStatus.notFound, {'error': 'not_found'});
}
