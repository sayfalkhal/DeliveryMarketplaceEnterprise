import 'package:delivery_marketplace_client/core/network/api_client.dart';

final class CustomerEligibleOffer {
  const CustomerEligibleOffer({
    required this.promotionVersionId,
    required this.name,
    required this.scopeKind,
    required this.startsAt,
    required this.endsAt,
    required this.applicability,
    required this.conditions,
    required this.benefit,
    required this.scopeTarget,
    required this.buyXGetYTargets,
    required this.fixedDiscountMultiplicity,
  });

  final int promotionVersionId;
  final String name;
  final String scopeKind;
  final DateTime startsAt;
  final DateTime? endsAt;
  final String applicability;
  final List<CustomerOfferCondition> conditions;
  final CustomerOfferBenefit benefit;
  final CustomerOfferScopeTarget scopeTarget;
  final CustomerOfferBuyXGetYTargets? buyXGetYTargets;
  final String? fixedDiscountMultiplicity;

  bool get requiresCartQuote => applicability == 'check_at_quote';

  factory CustomerEligibleOffer.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['promotionVersionId'] is! int ||
        value['name'] is! String ||
        value['scopeKind'] is! String ||
        value['startsAt'] is! String ||
        (value['endsAt'] != null && value['endsAt'] is! String) ||
        !const {
          'available',
          'check_at_quote',
        }.contains(value['applicability']) ||
        value['conditions'] is! List ||
        value['benefit'] == null ||
        !value.containsKey('scopeTarget') ||
        !value.containsKey('buyXGetYTargets') ||
        !value.containsKey('fixedDiscountMultiplicity') ||
        (value['fixedDiscountMultiplicity'] != null &&
            !const {
              'perCart',
              'perEligibleUnit',
            }.contains(value['fixedDiscountMultiplicity'])) ||
        (value['fixedDiscountMultiplicity'] != null &&
            value['benefit'] is Map<String, dynamic> &&
            (value['benefit'] as Map<String, dynamic>)['type'] !=
                'fixed_discount') ||
        value['scopeTarget'] is! Map<String, dynamic>) {
      throw const ApiProtocolException();
    }
    final startsAt = DateTime.tryParse(value['startsAt'] as String);
    final endsAt = value['endsAt'] == null
        ? null
        : DateTime.tryParse(value['endsAt'] as String);
    if ((value['promotionVersionId'] as int) <= 0 ||
        (value['name'] as String).trim().isEmpty ||
        (value['scopeKind'] as String).trim().isEmpty ||
        startsAt == null ||
        (value['endsAt'] != null && endsAt == null) ||
        (endsAt != null && !startsAt.isBefore(endsAt))) {
      throw const ApiProtocolException();
    }
    final conditions = (value['conditions'] as List)
        .map(CustomerOfferCondition.fromJson)
        .toList(growable: false);
    final conditionTypes = conditions.map((condition) => condition.type);
    if (conditionTypes.toSet().length != conditions.length) {
      throw const ApiProtocolException();
    }
    final benefit = CustomerOfferBenefit.fromJson(value['benefit']);
    final scopeTarget = CustomerOfferScopeTarget.fromJson(value['scopeTarget']);
    final buyXGetYTargets = value['buyXGetYTargets'] == null
        ? null
        : CustomerOfferBuyXGetYTargets.fromJson(value['buyXGetYTargets']);
    final fixedDiscountMultiplicity =
        value['fixedDiscountMultiplicity'] as String?;
    if ((benefit.type == 'buy_x_get_y') != (buyXGetYTargets != null) ||
        scopeTarget.kind != value['scopeKind'] ||
        (benefit.type == 'fixed_discount') !=
            (fixedDiscountMultiplicity != null)) {
      throw const ApiProtocolException();
    }
    return CustomerEligibleOffer(
      promotionVersionId: value['promotionVersionId'] as int,
      name: value['name'] as String,
      scopeKind: value['scopeKind'] as String,
      startsAt: startsAt,
      endsAt: endsAt,
      applicability: value['applicability'] as String,
      conditions: conditions,
      benefit: benefit,
      scopeTarget: scopeTarget,
      buyXGetYTargets: buyXGetYTargets,
      fixedDiscountMultiplicity: fixedDiscountMultiplicity,
    );
  }
}

final class CustomerOfferScopeTarget {
  const CustomerOfferScopeTarget({
    required this.kind,
    required this.refId,
    required this.nameAr,
    required this.nameEn,
    required this.address,
  });

