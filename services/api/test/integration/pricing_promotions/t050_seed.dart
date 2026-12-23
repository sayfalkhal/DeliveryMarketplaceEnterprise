import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_repository.dart';
import 'package:delivery_marketplace_api/loyalty/loyalty_service.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_repository.dart';
import 'package:delivery_marketplace_api/pricing/fx/fx_rate_service.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_models.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_service.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:postgres/postgres.dart';

const t050StaffStatus = 't050-synthetic-staff-active';
const t050CustomerStatus = 't050-synthetic-customer-active';
const t050StaffRateKey = 't050-test-only-staff-rate-key-at-least-32-bytes';

/// Standalone synthetic fixture seed. It writes bearer tokens only to the file
/// named by T050_FIXTURE_OUTPUT; tokens and database credentials never go to
/// stdout or logs.
Future<void> main() async {
  final outputPath = Platform.environment['T050_FIXTURE_OUTPUT'];
  if (outputPath == null || outputPath.trim().isEmpty) {
    throw StateError('T050_FIXTURE_OUTPUT is required.');
  }
  if (Platform.environment['PGDATABASE'] != 'delivery_t050_test') {
    throw StateError(
      'T050 seeder requires the disposable delivery_t050_test database.',
    );
  }
  final connection = await _connect(Platform.environment);
  try {
    await applyMigrations(
      connection: connection,
      migrationsDirectory: Directory('lib/database/migrations'),
    );
    final result = await seedT050Fixture(connection);
    final output = File(outputPath);
    await output.parent.create(recursive: true);
    await output.writeAsString(jsonEncode(result), flush: true);
  } finally {
    await closePostgresConnection(connection);
  }
}

