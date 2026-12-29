import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address.dart';
import 'package:delivery_marketplace_api/customer_addresses/customer_address_repository.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_models.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_repository.dart';
import 'package:delivery_marketplace_api/pricing/delivery_fees/delivery_fee_service.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_context_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_source_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_models.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:postgres/postgres.dart';

const _fixtureDatabase = 'delivery_t060_test';
const _staffStatus = 't060-fixture-staff-active';
const _customerStatus = 't060-fixture-customer-active';
const _regionKey = 't060-synthetic-region';

/// Seeds an isolated T060 database and writes synthetic bearer tokens only to
/// a private JSON file selected by T060_FIXTURE_OUTPUT.
Future<void> main() async {
  final env = Platform.environment;
  final outputPath = _requiredSetting(env, 'T060_FIXTURE_OUTPUT');
  if (env['PGDATABASE'] != _fixtureDatabase) {
    throw StateError(
      'T060 seed requires disposable database $_fixtureDatabase.',
    );
  }
  final connection = await openPostgresConnection(
    host: _requiredSetting(env, 'PGHOST'),
    port: int.parse(_requiredSetting(env, 'PGPORT')),
    database: _requiredSetting(env, 'PGDATABASE'),
    username: _requiredSetting(env, 'PGUSER'),
    password: _requiredSetting(env, 'PGPASSWORD'),
    sslMode: switch (env['PGSSLMODE'] ?? 'disable') {
      'disable' => SslMode.disable,
      'require' => SslMode.require,
      _ => throw StateError('T060 seed supports PGSSLMODE=disable or require.'),
    },
  );
  try {
    await applyMigrations(
      connection: connection,
      migrationsDirectory: Directory('lib/database/migrations'),
    );
    final fixture = await _seed(connection);
    final file = File(outputPath);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(fixture), flush: true);
    final chmod = await Process.run('chmod', ['600', file.path]);
    if (chmod.exitCode != 0) {
      await file.delete();
      throw StateError('Could not restrict fixture file permissions.');
    }
  } finally {
    await closePostgresConnection(connection);
  }
}