  final String kind;
  final int refId;
  final String nameAr;
  final String nameEn;
  final String? address;

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  factory CustomerOfferScopeTarget.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'kind',
          'refId',
          'nameAr',
          'nameEn',
          'address',
        }).isNotEmpty ||
        !const {'product', 'store', 'branch'}.contains(value['kind']) ||
        value['refId'] is! int ||
        (value['refId'] as int) <= 0 ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        (value['address'] != null && value['address'] is! String) ||
        (value['nameAr'] as String).trim().isEmpty ||
        (value['nameEn'] as String).trim().isEmpty ||
        (value['address'] is String &&
            (value['address'] as String).trim().isEmpty)) {
      throw const ApiProtocolException();
    }
    return CustomerOfferScopeTarget(
      kind: value['kind'] as String,
      refId: value['refId'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      address: value['address'] as String?,
    );
  }
}

final class CustomerOfferBuyXGetYTargets {
  const CustomerOfferBuyXGetYTargets({
    required this.buyProduct,
    required this.getProduct,
  });

  final CustomerOfferTargetProduct buyProduct;
  final CustomerOfferTargetProduct getProduct;

  factory CustomerOfferBuyXGetYTargets.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'buyProduct',
          'getProduct',
        }).isNotEmpty ||
        !value.containsKey('buyProduct') ||
        !value.containsKey('getProduct')) {
      throw const ApiProtocolException();
    }
    return CustomerOfferBuyXGetYTargets(
      buyProduct: CustomerOfferTargetProduct.fromJson(value['buyProduct']),
      getProduct: CustomerOfferTargetProduct.fromJson(value['getProduct']),
    );
  }
}

final class CustomerOfferTargetProduct {
  const CustomerOfferTargetProduct({
    required this.id,
    required this.nameAr,
    required this.nameEn,
  });

  final int id;
  final String nameAr;
  final String nameEn;

  String localizedName(String languageCode) =>
      languageCode == 'ar' ? nameAr : nameEn;

  factory CustomerOfferTargetProduct.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.toSet().difference(const {
          'id',
          'nameAr',
          'nameEn',
        }).isNotEmpty ||
        value['id'] is! int ||
        (value['id'] as int) <= 0 ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        (value['nameAr'] as String).trim().isEmpty ||
        (value['nameEn'] as String).trim().isEmpty) {
      throw const ApiProtocolException();
    }
    return CustomerOfferTargetProduct(
      id: value['id'] as int,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
    );
  }
}

final class CustomerOfferBenefit {
  const CustomerOfferBenefit({
    required this.type,
    this.numerator,
    this.denominator,
    this.amountMinor,
    this.currency,
    this.buyQuantity,
    this.getQuantity,
    this.benefitKind,
    this.valueKind,
  });

  final String type;
  final String? numerator;
  final String? denominator;
  final String? amountMinor;
  final String? currency;
  final int? buyQuantity;
  final int? getQuantity;
  final String? benefitKind;
  final String? valueKind;