/// Seeds real accounts, grants, sessions, pricing scopes and promotion/loyalty
/// records into an already migrated, disposable database.
Future<Map<String, Object?>> seedT050Fixture(Connection connection) async {
  final accounts = AccountRepository(connection);
  final manager = await accounts.createAccount(
    roleKey: 'admin',
    status: t050StaffStatus,
  );
  final reviewer = await accounts.createAccount(
    roleKey: 'supervisor',
    status: t050StaffStatus,
  );
  final customer = await accounts.createAccount(
    roleKey: 'customer',
    status: t050CustomerStatus,
  );
  const phone = '+15550500001';
  await connection.execute(
    Sql.named('UPDATE accounts SET phone_number=@phone WHERE account_id=@id'),
    parameters: {'id': customer.accountId, 'phone': phone},
  );

  final permissions = <String, List<String>>{
    'admin.pricing.fx': ['view', 'add', 'edit'],
    'admin.pricing.fees': ['view', 'add', 'edit'],
    'admin.pricing.merchant_agreements': ['view', 'add', 'edit'],
    'admin.promotions.definitions': ['view', 'add', 'edit'],
    'admin.promotions.coupons': ['view', 'add', 'edit'],
    'admin.loyalty.programs': ['view', 'add', 'edit', 'approve'],
    'admin.approvals': ['view', 'approve'],
  };
  for (final entry in permissions.entries) {
    for (final action in entry.value) {
      await _grant(connection, manager.accountId, entry.key, action);
      await _grant(connection, reviewer.accountId, entry.key, action);
    }
  }

  final auditEvents = AuditEventStore(connection);
  final employeePolicy = EmployeeAuthenticationPolicy(
    eligibleStatusKeys: const {t050StaffStatus},
    maxAttempts: 5,
    window: const Duration(minutes: 15),
    rateLimitKey: utf8.encode(t050StaffRateKey),
  );
  final sessions = SessionService(
    connection: connection,
    auditEvents: auditEvents,
    policy: const SessionPolicy(ttl: Duration(hours: 1)),
    customerEligibilityPolicy: AccountEligibilityPolicy(
      eligibleStatusKeys: const {t050CustomerStatus},
    ),
    employeeEligibilityPolicy: employeePolicy,
  );
  final managerSession = (await sessions.createEmployeeSession(
    accountId: manager.accountId,
  ))!;
  final reviewerSession = (await sessions.createEmployeeSession(
    accountId: reviewer.accountId,
  ))!;
  final customerSession = (await sessions.createSession(
    customer: VerifiedCustomerPhone(
      accountId: customer.accountId,
      phoneNumber: phone,
    ),
  ))!;

  final catalog = await _seedCatalog(connection);
  final storeId = catalog.storeId;
  final authorization = AuthorizationService(
    AuthorizationRepository(connection),
  );
  final approvals = SensitiveApprovalService(
    connection: connection,
    policy: DatabaseApprovalPolicy(
      connection: connection,
      eligibleStatusKeys: const {t050StaffStatus},
      accountScreenKey: 'admin.accounts',
      accountResourceKey: 'account',
    ),
    auditEvents: auditEvents,
  );
  final fxService = FxRateService(
    repository: FxRateRepository(connection),
    authorization: authorization,
    approvals: approvals,
  );
  final fxDraft = await fxService.createDraft(
    actorAccountId: manager.accountId,
    policy: FxMoneyPolicy(
      sourceCurrency: FxCurrency.USD,
      targetCurrency: FxCurrency.LBP,
      rateNumerator: BigInt.from(90000),
      rateDenominator: BigInt.one,
      marginNumerator: BigInt.zero,
      marginDenominator: BigInt.one,
      roundingMode: FxRoundingMode.halfUp,
    ),
    effectiveFrom: DateTime.now().toUtc().add(const Duration(days: 1)),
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
  final definitions = PromotionDefinitionRepository(connection);
  final promotionService = PromotionDefinitionService(
    repository: definitions,
    authorization: authorization,
    approvals: approvals,
  );
  final now = DateTime.now().toUtc();
  final draft = await promotionService.createVersion(
    actorAccountId: manager.accountId,
    terms: _discountTerms(storeId: storeId, startsAt: now),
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
  final couponPromotionDraft = await promotionService.createVersion(
    actorAccountId: manager.accountId,
    terms: _discountTerms(storeId: storeId, startsAt: now),
  );
  final pending = await promotionService.requestApproval(
    actorAccountId: manager.accountId,
    versionId: couponPromotionDraft.promotionVersionId,
  );
  await _scope(
    connection,
    manager.accountId,
    PromotionDefinitionRepository.resourceKey,
    couponPromotionDraft.promotionVersionId,
  );
  await _scope(
    connection,
    reviewer.accountId,
    PromotionDefinitionRepository.resourceKey,
    couponPromotionDraft.promotionVersionId,
  );
  await approvals.review(
    reviewerAccountId: reviewer.accountId,
    approvalId: pending.approvalId!,
    approve: true,
  );
  await promotionService.activate(
    actorAccountId: manager.accountId,
    versionId: couponPromotionDraft.promotionVersionId,
    approvalId: pending.approvalId!,
  );

  final couponService = PromotionCouponService(
    repository: PromotionCouponRepository(connection),
    definitions: definitions,
    authorization: authorization,
    auditEvents: auditEvents,
  );
  const couponCode = 'T050-SYNTHETIC';
  final coupon = await couponService.create(
    manager.accountId,
    PromotionCouponTerms(
      promotionVersionId: couponPromotionDraft.promotionVersionId,
      code: couponCode,
      enabled: true,
      startsAtUtc: now.subtract(const Duration(minutes: 1)),
      endsAtUtc: now.add(const Duration(days: 1)),
      maximumUses: 1,
    ),
  );
  const couponOperationReference = 't050-coupon-order-001';
  final at = now.add(const Duration(seconds: 1));
  final reservedUse = await couponService.reserveUse(
    code: couponCode,
    atUtc: at,
    idempotencyKey: 't050-coupon-use-001',
    operationReference: couponOperationReference,
    evaluationInput: PromotionEvaluationInput(
      atUtc: at,
      lines: [
        PromotionEvaluationLineInput(
          lineKey: 't050-line-001',
          productId: catalog.productId,
          storeId: storeId,
          branchId: catalog.branchId,
          quantity: 1,
          unitPriceMinor: BigInt.from(2500),
          currency: FxCurrency.USD,
        ),
      ],
      regionKey: 't050-region',
      customerSegmentKeys: const {},
      firstOrderEvidenceByKey: const {},
      deliveryFeeQuote: null,
      fxVersions: const [],
      reportCurrency: FxCurrency.USD,
    ),
  );
  final usedCoupon = await couponService.consumeUse(
    couponUseId: reservedUse.couponUseId,
    atUtc: at.add(const Duration(seconds: 1)),
    idempotencyKey: 't050-coupon-use-001',
    operationReference: couponOperationReference,
  );

  final loyalty = LoyaltyService(
    repository: LoyaltyRepository(connection),
    authorization: authorization,
    auditEvents: auditEvents,
  );
  final program = await loyalty.createProgram(
    manager.accountId,
    const LoyaltyProgramTerms(configuration: {'name': 'T050 synthetic'}),
  );
  await loyalty.setEnabled(manager.accountId, program.programVersionId, true);
  const pointsReference = 't050-synthetic-points-001';
  await loyalty.applyTrustedEvent(
    customerAccountId: customer.accountId,
    programVersionId: program.programVersionId,
    sourceKey: 't050-fixture',
    sourceReference: pointsReference,
    kind: LoyaltyEventKind.earn,
    pointsDelta: BigInt.from(237),
    occurredAtUtc: now,
  );

  return {
    'managerSession': _sessionJson(managerSession),
    'reviewerSession': _sessionJson(reviewerSession),
    'customerSession': _sessionJson(customerSession),
    'managerAccountId': manager.accountId,
    'reviewerAccountId': reviewer.accountId,
    'customerAccountId': customer.accountId,
    'promotionDraftVersionId': draft.promotionVersionId,
    'promotionApprovedVersionId': couponPromotionDraft.promotionVersionId,
    'fxDraftVersionId': fxDraft.fxRateVersionId,
    'couponId': coupon.couponId,
    'couponCode': couponCode,
    'couponOperationReference': usedCoupon.operationReference,
    'customerPoints': '237',
    'customerEntryReference': pointsReference,
    'storeId': storeId,
    'branchId': catalog.branchId,
    'productId': catalog.productId,
    'deliveryRegionKey': 't050-region',
  };
}

PromotionDefinitionTerms _discountTerms({
  required int storeId,
  required DateTime startsAt,
}) => PromotionDefinitionTerms(
  name: 'T050 synthetic discount',
  kind: PromotionKind.discount,
  scopeKind: PromotionScopeKind.store,
  scopeRefId: storeId,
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
  regionKey: null,
  customerSegmentKeys: const [],
  minimumOrderMinor: null,
  minimumOrderCurrency: null,
  startsAtUtc: startsAt.subtract(const Duration(minutes: 1)),
  includeStart: true,
  endsAtUtc: startsAt.add(const Duration(days: 1)),
  includeEnd: false,
  fundingSource: PromotionFundingSource.platform,
  fundingStoreId: null,
  combinationRule: PromotionCombinationRule.combinable,
);

Future<({int storeId, int branchId, int productId})> _seedCatalog(
  Connection connection,
) async {
  final category = await connection.execute(
    Sql.named(
      "INSERT INTO store_categories(name_en,name_ar) VALUES ('Fixture','تجريبي') RETURNING store_category_id",
    ),
  );
  final storeRows = await connection.execute(
    Sql.named(
      "INSERT INTO stores(name_en,name_ar,status,is_visible) VALUES ('T050 Store','متجر T050','open',true) RETURNING store_id",
    ),
  );
  final storeId = storeRows.single[0] as int;
  await connection.execute(
    Sql.named(
      'INSERT INTO store_category_links(store_id,store_category_id) VALUES (@s,@c)',
    ),
    parameters: {'s': storeId, 'c': category.single[0]},
  );
  final branch = await connection.execute(
    Sql.named(
      "INSERT INTO store_branches(store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible) VALUES (@s,'Synthetic address',0,0,'+15550000000','09:00-17:00','t050-region',true) RETURNING branch_id",
    ),
    parameters: {'s': storeId},
  );
  final productCategory = await connection.execute(
    Sql.named(
      "INSERT INTO catalog_categories(name_ar,name_en) VALUES ('منتج تجريبي','Fixture item') RETURNING category_id",
    ),
  );
  final product = await connection.execute(
    Sql.named(
      "INSERT INTO catalog_products(name_ar,name_en,barcode,internal_code,category_id) VALUES ('منتج','Product','T050-0001','T050-P-0001',@category) RETURNING product_id",
    ),
    parameters: {'category': productCategory.single[0]},
  );
  await connection.execute(
    Sql.named(
      "INSERT INTO branch_items(branch_id,product_id,is_available) VALUES (@branch,@product,true)",
    ),
    parameters: {'branch': branch.single[0], 'product': product.single[0]},
  );
  for (final currency in ['USD', 'LBP']) {
    await connection.execute(
      Sql.named(
        "INSERT INTO branch_item_prices(branch_id,product_id,currency,original_minor) VALUES (@branch,@product,@currency,@price)",
      ),
      parameters: {
        'branch': branch.single[0],
        'product': product.single[0],
        'currency': currency,
        'price': currency == 'USD' ? 2500 : 250000000,
      },
    );
  }
  return (
    storeId: storeId,
    branchId: branch.single[0] as int,
    productId: product.single[0] as int,
  );
}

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
    Sql.named('''INSERT INTO role_permission_grants(role_id,permission_id)
      SELECT @role,p.permission_id FROM permissions p
      WHERE p.screen_key=@screen AND p.action_key=@action
      ON CONFLICT DO NOTHING'''),
    parameters: {'role': rows.single[0], 'screen': screen, 'action': action},
  );
}

