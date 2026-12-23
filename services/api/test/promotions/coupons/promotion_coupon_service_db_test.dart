import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/promotions/coupons/promotion_coupon_routes.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_models.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_repository.dart';
import 'package:delivery_marketplace_api/promotions/coupons/promotion_coupon_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/evaluation/promotion_evaluator_models.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _staffStatus = 't046-test-staff-active';
const _customerStatus = 't046-test-customer-active';

void main() {
  test('coupon preview, eligibility, idempotency, cancellation, consume, and caps are atomic', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't046_coupon_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    HttpServer? routeServer;
    HttpClient? routeClient;
    Connection? competingConnection;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final accounts = AccountRepository(connection);
      final manager = await accounts.createAccount(
        roleKey: 'admin',
        status: _staffStatus,
      );
      final unauthorized = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      for (final action in ['view', 'add', 'edit']) {
        await _grantCouponAction(connection, manager.accountId, action);
      }
      final audit = AuditEventStore(connection);
      final authorization = AuthorizationService(
        AuthorizationRepository(connection),
      );
      final promotionRepository = PromotionDefinitionRepository(connection);
      final storeId = await _insertStore(connection);
      final promotionVersionId = await _insertApprovedPromotion(
        connection: connection,
        repository: promotionRepository,
        audit: audit,
        actorAccountId: manager.accountId,
        storeId: storeId,
      );
      final repository = PromotionCouponRepository(connection);
      final service = PromotionCouponService(
        repository: repository,
        definitions: promotionRepository,
        authorization: authorization,
        auditEvents: audit,
      );
      competingConnection = await _connect(Platform.environment);
      await competingConnection.execute('SET search_path TO "$schema"');
      final competingService = PromotionCouponService(
        repository: PromotionCouponRepository(competingConnection),
        definitions: PromotionDefinitionRepository(competingConnection),
        authorization: AuthorizationService(
          AuthorizationRepository(competingConnection),
        ),
        auditEvents: AuditEventStore(competingConnection),
      );
      final routes = PromotionCouponRoutes(service);
      routeServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      routeServer.listen((request) async {
        final isManager =
            request.headers.value(HttpHeaders.authorizationHeader) ==
            'Bearer fixture-manager';
        await routes.handle(
          request,
          actorAccountId: isManager
              ? manager.accountId
              : unauthorized.accountId,
        );
      });
      routeClient = HttpClient();
      final now = DateTime.utc(2026, 12, 23, 12);
      final evaluationInput = _evaluationInput(now, storeId);

      final coupon = await service.create(
        manager.accountId,
        PromotionCouponTerms(
          promotionVersionId: promotionVersionId,
          code: '  FIXTURE-REDEEM  ',
          enabled: true,
          startsAtUtc: now.subtract(const Duration(hours: 2)),
          endsAtUtc: now.add(const Duration(hours: 2)),
          maximumUses: 1,
        ),
      );
      expect(coupon.code, 'fixture-redeem');
      expect(coupon.reservedCount, 0);
      expect(coupon.usedCount, 0);
      expect(coupon.remainingUses, 1);

      final versionStartsAt = now.subtract(const Duration(hours: 1));
      final versionEndsAt = now.add(const Duration(hours: 1));
      expect(
        (await service.preview(
          manager.accountId,
          coupon.code,
          versionStartsAt.subtract(const Duration(microseconds: 1)),
        )).status,
        PromotionCouponPreviewStatus.promotionInactive,
      );
      expect(
        (await service.preview(
          manager.accountId,
          coupon.code,
          versionStartsAt,
        )).status,
        PromotionCouponPreviewStatus.valid,
      );
      expect(
        (await service.preview(
          manager.accountId,
          coupon.code,
          versionEndsAt.subtract(const Duration(microseconds: 1)),
        )).status,
        PromotionCouponPreviewStatus.valid,
      );
      expect(
        (await service.preview(
          manager.accountId,
          coupon.code,
          versionEndsAt,
        )).status,
        PromotionCouponPreviewStatus.promotionInactive,
      );

      for (var i = 0; i < 3; i++) {
        final preview = await service.preview(
          manager.accountId,
          ' FIXTURE-REDEEM ',
          now,
        );
        expect(preview.status, PromotionCouponPreviewStatus.valid);
        expect(preview.reservedCount, 0);
        expect(preview.usedCount, 0);
        expect(preview.remainingUses, 1);
      }
      expect(
        (await service.preview(manager.accountId, 'unknown', now)).status,
        PromotionCouponPreviewStatus.unknown,
      );

      final badEligibility = _evaluationInput(now, storeId + 1000);
      await expectLater(
        service.reserveUse(
          code: coupon.code,
          atUtc: now,
          idempotencyKey: 'fixture-ineligible-key',
          operationReference: 'fixture-ineligible-ref',
          evaluationInput: badEligibility,
        ),
        throwsA(isA<PromotionCouponNotEligibleException>()),
      );
      expect(
        (await service.get(manager.accountId, coupon.couponId)).reservedCount,
        0,
      );

      final first = await service.reserveUse(
        code: coupon.code,
        atUtc: now,
        idempotencyKey: 'fixture-key-a',
        operationReference: 'fixture-ref-a',
        evaluationInput: evaluationInput,
      );
      expect(first.status, PromotionCouponUseStatus.reserved);
      expect(first.discountByCurrency, {'USD': '100'});
      final changedContextReplay = await service.reserveUse(
        code: coupon.code,
        atUtc: now,
        idempotencyKey: 'fixture-key-a',
        operationReference: 'fixture-ref-a',
        evaluationInput: _evaluationInput(now, storeId, price: 2000),
      );
      final differentKeyReplay = await service.reserveUse(
        code: coupon.code,
        atUtc: now,
        idempotencyKey: 'fixture-key-b',
        operationReference: 'fixture-ref-a',
        evaluationInput: evaluationInput,
      );
      expect(changedContextReplay.couponUseId, first.couponUseId);
      expect(changedContextReplay.discountByCurrency, {'USD': '100'});
      expect(differentKeyReplay.couponUseId, first.couponUseId);
      await expectLater(
        service.reserveUse(
          code: coupon.code,
          atUtc: now,
          idempotencyKey: 'fixture-key-a',
          operationReference: 'fixture-ref-different',
          evaluationInput: evaluationInput,
        ),
        throwsA(isA<PromotionCouponUseConflictException>()),
      );
      var current = await service.get(manager.accountId, coupon.couponId);
      expect(current.reservedCount, 1);
      expect(current.usedCount, 0);
      expect(current.remainingUses, 0);
      expect(
        (await service.preview(manager.accountId, coupon.code, now)).status,
        PromotionCouponPreviewStatus.exhausted,
      );

      final cancelled = await service.cancelUse(
        couponUseId: first.couponUseId,
        atUtc: now.add(const Duration(seconds: 1)),
        idempotencyKey: 'fixture-key-a',
        operationReference: 'fixture-ref-a',
      );
      expect(cancelled.status, PromotionCouponUseStatus.cancelled);
      expect(cancelled.discountByCurrency, {'USD': '100'});
      current = await service.get(manager.accountId, coupon.couponId);
      expect(current.reservedCount, 0);
      expect(current.usedCount, 0);
      expect(current.remainingUses, 1);

      final second = await service.reserveUse(
        code: coupon.code,
        atUtc: now.add(const Duration(seconds: 2)),
        idempotencyKey: 'fixture-key-c',
        operationReference: 'fixture-ref-c',
        evaluationInput: _evaluationInput(
          now.add(const Duration(seconds: 2)),
          storeId,
        ),
      );
      final consumed = await service.consumeUse(
        couponUseId: second.couponUseId,
        atUtc: now.add(const Duration(seconds: 3)),
        idempotencyKey: 'fixture-key-c',
        operationReference: 'fixture-ref-c',
      );
      expect(consumed.status, PromotionCouponUseStatus.consumed);
      expect(consumed.discountByCurrency, {'USD': '100'});
      final consumedReplay = await service.consumeUse(
        couponUseId: second.couponUseId,
        atUtc: now.add(const Duration(seconds: 4)),
        idempotencyKey: 'fixture-key-c',
        operationReference: 'fixture-ref-c',
      );
      expect(consumedReplay.couponUseId, second.couponUseId);
      final history = await service.listUses(
        manager.accountId,
        coupon.couponId,
      );
      expect(history.map((use) => use.operationReference), [
        'fixture-ref-a',
        'fixture-ref-c',
      ]);
      expect(history.map((use) => use.status), [
        PromotionCouponUseStatus.cancelled,
        PromotionCouponUseStatus.consumed,
      ]);
      expect(history.map((use) => use.promotionVersionId), [
        promotionVersionId,
        promotionVersionId,
      ]);
      expect(history.map((use) => use.discountByCurrency), [
        {'USD': '100'},
        {'USD': '100'},
      ]);
      await expectLater(
        service.cancelUse(
          couponUseId: second.couponUseId,
          atUtc: now.add(const Duration(seconds: 5)),
          idempotencyKey: 'fixture-key-c',
          operationReference: 'fixture-ref-c',
        ),
        throwsA(isA<PromotionCouponUseTransitionException>()),
      );
      current = await service.get(manager.accountId, coupon.couponId);
      expect(current.reservedCount, 0);
      expect(current.usedCount, 1);
      expect(current.remainingUses, 0);

      final concurrentCoupon = await service.create(
        manager.accountId,
        PromotionCouponTerms(
          promotionVersionId: promotionVersionId,
          code: 'fixture-concurrent',
          enabled: true,
          startsAtUtc: now.subtract(const Duration(hours: 1)),
          endsAtUtc: now.add(const Duration(hours: 1)),
          maximumUses: 1,
        ),
      );
      final concurrent = await Future.wait([
        _captureReserve(
          competingService,
          concurrentCoupon.code,
          now,
          evaluationInput,
          'fixture-concurrent-a',
          'fixture-concurrent-ref-a',
        ),
        _captureReserve(
          service,
          concurrentCoupon.code,
          now,
          evaluationInput,
          'fixture-concurrent-b',
          'fixture-concurrent-ref-b',
        ),
      ]);
      expect(concurrent.whereType<PromotionCouponUse>(), hasLength(1));
      expect(
        concurrent.whereType<PromotionCouponExhaustedException>(),
        hasLength(1),
      );
      final concurrentState = await service.get(
        manager.accountId,
        concurrentCoupon.couponId,
      );
      expect(concurrentState.reservedCount, 1);
      expect(concurrentState.usedCount, 0);

      final unlimited = await service.create(
        manager.accountId,
        PromotionCouponTerms(
          promotionVersionId: promotionVersionId,
          code: 'fixture-unlimited',
          enabled: true,
          startsAtUtc: now.subtract(const Duration(hours: 1)),
          endsAtUtc: null,
          maximumUses: null,
        ),
      );
      expect(unlimited.remainingUses, isNull);
      expect(
        (await service.preview(
          manager.accountId,
          unlimited.code,
          now,
        )).remainingUses,
        isNull,
      );

      final disabled = await service.create(
        manager.accountId,
        PromotionCouponTerms(
          promotionVersionId: promotionVersionId,
          code: 'fixture-disabled',
          enabled: false,
          startsAtUtc: now.subtract(const Duration(hours: 1)),
          endsAtUtc: null,
          maximumUses: null,
        ),
      );
      expect(
        (await service.preview(manager.accountId, disabled.code, now)).status,
        PromotionCouponPreviewStatus.disabled,
      );
      final notStarted = await service.create(
        manager.accountId,
        PromotionCouponTerms(
          promotionVersionId: promotionVersionId,
          code: 'fixture-not-started',
          enabled: true,
          startsAtUtc: now.add(const Duration(hours: 1)),
          endsAtUtc: null,
          maximumUses: null,
        ),
      );
      expect(
        (await service.preview(manager.accountId, notStarted.code, now)).status,
        PromotionCouponPreviewStatus.notStarted,
      );
      final expired = await service.create(
        manager.accountId,
        PromotionCouponTerms(
          promotionVersionId: promotionVersionId,
          code: 'fixture-expired',
          enabled: true,
          startsAtUtc: now.subtract(const Duration(hours: 2)),
          endsAtUtc: now.subtract(const Duration(hours: 1)),
          maximumUses: null,
        ),
      );
      expect(
        (await service.preview(manager.accountId, expired.code, now)).status,
        PromotionCouponPreviewStatus.expired,
      );

      await expectLater(
        service.list(unauthorized.accountId),
        throwsA(isA<PromotionCouponAuthorizationException>()),
      );
      final beforeDeniedCreate = (await service.list(manager.accountId)).length;
      await expectLater(
        service.create(
          unauthorized.accountId,
          PromotionCouponTerms(
            promotionVersionId: promotionVersionId,
            code: 'fixture-denied',
            enabled: true,
            startsAtUtc: now,
            endsAtUtc: null,
            maximumUses: null,
          ),
        ),
        throwsA(isA<PromotionCouponAuthorizationException>()),
      );
      expect(
        (await service.list(manager.accountId)).length,
        beforeDeniedCreate,
      );
      final allowedPreview = await _httpGet(
        routeClient,
        routeServer.port,
        '/api/admin/promotions/coupons/preview?code=${coupon.code}&atUtc=${now.toIso8601String()}',
        authorized: true,
      );
      final deniedPreview = await _httpGet(
        routeClient,
        routeServer.port,
        '/api/admin/promotions/coupons/preview?code=${coupon.code}&atUtc=${now.toIso8601String()}',
      );
      expect(allowedPreview.$1, HttpStatus.ok);
      expect(allowedPreview.$2, contains('"status":"exhausted"'));
      expect(deniedPreview.$1, HttpStatus.forbidden);
      final historyResponse = await _httpGet(
        routeClient,
        routeServer.port,
        '/api/admin/promotions/coupons/${coupon.couponId}/uses',
        authorized: true,
      );
      expect(historyResponse.$1, HttpStatus.ok);
      expect(
        historyResponse.$2,
        contains('"operationReference":"fixture-ref-c"'),
      );
      expect(
        historyResponse.$2,
        contains('"discountByCurrency":{"USD":"100"}'),
      );
      for (final operation in ['reserve', 'consume', 'cancel']) {
        expect(
          await _httpPost(
            routeClient,
            routeServer.port,
            '/api/admin/promotions/coupons/${coupon.couponId}/$operation',
            authorized: true,
          ),
          HttpStatus.notFound,
        );
      }
      current = await service.get(manager.accountId, coupon.couponId);
      expect(current.reservedCount, 0);
      expect(current.usedCount, 1);
    } finally {
      routeClient?.close(force: true);
      await routeServer?.close(force: true);
      if (competingConnection != null) {
        await closePostgresConnection(competingConnection);
      }
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await closePostgresConnection(connection);
    }
  });
}