Future<Map<String, Object?>> _seed(Connection connection) async {
  final accounts = AccountRepository(connection);
  final manager = await accounts.createAccount(
    roleKey: 'admin',
    status: _staffStatus,
  );
  final reviewer = await accounts.createAccount(
    roleKey: 'supervisor',
    status: _staffStatus,
  );
  final customer = await accounts.createAccount(
    roleKey: 'customer',
    status: _customerStatus,
  );
  final other = await accounts.createAccount(
    roleKey: 'customer',
    status: _customerStatus,
  );
  final suffix = DateTime.now().microsecondsSinceEpoch.toString().substring(5);
  final phone = '+1555${suffix}01';
  final otherPhone = '+1555${suffix}02';
  await _setPhone(connection, customer.accountId, phone);
  await _setPhone(connection, other.accountId, otherPhone);
  await _grant(
    connection,
    manager.accountId,
    'admin.promotions.definitions',
    'add',
  );
  await _grant(
    connection,
    manager.accountId,
    'admin.promotions.definitions',
    'edit',
  );
  await _grant(
    connection,
    manager.accountId,
    'admin.promotions.coupons',
    'add',
  );
  for (final screen in ['admin.pricing.fx', 'admin.pricing.fees']) {
    await _grant(connection, manager.accountId, screen, 'add');
    await _grant(connection, manager.accountId, screen, 'edit');
  }
  await _grant(connection, manager.accountId, 'admin.pricing.fx', 'view');
  await _grant(connection, reviewer.accountId, 'admin.approvals', 'view');
  await _grant(connection, reviewer.accountId, 'admin.approvals', 'approve');

  final audit = AuditEventStore(connection);
  final staffPolicy = EmployeeAuthenticationPolicy(
    eligibleStatusKeys: const {_staffStatus},
    maxAttempts: 3,
    window: const Duration(minutes: 10),
    rateLimitKey: utf8.encode('t060-synthetic-fixture-staff-rate-key-32-bytes'),
  );
  final sessions = SessionService(
    connection: connection,
    auditEvents: audit,
    policy: const SessionPolicy(ttl: Duration(hours: 1)),
    customerEligibilityPolicy: AccountEligibilityPolicy(
      eligibleStatusKeys: const {_customerStatus},
    ),
    employeeEligibilityPolicy: staffPolicy,
  );
  final customerSession = (await sessions.createSession(
    customer: VerifiedCustomerPhone(
      accountId: customer.accountId,
      phoneNumber: phone,
    ),
  ))!;
  final otherSession = (await sessions.createSession(
    customer: VerifiedCustomerPhone(
      accountId: other.accountId,
      phoneNumber: otherPhone,
    ),
  ))!;

  final addresses = CustomerAddressRepository(connection);
  final address = await addresses.createOwned(
    customerAccountId: customer.accountId,
    input: const CustomerAddressInput(
      label: 'Synthetic home',
      addressText: 'Synthetic T060 address',
      deliveryRegionKey: _regionKey,
      latitude: null,
      longitude: null,
      locationSource: CustomerAddressLocationSource.manual,
    ),
  );
  final otherAddress = await addresses.createOwned(
    customerAccountId: other.accountId,
    input: const CustomerAddressInput(
      label: 'Synthetic other home',
      addressText: 'Synthetic T060 other address',
      deliveryRegionKey: _regionKey,
      latitude: null,
      longitude: null,
      locationSource: CustomerAddressLocationSource.manual,
    ),
  );
  final catalog = await _seedCatalog(connection);

  final authorization = AuthorizationService(
    AuthorizationRepository(connection),
  );
  final approvals = SensitiveApprovalService(
    connection: connection,
    policy: DatabaseApprovalPolicy(
      connection: connection,
      eligibleStatusKeys: const {_staffStatus},
      accountScreenKey: 'admin.accounts',
      accountResourceKey: 'account',
    ),
    auditEvents: audit,
  );
  final fxRepository = FxRateRepository(connection);
  final fxService = FxRateService(
    repository: fxRepository,
    authorization: authorization,
    approvals: approvals,
  );
  final now = DateTime.now().toUtc();
  final fxDraft = await fxService.createDraft(
    actorAccountId: manager.accountId,
    policy: FxMoneyPolicy(
      sourceCurrency: FxCurrency.LBP,
      targetCurrency: FxCurrency.USD,
      rateNumerator: BigInt.one,
      rateDenominator: BigInt.from(90000),
      marginNumerator: BigInt.zero,
      marginDenominator: BigInt.one,
      roundingMode: FxRoundingMode.halfUp,
    ),
    effectiveFrom: now.subtract(const Duration(minutes: 2)),
  );
  await _scope(
    connection,
    manager.accountId,
    FxRateRepository.resourceKey,
    fxDraft.fxRateVersionId,
  );
  await _scope(
    connection,
    reviewer.accountId,
    FxRateRepository.resourceKey,
    fxDraft.fxRateVersionId,
  );
  final pendingFx = await fxService.requestApproval(
    actorAccountId: manager.accountId,
    versionId: fxDraft.fxRateVersionId,
  );
  await approvals.review(
    reviewerAccountId: reviewer.accountId,
    approvalId: pendingFx.approvalId!,
    approve: true,
  );
  final approvedFx = await fxService.activate(
    actorAccountId: manager.accountId,
    versionId: fxDraft.fxRateVersionId,
    approvalId: pendingFx.approvalId!,
  );

  final feeRepository = DeliveryFeeRepository(connection);
  final feeService = DeliveryFeeService(
    repository: feeRepository,
    authorization: authorization,
    approvals: approvals,
    fxRates: fxRepository,
  );
  final feeDraft = await feeService.createDraft(
    actorAccountId: manager.accountId,
    fxRateVersionId: approvedFx.fxRateVersionId,
    currency: FxCurrency.USD,
    regionKey: _regionKey,
    effectiveFrom: now.subtract(const Duration(minutes: 1)),
    aggregationPolicy: DeliveryFeeAggregationPolicy.additive,
    rules: [
      DeliveryFeeRule(
        ruleOrder: 1,
        component: DeliveryFeeComponent.base,
        enabled: true,
        kind: DeliveryFeeRuleKind.flat,
        amountMinorNumerator: BigInt.from(300),
        amountMinorDenominator: BigInt.one,
        currency: FxCurrency.USD,
        roundingMode: FxRoundingMode.halfUp,
        unitKey: 'order',
        priorityOrder: null,
        lowerBoundNumerator: null,
        lowerBoundDenominator: null,
        upperBoundNumerator: null,
        upperBoundDenominator: null,
        includeLowerBound: null,
        includeUpperBound: null,
        regionKey: null,
        windowStartUtc: null,
        windowEndUtc: null,
        includeWindowStart: null,
        includeWindowEnd: null,
      ),
    ],
  );
  await _scope(
    connection,
    manager.accountId,
    DeliveryFeeRepository.resourceKey,
    feeDraft.deliveryFeeVersionId,
  );
  await _scope(
    connection,
    reviewer.accountId,
    DeliveryFeeRepository.resourceKey,
    feeDraft.deliveryFeeVersionId,
  );
  final pendingFee = await feeService.requestApproval(
    actorAccountId: manager.accountId,
    versionId: feeDraft.deliveryFeeVersionId,
  );
  await approvals.review(
    reviewerAccountId: reviewer.accountId,
    approvalId: pendingFee.approvalId!,
    approve: true,
  );
  await feeService.activate(
    actorAccountId: manager.accountId,
    versionId: feeDraft.deliveryFeeVersionId,
    approvalId: pendingFee.approvalId!,
  );

  await connection.execute(
    Sql.named('''
      UPDATE checkout_policy_settings
      SET revision = revision + 1, settings = @settings::jsonb, updated_at = now()
      WHERE settings_id = 1
    '''),
    parameters: {
      'settings': jsonEncode({
        'payment': {
          'cashOnDeliveryCurrencies': ['USD', 'LBP'],
        },
        'delivery': {
          'immediateEnabled': true,
          'scheduledEnabled': false,
          'timezone': 'Asia/Beirut',
          'windows': <Object?>[],
          'minimumLeadMinutes': null,
          'maximumBookingDays': null,
        },
        'customItemPricingPolicy': 'pending_pricing',
      }),
    },
  );

  final promotions = PromotionDefinitionService(
    repository: PromotionDefinitionRepository(connection),
    authorization: authorization,
    approvals: approvals,
  );
  final draft = await promotions.createVersion(
    actorAccountId: manager.accountId,
    terms: PromotionDefinitionTerms(
      name: 'T060 synthetic offer',
      kind: PromotionKind.discount,
      scopeKind: PromotionScopeKind.store,
      scopeRefId: catalog.storeIds.first,
      valueKind: PromotionValueKind.fixed,
      valueNumerator: BigInt.from(125),
      valueDenominator: BigInt.one,
      valueCurrency: FxCurrency.USD,
      valueRoundingMode: FxRoundingMode.halfUp,
      buyProductId: null,
      buyQuantity: null,
      getProductId: null,
      getQuantity: null,
      benefitKind: null,
      benefitNumerator: null,
      benefitDenominator: null,
      benefitCurrency: null,
      benefitRoundingMode: null,
      enabled: true,
      firstOrderEligibilityKey: null,
      regionKey: _regionKey,
      customerSegmentKeys: const [],
      minimumOrderMinor: null,
      minimumOrderCurrency: null,
      startsAtUtc: now.subtract(const Duration(minutes: 2)),
      includeStart: true,
      endsAtUtc: now.add(const Duration(days: 1)),
      includeEnd: false,
      fundingSource: PromotionFundingSource.platform,
      fundingStoreId: null,
      combinationRule: PromotionCombinationRule.combinable,
    ),
  );
  await _scope(
    connection,
    manager.accountId,
    PromotionDefinitionRepository.resourceKey,
    draft.promotionVersionId,
  );
  await _scope(
    connection,
    reviewer.accountId,
    PromotionDefinitionRepository.resourceKey,
    draft.promotionVersionId,
  );
  final pending = await promotions.requestApproval(
    actorAccountId: manager.accountId,
    versionId: draft.promotionVersionId,
  );
  await approvals.review(
    reviewerAccountId: reviewer.accountId,
    approvalId: pending.approvalId!,
    approve: true,
  );
  await promotions.activate(
    actorAccountId: manager.accountId,
    versionId: draft.promotionVersionId,
    approvalId: pending.approvalId!,
  );

  const couponCode = 'T060-SYNTHETIC-COUPON';
  final couponService = PromotionCouponService(
    repository: PromotionCouponRepository(connection),
    definitions: PromotionDefinitionRepository(connection),
    authorization: authorization,
    auditEvents: audit,
  );
  await couponService.create(
    manager.accountId,
    PromotionCouponTerms(
      promotionVersionId: draft.promotionVersionId,
      code: couponCode,
      enabled: true,
      startsAtUtc: now.subtract(const Duration(minutes: 2)),
      endsAtUtc: now.add(const Duration(days: 1)),
      maximumUses: 1,
    ),
  );

  final quoteService = QuoteService(
    repository: QuoteRepository(connection),
    contextProvider: PostgresQuoteContextProvider(connection),
    sourceProvider: PostgresQuoteSourceProvider(connection),
    pointsBalanceProvider: PostgresQuotePointsBalanceProvider(connection),
    couponService: couponService,
  );
  final quote = await quoteService.createQuote(
    customerAccountId: customer.accountId,
    request: QuoteRequest(
      lines: [
        QuoteLineRequest(
          storeId: catalog.storeIds.first,
          branchId: catalog.branchIds.first,
          productId: catalog.productId,
          quantity: 1,
        ),
      ],
      customerAddressId: address.addressId,
      reportCurrency: FxCurrency.USD,
      optionalCustomerFeeAccepted: false,
      couponCode: couponCode,
    ),
  );

  return {
    'customerSession': _sessionJson(customerSession),
    'otherCustomerSession': _sessionJson(otherSession),
    'customerAccountId': customer.accountId,
    'otherCustomerAccountId': other.accountId,
    'customerPhoneNumber': phone,
    'addressId': address.addressId,
    'addressLabel': address.label,
    'addressText': address.addressText,
    'otherAddressId': otherAddress.addressId,
    'regionKey': _regionKey,
    'storeIds': catalog.storeIds,
    'storeNameAr': catalog.storeNameAr,
    'storeNameEn': catalog.storeNameEn,
    'branchIds': catalog.branchIds,
    'branchAddressAr': catalog.branchAddressAr,
    'branchAddressEn': catalog.branchAddressEn,
    'productId': catalog.productId,
    'offerId': draft.promotionVersionId,
    'promotionVersionId': draft.promotionVersionId,
    'offerName': 'T060 synthetic offer',
    'couponCode': couponCode,
    'couponDiscountMinor': '125',
    'fxRateVersionId': approvedFx.fxRateVersionId,
    'deliveryFeeVersionId': feeDraft.deliveryFeeVersionId,
    'preflightQuoteId': quote.quoteId,
    'preflightQuoteTotalMinor': quote.publicSnapshot.totalMinor.toString(),
    'preflightQuoteDiscountMinor': quote.publicSnapshot.discountMinor
        .toString(),
    'paymentMethod': 'cash_on_delivery',
    'paymentCurrency': 'USD',
    'deliveryMode': 'immediate',
    'customLine': {
      'storeId': catalog.storeIds.first,
      'branchId': catalog.branchIds.first,
      'storeName': 'Synthetic T060 custom item',
      'description': 'Synthetic item before final standard-item quote',
    },
  };
}