Future<void> _scope(
  Connection connection,
  int accountId,
  String resource,
  int id,
) => connection.execute(
  Sql.named(
    '''INSERT INTO account_resource_scopes(account_id,resource_key,record_key)
      VALUES (@account,@resource,@record) ON CONFLICT DO NOTHING''',
  ),
  parameters: {'account': accountId, 'resource': resource, 'record': '$id'},
);

Map<String, Object?> _sessionJson(dynamic session) => {
  'token': session.token,
  'sessionId': session.sessionId,
  'expiresAt': session.expiresAt.toUtc().toIso8601String(),
};

Future<Connection> _connect(Map<String, String> env) => openPostgresConnection(
  host: env['PGHOST'] ?? (throw StateError('PGHOST is required')),
  port: int.parse(env['PGPORT'] ?? '5432'),
  database: env['PGDATABASE'] ?? (throw StateError('PGDATABASE is required')),
  username: env['PGUSER'] ?? (throw StateError('PGUSER is required')),
  password: _requiredSetting(env, 'PGPASSWORD'),
  sslMode: switch (env['PGSSLMODE'] ?? 'disable') {
    'disable' => SslMode.disable,
    'require' => SslMode.require,
    _ => throw StateError('T050 seeder supports PGSSLMODE=disable or require.'),
  },
);

String _requiredSetting(Map<String, String> env, String name) {
  final value = env[name];
  if (value == null || value.isEmpty) {
    throw StateError('$name is required.');
  }
  return value;
}