  factory CustomerOfferBenefit.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) throw const ApiProtocolException();
    final keys = value.keys.toSet();
    switch (value['type']) {
      case 'percentage_discount':
        if (keys.difference(const {
              'type',
              'numerator',
              'denominator',
            }).isNotEmpty ||
            !_positiveRatio(value['numerator'], value['denominator'])) {
          throw const ApiProtocolException();
        }
        return CustomerOfferBenefit(
          type: 'percentage_discount',
          numerator: value['numerator'] as String,
          denominator: value['denominator'] as String,
        );
      case 'fixed_discount':
        if (keys.difference(const {
              'type',
              'amountMinor',
              'currency',
            }).isNotEmpty ||
            !_nonnegativeInteger(value['amountMinor']) ||
            !_validCurrency(value['currency'])) {
          throw const ApiProtocolException();
        }
        return CustomerOfferBenefit(
          type: 'fixed_discount',
          amountMinor: value['amountMinor'] as String,
          currency: value['currency'] as String,
        );
      case 'buy_x_get_y':
        final benefitKind = value['benefitKind'];
        final baseKeys = const {
          'type',
          'buyQuantity',
          'getQuantity',
          'benefitKind',
        };
        if ((benefitKind != 'free' &&
                benefitKind != 'percentage' &&
                benefitKind != 'fixed') ||
            keys.difference(const {
              'type',
              'buyQuantity',
              'getQuantity',
              'benefitKind',
              'numerator',
              'denominator',
              'amountMinor',
              'currency',
            }).isNotEmpty ||
            !baseKeys.every(keys.contains) ||
            value['buyQuantity'] is! int ||
            value['getQuantity'] is! int ||
            (value['buyQuantity'] as int) <= 0 ||
            (value['getQuantity'] as int) <= 0 ||
            !_validBuyGetBenefit(value, benefitKind as String)) {
          throw const ApiProtocolException();
        }
        return CustomerOfferBenefit(
          type: 'buy_x_get_y',
          buyQuantity: value['buyQuantity'] as int,
          getQuantity: value['getQuantity'] as int,
          benefitKind: benefitKind,
          numerator: value['numerator'] as String?,
          denominator: value['denominator'] as String?,
          amountMinor: value['amountMinor'] as String?,
          currency: value['currency'] as String?,
        );
      case 'free_delivery':
        if (keys.length != 1) throw const ApiProtocolException();
        return const CustomerOfferBenefit(type: 'free_delivery');
      case 'discounted_delivery':
        final valueKind = value['valueKind'];
        if ((valueKind != 'percentage' && valueKind != 'fixed') ||
            keys.difference(const {
              'type',
              'valueKind',
              'numerator',
              'denominator',
              'amountMinor',
              'currency',
            }).isNotEmpty ||
            !_validDeliveryBenefit(value, valueKind as String)) {
          throw const ApiProtocolException();
        }
        return CustomerOfferBenefit(
          type: 'discounted_delivery',
          valueKind: valueKind,
          numerator: value['numerator'] as String?,
          denominator: value['denominator'] as String?,
          amountMinor: value['amountMinor'] as String?,
          currency: value['currency'] as String?,
        );
      default:
        throw const ApiProtocolException();
    }
  }

  static bool _nonnegativeInteger(Object? value) =>
      value is String &&
      RegExp(r'^[0-9]+$').hasMatch(value) &&
      BigInt.tryParse(value) != null;

  static bool _positiveInteger(Object? value) =>
      _nonnegativeInteger(value) &&
      (BigInt.tryParse(value as String) ?? BigInt.zero) > BigInt.zero;

  static bool _positiveRatio(Object? numerator, Object? denominator) =>
      _nonnegativeInteger(numerator) && _positiveInteger(denominator);

  static bool _validCurrency(Object? value) =>
      const {'USD', 'LBP'}.contains(value);

  static bool _validBuyGetBenefit(Map<String, dynamic> value, String kind) {
    if (kind == 'free') {
      return !value.containsKey('numerator') &&
          !value.containsKey('denominator') &&
          !value.containsKey('amountMinor') &&
          !value.containsKey('currency');
    }
    if (kind == 'percentage') {
      return _positiveRatio(value['numerator'], value['denominator']) &&
          !value.containsKey('currency');
    }
    return _nonnegativeInteger(value['amountMinor']) &&
        !value.containsKey('numerator') &&
        !value.containsKey('denominator') &&
        _validCurrency(value['currency']);
  }

  static bool _validDeliveryBenefit(Map<String, dynamic> value, String kind) {
    if (kind == 'percentage') {
      return _positiveRatio(value['numerator'], value['denominator']) &&
          !value.containsKey('currency');
    }
    return _nonnegativeInteger(value['amountMinor']) &&
        !value.containsKey('numerator') &&
        !value.containsKey('denominator') &&
        _validCurrency(value['currency']);
  }
}

sealed class CustomerOfferCondition {
  const CustomerOfferCondition();

  String get type;

  factory CustomerOfferCondition.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) throw const ApiProtocolException();
    switch (value['type']) {
      case 'minimum_order':
        if (value.keys.toSet().difference(const {
              'type',
              'minimumOrderMinor',
              'currency',
            }).isNotEmpty ||
            value['minimumOrderMinor'] is! String ||
            !RegExp(r'^[0-9]+$')
                .hasMatch(value['minimumOrderMinor'] as String) ||
            (BigInt.tryParse(value['minimumOrderMinor'] as String) ??
                    BigInt.from(-1)) <
                BigInt.zero ||
            !const {'USD', 'LBP'}.contains(value['currency'])) {
          throw const ApiProtocolException();
        }
        return CustomerOfferMinimumOrderCondition(
          minimumOrderMinor: value['minimumOrderMinor'] as String,
          currency: value['currency'] as String,
        );
      case 'buy_x_get_y':
        if (value.keys.toSet().difference(const {
              'type',
              'buyQuantity',
              'getQuantity',
            }).isNotEmpty ||
            value['buyQuantity'] is! int ||
            value['getQuantity'] is! int ||
            (value['buyQuantity'] as int) <= 0 ||
            (value['getQuantity'] as int) <= 0) {
          throw const ApiProtocolException();
        }
        return CustomerOfferBuyXGetYCondition(
          buyQuantity: value['buyQuantity'] as int,
          getQuantity: value['getQuantity'] as int,
        );
      case 'delivery':
        if (value.keys.toSet().difference(const {'type', 'kind'}).isNotEmpty ||
            !const {
              'freeDelivery',
              'discountedDelivery',
            }.contains(value['kind'])) {
          throw const ApiProtocolException();
        }
        return CustomerOfferDeliveryCondition(kind: value['kind'] as String);
      default:
        throw const ApiProtocolException();
    }
  }
}