Future<
  ({
    List<int> storeIds,
    List<String> storeNameAr,
    List<String> storeNameEn,
    List<int> branchIds,
    List<String> branchAddressAr,
    List<String> branchAddressEn,
    int productId,
  })
>
_seedCatalog(Connection connection) async {
  final category = await connection.execute(
    "INSERT INTO catalog_categories(name_ar,name_en) VALUES ('T060','T060 fixture') RETURNING category_id",
  );
  final product = await connection.execute(
    Sql.named(
      "INSERT INTO catalog_products(name_ar,name_en,barcode,internal_code,category_id,is_visible) VALUES ('صنف T060','T060 shared item',@barcode,@code,@category,TRUE) RETURNING product_id",
    ),
    parameters: {
      'barcode': 'T060-${DateTime.now().microsecondsSinceEpoch}-BAR',
      'code': 'T060-${DateTime.now().microsecondsSinceEpoch}-CODE',
      'category': category.single[0],
    },
  );
  final productId = product.single[0] as int;
  final storeIds = <int>[];
  final storeNameAr = <String>[];
  final storeNameEn = <String>[];
  final branchIds = <int>[];
  final branchAddressAr = <String>[];
  final branchAddressEn = <String>[];
  for (var index = 1; index <= 2; index++) {
    final store = await connection.execute(
      Sql.named(
        "INSERT INTO stores(name_ar,name_en,status,is_visible) VALUES ('متجر T060 $index','T060 store $index','open',TRUE) RETURNING store_id",
      ),
    );
    final storeId = store.single[0] as int;
    final branch = await connection.execute(
      Sql.named('''
        INSERT INTO store_branches
          (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
        VALUES (@store,@address,0,0,'+15550600000','09:00-17:00',@region,TRUE)
        RETURNING branch_id
      '''),
      parameters: {
        'store': storeId,
        'address': 'T060 synthetic branch $index',
        'region': _regionKey,
      },
    );
    final branchId = branch.single[0] as int;
    await connection.execute(
      Sql.named(
        'INSERT INTO branch_items(branch_id,product_id,is_available) VALUES (@branch,@product,TRUE)',
      ),
      parameters: {'branch': branchId, 'product': productId},
    );
    await connection.execute(
      Sql.named(
        "INSERT INTO branch_item_prices(branch_id,product_id,currency,original_minor) VALUES (@branch,@product,'USD',@price)",
      ),
      parameters: {
        'branch': branchId,
        'product': productId,
        'price': index == 1 ? 1800 : 2000,
      },
    );
    storeIds.add(storeId);
    storeNameAr.add('متجر T060 $index');
    storeNameEn.add('T060 store $index');
    branchIds.add(branchId);
    branchAddressAr.add('فرع T060 $index');
    branchAddressEn.add('T060 synthetic branch $index');
  }
  return (
    storeIds: storeIds,
    storeNameAr: storeNameAr,
    storeNameEn: storeNameEn,
    branchIds: branchIds,
    branchAddressAr: branchAddressAr,
    branchAddressEn: branchAddressEn,
    productId: productId,
  );
}