Future<(int, String)> _httpGet(
  HttpClient client,
  int port,
  String path, {
  bool authorized = false,
}) async {
  final request = await client.getUrl(
    Uri.parse('http://${InternetAddress.loopbackIPv4.address}:$port$path'),
  );
  if (authorized) {
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer fixture-manager',
    );
  }
  final response = await request.close();
  return (response.statusCode, await response.transform(utf8.decoder).join());
}

Future<int> _httpPost(
  HttpClient client,
  int port,
  String path, {
  bool authorized = false,
}) async {
  final request = await client.postUrl(
    Uri.parse('http://${InternetAddress.loopbackIPv4.address}:$port$path'),
  );
  if (authorized) {
    request.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer fixture-manager',
    );
  }
  final response = await request.close();
  await response.drain<void>();
  return response.statusCode;
}

Future<Object> _captureReserve(
  PromotionCouponService service,
  String code,
  DateTime atUtc,
  PromotionEvaluationInput input,
  String idempotencyKey,
  String operationReference,
) async {
  try {
    return await service.reserveUse(
      code: code,
      atUtc: atUtc,
      idempotencyKey: idempotencyKey,
      operationReference: operationReference,
      evaluationInput: input,
    );
  } catch (error) {
    return error;
  }
}

PromotionEvaluationInput _evaluationInput(
  DateTime atUtc,
  int storeId, {
  int price = 1000,
}) => PromotionEvaluationInput(
  atUtc: atUtc,
  lines: [
    PromotionEvaluationLineInput(
      lineKey: 'fixture-cart-line',
      productId: 100,
      storeId: storeId,
      branchId: null,
      quantity: 1,
      unitPriceMinor: BigInt.from(price),
      currency: FxCurrency.USD,
    ),
  ],
  regionKey: null,
  customerSegmentKeys: const {},
  firstOrderEvidenceByKey: const {},
  deliveryFeeQuote: null,
  fxVersions: const [],
  reportCurrency: null,
);