final class CustomerOfferMinimumOrderCondition extends CustomerOfferCondition {
  const CustomerOfferMinimumOrderCondition({
    required this.minimumOrderMinor,
    required this.currency,
  });

  final String minimumOrderMinor;
  final String currency;

  @override
  String get type => 'minimum_order';
}

final class CustomerOfferBuyXGetYCondition extends CustomerOfferCondition {
  const CustomerOfferBuyXGetYCondition({
    required this.buyQuantity,
    required this.getQuantity,
  });

  final int buyQuantity;
  final int getQuantity;

  @override
  String get type => 'buy_x_get_y';
}

final class CustomerOfferDeliveryCondition extends CustomerOfferCondition {
  const CustomerOfferDeliveryCondition({required this.kind});

  final String kind;

  @override
  String get type => 'delivery';
}

final class CustomerFavorite {
  const CustomerFavorite({
    required this.favoriteId,
    required this.itemType,
    required this.storeId,
    required this.productId,
    required this.nameAr,
    required this.nameEn,
    required this.createdAt,
  });

  final int favoriteId;
  final String itemType;
  final int? storeId;
  final int? productId;
  final String nameAr;
  final String nameEn;
  final DateTime createdAt;

  String localizedName(String locale) => locale == 'ar' ? nameAr : nameEn;

  factory CustomerFavorite.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['favoriteId'] is! int ||
        !const {'store', 'product'}.contains(value['itemType']) ||
        value['nameAr'] is! String ||
        value['nameEn'] is! String ||
        value['createdAt'] is! String ||
        (value['storeId'] != null && value['storeId'] is! int) ||
        (value['productId'] != null && value['productId'] is! int)) {
      throw const ApiProtocolException();
    }
    final itemType = value['itemType'] as String;
    final storeId = value['storeId'] as int?;
    final productId = value['productId'] as int?;
    if ((itemType == 'store' && (storeId == null || productId != null)) ||
        (itemType == 'product' && (productId == null || storeId != null))) {
      throw const ApiProtocolException();
    }
    final createdAt = DateTime.tryParse(value['createdAt'] as String);
    if (createdAt == null) throw const ApiProtocolException();
    return CustomerFavorite(
      favoriteId: value['favoriteId'] as int,
      itemType: itemType,
      storeId: storeId,
      productId: productId,
      nameAr: value['nameAr'] as String,
      nameEn: value['nameEn'] as String,
      createdAt: createdAt,
    );
  }
}

final class CustomerFavoritesService {
  const CustomerFavoritesService(this._apiClient);
  final ApiClient _apiClient;

  Future<List<CustomerFavorite>> list() async {
    final response = await _apiClient.getJson(
      '/api/customer/favorites',
      authenticated: true,
    );
    final rows = response['favorites'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(CustomerFavorite.fromJson).toList(growable: false);
  }

  Future<CustomerFavorite> addStore(int storeId) => _add({'storeId': storeId});
  Future<CustomerFavorite> addProduct(int productId) =>
      _add({'productId': productId});

  Future<CustomerFavorite> _add(Map<String, int> body) async {
    if (body.values.single <= 0) throw const ApiProtocolException();
    final response = await _apiClient.postJson(
      '/api/customer/favorites',
      body,
      authenticated: true,
    );
    return CustomerFavorite.fromJson(response['favorite']);
  }

  Future<void> remove(int favoriteId) async {
    if (favoriteId <= 0) throw const ApiProtocolException();
    await _apiClient.deleteJson(
      '/api/customer/favorites/$favoriteId',
      authenticated: true,
    );
  }

  Future<List<CustomerEligibleOffer>> listEligibleOffers(
    int customerAddressId,
  ) async {
    if (customerAddressId <= 0) throw const ApiProtocolException();
    final response = await _apiClient.getJson(
      '/api/customer/offers?addressId=$customerAddressId',
      authenticated: true,
    );
    final rows = response['offers'];
    if (rows is! List) throw const ApiProtocolException();
    return rows.map(CustomerEligibleOffer.fromJson).toList(growable: false);
  }
}