Future<void> _setPhone(Connection connection, int id, String phone) =>
    connection.execute(
      Sql.named('UPDATE accounts SET phone_number=@phone WHERE account_id=@id'),
      parameters: {'phone': phone, 'id': id},
    );

Future<void> _grant(
  Connection connection,
  int accountId,
  String screen,
  String action,
) async {
  final rows = await connection.execute(
    Sql.named('SELECT role_id FROM accounts WHERE account_id=@id'),
    parameters: {'id': accountId},
  );
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants(role_id,permission_id)
      SELECT @role,p.permission_id FROM permissions p
      WHERE p.screen_key=@screen AND p.action_key=@action
      ON CONFLICT DO NOTHING
    '''),
    parameters: {'role': rows.single[0], 'screen': screen, 'action': action},
  );
}

Future<void> _scope(
  Connection connection,
  int accountId,
  String resource,
  int id,
) => connection.execute(
  Sql.named('''
        INSERT INTO account_resource_scopes(account_id,resource_key,record_key)
        VALUES (@account,@resource,@record) ON CONFLICT DO NOTHING
      '''),
  parameters: {'account': accountId, 'resource': resource, 'record': '$id'},
);

Map<String, Object?> _sessionJson(SessionTokenReceipt session) => {
  'token': session.token,
  'sessionId': session.sessionId,
  'expiresAt': session.expiresAt.toUtc().toIso8601String(),
};

String _requiredSetting(Map<String, String> env, String name) {
  final value = env[name];
  if (value == null || value.isEmpty) throw StateError('$name is required.');
  return value;
}