Future<int> _insertStore(Connection connection) async {
  final rows = await connection.execute('''
    INSERT INTO stores (name_ar,name_en,status,is_visible)
    VALUES ('متجر اختبار','T046 fixture store','open',TRUE)
    RETURNING store_id
  ''');
  return rows.single[0] as int;
}

Future<int> _insertApprovedPromotion({
  required Connection connection,
  required PromotionDefinitionRepository repository,
  required AuditEventStore audit,
  required int actorAccountId,
  required int storeId,
}) async {
  final definitionId = await repository.transaction(
    (transaction) => repository.createDefinition(
      transaction: transaction,
      actorAccountId: actorAccountId,
    ),
  );
  final now = DateTime.utc(2026, 12, 23, 12);
  final version = await repository.transaction(
    (transaction) => repository.createVersion(
      transaction: transaction,
      promotionDefinitionId: definitionId,
      versionNumber: 1,
      actorAccountId: actorAccountId,
      terms: PromotionDefinitionTerms(
        name: 'T046 fixture discount',
        kind: PromotionKind.discount,
        scopeKind: PromotionScopeKind.store,
        scopeRefId: storeId,
        valueKind: PromotionValueKind.percentage,
        valueNumerator: BigInt.from(10),
        valueDenominator: BigInt.from(100),
        valueCurrency: null,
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
        startsAtUtc: now.subtract(const Duration(hours: 1)),
        includeStart: true,
        endsAtUtc: now.add(const Duration(hours: 1)),
        includeEnd: false,
        fundingSource: PromotionFundingSource.platform,
        fundingStoreId: null,
        combinationRule: PromotionCombinationRule.combinable,
      ),
    ),
  );
  final requestAudit = await audit.append(
    actorAccountId: actorAccountId,
    operationKey: 'admin.approval.request',
    resultKey: 'success',
  );
  final approvalRows = await connection.execute(
    Sql.named('''INSERT INTO sensitive_approval_requests
      (operation_key,target_resource_key,target_record_key,requester_account_id,
       operation_parameters,status,request_audit_event_id)
      VALUES ('admin.promotions.definitions.activate',
              'promotion.definition.version',@record,@requester,
              jsonb_build_object('versionId',@versionId::BIGINT),
              'pending',@audit)
      RETURNING approval_id'''),
    parameters: {
      'record': version.promotionVersionId.toString(),
      'versionId': version.promotionVersionId,
      'requester': actorAccountId,
      'audit': requestAudit.eventId,
    },
  );
  final approvalId = approvalRows.single[0] as int;
  final reviewAudit = await audit.append(
    actorAccountId: actorAccountId,
    operationKey: 'admin.approval.review',
    resultKey: 'approved',
  );
  final executionAudit = await audit.append(
    actorAccountId: actorAccountId,
    operationKey: 'admin.promotions.definitions.activate',
    resultKey: 'success',
  );
  return repository.transaction((transaction) async {
    await repository.markPending(
      transaction: transaction,
      versionId: version.promotionVersionId,
      approvalId: approvalId,
    );
    await transaction.execute(
      Sql.named('''UPDATE sensitive_approval_requests
        SET status='approved', reviewer_account_id=@reviewer,
            reviewed_at=@reviewedAt, review_audit_event_id=@reviewAudit
        WHERE approval_id=@approvalId AND status='pending' '''),
      parameters: {
        'reviewer': actorAccountId,
        'reviewedAt': now,
        'reviewAudit': reviewAudit.eventId,
        'approvalId': approvalId,
      },
    );
    final approved = await repository.markApproved(
      transaction: transaction,
      versionId: version.promotionVersionId,
      approvalId: approvalId,
    );
    await transaction.execute(
      Sql.named('''UPDATE sensitive_approval_requests
        SET status='consumed', execution_audit_event_id=@executionAudit,
            executed_at=@executedAt
        WHERE approval_id=@approvalId AND status='approved' '''),
      parameters: {
        'executionAudit': executionAudit.eventId,
        'executedAt': now,
        'approvalId': approvalId,
      },
    );
    return approved!.promotionVersionId;
  });
}

Future<void> _grantCouponAction(
  Connection connection,
  int accountId,
  String action,
) async {
  final rows = await connection.execute(
    Sql.named(
      '''SELECT a.role_id,p.permission_id FROM accounts a
      CROSS JOIN permissions p WHERE a.account_id=@accountId
        AND p.screen_key='admin.promotions.coupons' AND p.action_key=@action''',
    ),
    parameters: {'accountId': accountId, 'action': action},
  );
  expect(rows, hasLength(1));
  await connection.execute(
    Sql.named('''INSERT INTO role_permission_grants(role_id,permission_id)
      VALUES(@roleId,@permissionId) ON CONFLICT DO NOTHING'''),
    parameters: {'roleId': rows.single[0], 'permissionId': rows.single[1]},
  );
}

Future<Connection> _connect(Map<String, String> environment) async {
  final settings = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty) {
      throw FormatException('Missing PostgreSQL setting $key.');
    }
    settings[key] = value;
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: settings['PGHOST']!,
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: settings['PGDATABASE']!,
    username: settings['PGUSER']!,
    password: settings['PGPASSWORD']!,
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}
