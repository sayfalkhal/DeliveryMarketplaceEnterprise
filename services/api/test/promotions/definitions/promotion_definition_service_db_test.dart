import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/accounts/admin/admin_account_management_service.dart';
import 'package:delivery_marketplace_api/accounts/eligibility/account_eligibility_policy.dart';
import 'package:delivery_marketplace_api/accounts/employee_credentials_repository.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/auth/otp/customer_otp_challenges.dart';
import 'package:delivery_marketplace_api/auth/otp/otp_service.dart';
import 'package:delivery_marketplace_api/auth/otp_transport/otp_transport.dart';
import 'package:delivery_marketplace_api/auth/password/password_hasher.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_policy.dart';
import 'package:delivery_marketplace_api/auth/sessions/session_service.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_policy.dart';
import 'package:delivery_marketplace_api/auth/staff/employee_authentication_service.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/http/promotions/definitions/promotion_definition_routes.dart';
import 'package:delivery_marketplace_api/http/server.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_service.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

const _staffStatus = 't044-test-staff-active';
const _customerStatus = 't044-test-customer-active';
const _otpHmacKey = 't044-test-only-otp-hmac-key-at-least-32-bytes';
const _staffRateKey = 't044-test-only-staff-rate-key-at-least-32-bytes';
const _max = '9223372036854775807';

void main() {
  test('promotion definition DB validates references, versions, approvals, and effective interval', () async {
    final settings = _connectionSettings(Platform.environment);
    final connection = await _connect(settings);
    final schema = 't044_promo_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    HttpServer? server;
    HttpClient? client;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );
      final storeA = await _insertStore(connection, 'Fixture promo store A');
      final storeB = await _insertStore(connection, 'Fixture promo store B');
      final branchA = await _insertBranch(
        connection,
        storeA,
        '+15554400001',
        'fixture-north',
      );
      final branchB = await _insertBranch(
        connection,
        storeB,
        '+15554400002',
        'fixture-south',
      );
      final category = await _insertCategory(connection);
      final productA = await _insertProduct(
        connection,
        category,
        'fixture-promo-a',
      );
      final productB = await _insertProduct(
        connection,
        category,
        'fixture-promo-b',
      );

      final accounts = AccountRepository(connection);
      final requester = await accounts.createAccount(
        roleKey: 'admin',
        status: _staffStatus,
      );
      final reviewer = await accounts.createAccount(
        roleKey: 'supervisor',
        status: _staffStatus,
      );
      final unauthorized = await accounts.createAccount(
        roleKey: 'customer',
        status: _customerStatus,
      );
      await connection.execute(
        Sql.named(
          'UPDATE accounts SET phone_number=@phone WHERE account_id=@id',
        ),
        parameters: {'phone': '+15554400003', 'id': unauthorized.accountId},
      );
      for (final action in ['view', 'add', 'edit']) {
        await _grantPromotion(connection, requester.accountId, action);
      }
      await _grantApproval(connection, reviewer.accountId);
      final auditEvents = AuditEventStore(connection);
      final customerPolicy = AccountEligibilityPolicy.fromEnvironment(const {
        'CUSTOMER_ELIGIBLE_STATUS_KEYS': _customerStatus,
      });
      final employeePolicy = EmployeeAuthenticationPolicy.fromEnvironment(
        const {
          'EMPLOYEE_ELIGIBLE_STATUS_KEYS': _staffStatus,
          'STAFF_LOGIN_MAX_ATTEMPTS': '4',
          'STAFF_LOGIN_WINDOW_SECONDS': '900',
          'STAFF_LOGIN_RATE_LIMIT_KEY': _staffRateKey,
        },
      );
      final sessions = SessionService(
        connection: connection,
        auditEvents: auditEvents,
        policy: SessionPolicy.fromEnvironment(const {
          'SESSION_TTL_SECONDS': '600',
        }),
        customerEligibilityPolicy: customerPolicy,
        employeeEligibilityPolicy: employeePolicy,
      );
      final employeeSession = (await sessions.createEmployeeSession(
        accountId: requester.accountId,
      ))!;
      final customerSession = (await sessions.createSession(
        customer: VerifiedCustomerPhone(
          accountId: unauthorized.accountId,
          phoneNumber: '+15554400003',
        ),
      ))!;
      final approvals = SensitiveApprovalService(
        connection: connection,
        policy: DatabaseApprovalPolicy(
          connection: connection,
          eligibleStatusKeys: const {_staffStatus},
          accountResourceKey: 't044.unused.account-resource',
          accountScreenKey: 't044.unused.accounts',
        ),
        auditEvents: auditEvents,
      );
      final repository = PromotionDefinitionRepository(connection);
      final service = PromotionDefinitionService(
        repository: repository,
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
        approvals: approvals,
      );
      final start = DateTime.utc(2026, 12, 23, 10);
      server = await _startApi(
        connection: connection,
        sessions: sessions,
        auditEvents: auditEvents,
        customerPolicy: customerPolicy,
        employeePolicy: employeePolicy,
        approvals: approvals,
        promotionService: service,
      );
      client = HttpClient();
      final versionsPath = '/api/admin/promotions/definitions/versions';
      expect(
        (await _send(
          client,
          server.port,
          'GET',
          versionsPath,
          null,
        )).statusCode,
        HttpStatus.unauthorized,
      );
      expect(
        (await _send(
          client,
          server.port,
          'GET',
          versionsPath,
          customerSession.token,
        )).statusCode,
        HttpStatus.unauthorized,
      );
      final effectivePath = '/api/admin/promotions/definitions/effective';
      expect(
        (await _send(
          client,
          server.port,
          'GET',
          effectivePath,
          employeeSession.token,
        )).statusCode,
        HttpStatus.badRequest,
      );
      expect(
        (await _send(
          client,
          server.port,
          'GET',
          '$effectivePath?atUtc=2026-12-23T10:00:00',
          employeeSession.token,
        )).statusCode,
        HttpStatus.badRequest,
      );
      final invalidHttpBody = await _send(
        client,
        server.port,
        'POST',
        versionsPath,
        employeeSession.token,
        body: {..._httpTermsBody(storeA, start), 'untrustedField': true},
      );
      expect(invalidHttpBody.statusCode, HttpStatus.badRequest);
      final numericHttpBigInt = await _send(
        client,
        server.port,
        'POST',
        versionsPath,
        employeeSession.token,
        body: {..._httpTermsBody(storeA, start), 'valueNumerator': 15},
      );
      expect(numericHttpBigInt.statusCode, HttpStatus.badRequest);
      final validHttpCreate = await _send(
        client,
        server.port,
        'POST',
        versionsPath,
        employeeSession.token,
        body: _httpTermsBody(storeA, start),
      );
      expect(validHttpCreate.statusCode, HttpStatus.created);
      expect(validHttpCreate.cacheControl, 'no-store');
      expect(
        ((validHttpCreate.jsonBody['version'] as Map)['valueNumerator']),
        '15',
      );
      final versionList = await _send(
        client,
        server.port,
        'GET',
        versionsPath,
        employeeSession.token,
      );
      expect(versionList.statusCode, HttpStatus.ok);
      expect(versionList.cacheControl, 'no-store');
      final percentage = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          scopeKind: PromotionScopeKind.product,
          scopeRefId: productA,
          valueKind: PromotionValueKind.percentage,
          valueNumerator: BigInt.parse(_max),
          valueDenominator: BigInt.one,
          startsAtUtc: start,
        ),
      );
      expect(percentage.scopeKind, PromotionScopeKind.product);
      expect(percentage.scopeRefId, productA);
      expect(percentage.valueNumerator, BigInt.parse(_max));
      expect(percentage.valueCurrency, isNull);
      expect(
        await _hasScope(
          connection,
          requester.accountId,
          percentage.promotionVersionId,
        ),
        isTrue,
      );

      final fixed = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          scopeKind: PromotionScopeKind.store,
          scopeRefId: storeA,
          valueKind: PromotionValueKind.fixed,
          valueNumerator: BigInt.parse(_max),
          valueDenominator: BigInt.one,
          valueCurrency: FxCurrency.LBP,
          startsAtUtc: start,
          fundingSource: PromotionFundingSource.store,
          fundingStoreId: storeA,
        ),
      );
      expect(fixed.scopeKind, PromotionScopeKind.store);
      expect(fixed.valueCurrency, FxCurrency.LBP);
      expect(fixed.valueNumerator, BigInt.parse(_max));

      final branch = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          scopeKind: PromotionScopeKind.branch,
          scopeRefId: branchA,
          valueKind: PromotionValueKind.fixed,
          valueNumerator: BigInt.from(250),
          valueDenominator: BigInt.one,
          valueCurrency: FxCurrency.USD,
          startsAtUtc: start,
          regionKey: 'fixture-north',
          customerSegmentKeys: const ['fixture-segment-a', 'fixture-segment-b'],
          minimumOrderMinor: BigInt.from(1000),
          minimumOrderCurrency: FxCurrency.USD,
          firstOrderEligibilityKey: 'fixture-first-order-v2',
        ),
      );
      expect(branch.scopeKind, PromotionScopeKind.branch);
      expect(branch.scopeRefId, branchA);
      expect(branch.regionKey, 'fixture-north');
      expect(branch.customerSegmentKeys, [
        'fixture-segment-a',
        'fixture-segment-b',
      ]);

      final buyGet = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          kind: PromotionKind.buyXGetY,
          scopeKind: PromotionScopeKind.store,
          scopeRefId: storeA,
          valueKind: null,
          valueNumerator: null,
          valueDenominator: null,
          valueCurrency: null,
          valueRoundingMode: null,
          buyProductId: productA,
          buyQuantity: 2,
          getProductId: productB,
          getQuantity: 1,
          benefitKind: PromotionBenefitKind.fixed,
          benefitNumerator: BigInt.from(500),
          benefitDenominator: BigInt.one,
          benefitCurrency: FxCurrency.USD,
          benefitRoundingMode: FxRoundingMode.halfEven,
          startsAtUtc: start,
        ),
      );
      expect(buyGet.buyProductId, productA);
      expect(buyGet.buyQuantity, 2);
      expect(buyGet.getProductId, productB);
      expect(buyGet.getQuantity, 1);
      expect(buyGet.benefitKind, PromotionBenefitKind.fixed);

      final freeDelivery = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          kind: PromotionKind.freeDelivery,
          scopeKind: PromotionScopeKind.store,
          scopeRefId: storeA,
          valueKind: null,
          valueNumerator: null,
          valueDenominator: null,
          valueCurrency: null,
          valueRoundingMode: null,
          startsAtUtc: start,
          fundingSource: PromotionFundingSource.store,
          fundingStoreId: storeB,
        ),
      );
      expect(freeDelivery.kind, PromotionKind.freeDelivery);
      expect(freeDelivery.valueNumerator, isNull);
      expect(freeDelivery.benefitNumerator, isNull);
      expect(freeDelivery.fundingStoreId, storeB);

      final invalidScope = await _capture(
        () => service.createVersion(
          actorAccountId: requester.accountId,
          terms: _terms(scopeRefId: 9999999, startsAtUtc: start),
        ),
      );
      expect(invalidScope, isA<PromotionDefinitionValidationException>());
      final invalidBuyRef = await _capture(
        () => service.createVersion(
          actorAccountId: requester.accountId,
          terms: _terms(
            kind: PromotionKind.buyXGetY,
            valueKind: null,
            valueNumerator: null,
            valueDenominator: null,
            valueCurrency: null,
            valueRoundingMode: null,
            buyProductId: 9999999,
            buyQuantity: 2,
            getProductId: productB,
            getQuantity: 1,
            benefitKind: PromotionBenefitKind.free,
            benefitNumerator: null,
            benefitDenominator: null,
            benefitCurrency: null,
            benefitRoundingMode: null,
            startsAtUtc: start,
          ),
        ),
      );
      expect(invalidBuyRef, isA<PromotionDefinitionValidationException>());
      final invalidFundingStore = await _capture(
        () => service.createVersion(
          actorAccountId: requester.accountId,
          terms: _terms(
            startsAtUtc: start,
            fundingSource: PromotionFundingSource.store,
            fundingStoreId: 9999999,
          ),
        ),
      );
      expect(
        invalidFundingStore,
        isA<PromotionDefinitionValidationException>(),
      );
      final invalidRegion = await _capture(
        () => service.createVersion(
          actorAccountId: requester.accountId,
          terms: _terms(startsAtUtc: start, regionKey: 'fixture-no-region'),
        ),
      );
      expect(invalidRegion, isA<PromotionDefinitionValidationException>());
      final invalidRange = await _capture(
        () => service.createVersion(
          actorAccountId: requester.accountId,
          terms: _terms(
            startsAtUtc: start,
            valueNumerator: BigInt.parse(_max) + BigInt.one,
          ),
        ),
      );
      expect(invalidRange, isA<PromotionDefinitionValidationException>());
      final rawDefinitionRows = await connection.execute(
        Sql.named('''INSERT INTO promotion_definitions(created_by_account_id)
          VALUES(@actor) RETURNING promotion_definition_id'''),
        parameters: {'actor': requester.accountId},
      );
      final rawDefinitionId = rawDefinitionRows.single[0] as int;
      expect(
        await _tryMutationSql(
          connection,
          Sql.named('''INSERT INTO promotion_definition_versions (
            promotion_definition_id, version_number, name, kind, scope_kind,
            scope_ref_id, value_kind, value_numerator, value_denominator,
            value_currency, value_rounding_mode, buy_product_id, buy_quantity,
            get_product_id, get_quantity, benefit_kind, benefit_numerator,
            benefit_denominator, benefit_currency, benefit_rounding_mode,
            enabled, first_order_eligibility_key, region_key,
            customer_segment_keys, minimum_order_minor, minimum_order_currency,
            starts_at, include_start, ends_at, include_end, funding_source,
            funding_store_id, combination_rule, state, approval_id,
            created_by_account_id
          ) VALUES (
            @definitionId, 1, 'Fixture NULL fixed benefit denominator', 'buyXGetY',
            'store', @storeId, NULL, NULL, NULL, NULL, NULL, @buyProduct, 2,
            @getProduct, 1, 'fixed', '500', NULL, 'USD', 'halfUp', TRUE,
            NULL, NULL, '[]'::JSONB, NULL, NULL, @startsAt, TRUE, NULL, NULL,
            'platform', NULL, 'nonCombinable', 'draft', NULL, @actor
          )'''),
          {
            'definitionId': rawDefinitionId,
            'storeId': storeA,
            'buyProduct': productA,
            'getProduct': productB,
            'startsAt': start,
            'actor': requester.accountId,
          },
        ),
        isFalse,
      );
      final invalidInterval = await _capture(
        () => service.createVersion(
          actorAccountId: requester.accountId,
          terms: _terms(
            startsAtUtc: start,
            endsAtUtc: start,
            includeStart: true,
            includeEnd: false,
          ),
        ),
      );
      expect(invalidInterval, isA<PromotionDefinitionValidationException>());
      final duplicateSegments = await _capture(
        () => service.createVersion(
          actorAccountId: requester.accountId,
          terms: _terms(
            startsAtUtc: start,
            customerSegmentKeys: const ['fixture-segment', 'fixture-segment'],
          ),
        ),
      );
      expect(duplicateSegments, isA<PromotionDefinitionValidationException>());

      final approvalVersion = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          scopeKind: PromotionScopeKind.branch,
          scopeRefId: branchB,
          startsAtUtc: start,
          endsAtUtc: start.add(const Duration(hours: 1)),
          includeEnd: false,
        ),
      );
      final pending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: approvalVersion.promotionVersionId,
      );
      expect(pending.state, PromotionState.pending);
      expect(
        await _capture(
          () => approvals.review(
            reviewerAccountId: requester.accountId,
            approvalId: pending.approvalId!,
            approve: true,
          ),
        ),
        isA<ApprovalAuthorizationException>(),
      );
      expect(
        await _capture(
          () => approvals.review(
            reviewerAccountId: reviewer.accountId,
            approvalId: pending.approvalId!,
            approve: true,
          ),
        ),
        isA<ApprovalAuthorizationException>(),
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        approvalVersion.promotionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: pending.approvalId!,
        approve: true,
      );
      final approved = await service.activate(
        actorAccountId: requester.accountId,
        versionId: approvalVersion.promotionVersionId,
        approvalId: pending.approvalId!,
      );
      expect(approved.state, PromotionState.approved);
      expect(await _state(connection, approved.promotionVersionId), 'approved');
      expect(await _approvalState(connection, pending.approvalId!), 'consumed');
      final effectiveHttp = await _send(
        client,
        server.port,
        'GET',
        '/api/admin/promotions/definitions/effective?atUtc=${start.toIso8601String()}',
        employeeSession.token,
      );
      expect(effectiveHttp.statusCode, HttpStatus.ok);
      expect(effectiveHttp.cacheControl, 'no-store');
      expect(
        (effectiveHttp.jsonBody['versions'] as List)
            .cast<Map<String, dynamic>>()
            .any(
              (item) =>
                  item['promotionVersionId'] == approved.promotionVersionId,
            ),
        isTrue,
      );
      expect(
        await _tryMutation(
          connection,
          "UPDATE promotion_definition_versions SET name='mutated' WHERE promotion_version_id=${approved.promotionVersionId}",
        ),
        isFalse,
      );
      expect(
        await _tryMutation(
          connection,
          'TRUNCATE promotion_definition_versions',
        ),
        isFalse,
      );
      final rejectedVersion = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          kind: PromotionKind.freeDelivery,
          scopeKind: PromotionScopeKind.branch,
          scopeRefId: branchB,
          valueKind: null,
          valueNumerator: null,
          valueDenominator: null,
          valueCurrency: null,
          valueRoundingMode: null,
          startsAtUtc: start,
        ),
      );
      final rejectedPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: rejectedVersion.promotionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        rejectedVersion.promotionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: rejectedPending.approvalId!,
        approve: false,
      );
      expect(
        await _state(connection, rejectedVersion.promotionVersionId),
        'rejected',
      );
      expect(
        await _approvalState(connection, rejectedPending.approvalId!),
        'rejected',
      );
      expect(
        await _capture(
          () => service.activate(
            actorAccountId: requester.accountId,
            versionId: rejectedVersion.promotionVersionId,
            approvalId: rejectedPending.approvalId!,
          ),
        ),
        isA<PromotionDefinitionConflictException>(),
      );

      final disabled = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          scopeKind: PromotionScopeKind.product,
          scopeRefId: productB,
          startsAtUtc: start,
          enabled: false,
        ),
      );
      final disabledPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: disabled.promotionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        disabled.promotionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: disabledPending.approvalId!,
        approve: true,
      );
      await service.activate(
        actorAccountId: requester.accountId,
        versionId: disabled.promotionVersionId,
        approvalId: disabledPending.approvalId!,
      );

      final exclusiveStart = await service.createVersion(
        actorAccountId: requester.accountId,
        terms: _terms(
          scopeKind: PromotionScopeKind.branch,
          scopeRefId: branchA,
          startsAtUtc: start,
          includeStart: false,
          endsAtUtc: start.add(const Duration(hours: 1)),
          includeEnd: true,
        ),
      );
      final exclusiveStartPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: exclusiveStart.promotionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        exclusiveStart.promotionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: exclusiveStartPending.approvalId!,
        approve: true,
      );
      await service.activate(
        actorAccountId: requester.accountId,
        versionId: exclusiveStart.promotionVersionId,
        approvalId: exclusiveStartPending.approvalId!,
      );

      final appended = await service.appendVersion(
        actorAccountId: requester.accountId,
        promotionDefinitionId: approved.promotionDefinitionId,
        terms: _terms(
          kind: PromotionKind.discountedDelivery,
          scopeKind: PromotionScopeKind.branch,
          scopeRefId: branchB,
          valueKind: PromotionValueKind.percentage,
          valueNumerator: BigInt.from(50),
          valueDenominator: BigInt.from(100),
          valueCurrency: null,
          startsAtUtc: start.add(const Duration(days: 1)),
          endsAtUtc: start.add(const Duration(days: 2)),
          includeEnd: false,
        ),
      );
      expect(appended.promotionDefinitionId, approved.promotionDefinitionId);
      expect(appended.versionNumber, 2);
      expect(appended.promotionVersionId, isNot(approved.promotionVersionId));
      expect(await _state(connection, approved.promotionVersionId), 'approved');
      expect(appended.state, PromotionState.draft);
      final appendedPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: appended.promotionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        appended.promotionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: appendedPending.approvalId!,
        approve: true,
      );
      final appendedApproved = await service.activate(
        actorAccountId: requester.accountId,
        versionId: appended.promotionVersionId,
        approvalId: appendedPending.approvalId!,
      );
      expect(appendedApproved.state, PromotionState.approved);

      final concurrentAppends = await Future.wait([
        _attempt(
          () => service.appendVersion(
            actorAccountId: requester.accountId,
            promotionDefinitionId: approved.promotionDefinitionId,
            terms: _terms(
              scopeKind: PromotionScopeKind.branch,
              scopeRefId: branchB,
              startsAtUtc: start.add(const Duration(days: 2)),
            ),
          ),
        ),
        _attempt(
          () => service.appendVersion(
            actorAccountId: requester.accountId,
            promotionDefinitionId: approved.promotionDefinitionId,
            terms: _terms(
              scopeKind: PromotionScopeKind.branch,
              scopeRefId: branchB,
              startsAtUtc: start.add(const Duration(days: 2)),
            ),
          ),
        ),
      ]);
      final concurrentWinner = concurrentAppends
          .whereType<PromotionDefinitionVersion>()
          .single;
      final concurrentLoser = concurrentAppends
          .whereType<PromotionDefinitionConflictException>()
          .single;
      expect(concurrentLoser, isA<PromotionDefinitionConflictException>());
      expect(concurrentWinner.versionNumber, 3);
      final concurrentPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: concurrentWinner.promotionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        concurrentWinner.promotionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: concurrentPending.approvalId!,
        approve: true,
      );
      final concurrentApproved = await service.activate(
        actorAccountId: requester.accountId,
        versionId: concurrentWinner.promotionVersionId,
        approvalId: concurrentPending.approvalId!,
      );
      expect(concurrentApproved.state, PromotionState.approved);

      final overlappingVersion = await service.appendVersion(
        actorAccountId: requester.accountId,
        promotionDefinitionId: approved.promotionDefinitionId,
        terms: _terms(
          kind: PromotionKind.discount,
          scopeKind: PromotionScopeKind.branch,
          scopeRefId: branchB,
          startsAtUtc: start.add(const Duration(days: 1)),
          valueNumerator: BigInt.from(25),
          valueDenominator: BigInt.from(100),
        ),
      );
      expect(overlappingVersion.versionNumber, 4);
      final overlappingPending = await service.requestApproval(
        actorAccountId: requester.accountId,
        versionId: overlappingVersion.promotionVersionId,
      );
      await _insertScope(
        connection,
        reviewer.accountId,
        overlappingVersion.promotionVersionId,
      );
      await approvals.review(
        reviewerAccountId: reviewer.accountId,
        approvalId: overlappingPending.approvalId!,
        approve: true,
      );
      expect(
        await _capture(
          () => service.activate(
            actorAccountId: requester.accountId,
            versionId: overlappingVersion.promotionVersionId,
            approvalId: overlappingPending.approvalId!,
          ),
        ),
        isA<PromotionDefinitionConflictException>(),
      );
      expect(
        await _state(connection, appendedApproved.promotionVersionId),
        'approved',
      );
      expect(
        await _state(connection, overlappingVersion.promotionVersionId),
        'pending',
      );
      expect(
        await _approvalState(connection, overlappingPending.approvalId!),
        'approved',
      );

      final effectiveAtStart = await service.listEffective(
        actorAccountId: requester.accountId,
        atUtc: start,
      );
      expect(
        effectiveAtStart.map((item) => item.promotionVersionId),
        contains(approved.promotionVersionId),
      );
      final beforeEnd = await service.listEffective(
        actorAccountId: requester.accountId,
        atUtc: start.add(const Duration(minutes: 59)),
      );
      expect(
        beforeEnd.map((item) => item.promotionVersionId),
        contains(approved.promotionVersionId),
      );
      final atExclusiveEnd = await service.listEffective(
        actorAccountId: requester.accountId,
        atUtc: start.add(const Duration(hours: 1)),
      );
      expect(
        atExclusiveEnd.map((item) => item.promotionVersionId),
        isNot(contains(approved.promotionVersionId)),
      );
      expect(
        effectiveAtStart.map((item) => item.promotionVersionId),
        isNot(contains(exclusiveStart.promotionVersionId)),
      );
      expect(
        atExclusiveEnd.map((item) => item.promotionVersionId),
        contains(exclusiveStart.promotionVersionId),
      );
      expect(
        effectiveAtStart.map((item) => item.promotionVersionId),
        isNot(contains(disabled.promotionVersionId)),
      );
      expect(
        await _capture(
          () => service.listEffective(
            actorAccountId: requester.accountId,
            atUtc: start.toLocal(),
          ),
        ),
        isA<PromotionDefinitionValidationException>(),
      );
      expect(await _hasTable(connection, 'ledger_entries'), isFalse);
      expect(
        await _capture(
          () => service.list(actorAccountId: unauthorized.accountId),
        ),
        isA<PromotionDefinitionAuthorizationException>(),
      );
    } finally {
      client?.close(force: true);
      await server?.close(force: true);
      await connection.close();
      if (schemaCreated) {
        final cleanup = await _connect(settings);
        try {
          await cleanup.execute('DROP SCHEMA "$schema" CASCADE');
        } finally {
          await cleanup.close();
        }
      }
    }
  });
}

_Settings _connectionSettings(Map<String, String> env) {
  const keys = ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD'];
  final missing = keys.where((key) => (env[key] ?? '').trim().isEmpty);
  if (missing.isNotEmpty)
    throw FormatException('Missing PostgreSQL settings: ${missing.join(', ')}');
  return _Settings(
    env['PGHOST']!,
    int.tryParse(env['PGPORT'] ?? '5432') ?? 5432,
    env['PGDATABASE']!,
    env['PGUSER']!,
    env['PGPASSWORD']!,
  );
}

Future<Connection> _connect(_Settings s) => openPostgresConnection(
  host: s.host,
  port: s.port,
  database: s.database,
  username: s.username,
  password: s.password,
  sslMode: SslMode.disable,
);

Future<int> _insertStore(Connection c, String name) async {
  final rows = await c.execute(
    Sql.named('''INSERT INTO stores
    (name_en,name_ar,status,is_visible) VALUES (@name,@name,'open',TRUE)
    RETURNING store_id'''),
    parameters: {'name': name},
  );
  return rows.single[0] as int;
}

Future<int> _insertBranch(
  Connection c,
  int storeId,
  String phone,
  String zone,
) async {
  final rows = await c.execute(
    Sql.named('''INSERT INTO store_branches
    (store_id,address,latitude,longitude,phone,opening_hours,delivery_zone,is_visible)
    VALUES (@storeId,'Fixture address',0,0,@phone,'Fixture hours',@zone,TRUE)
    RETURNING branch_id'''),
    parameters: {'storeId': storeId, 'phone': phone, 'zone': zone},
  );
  return rows.single[0] as int;
}

Future<int> _insertCategory(Connection c) async {
  final rows = await c.execute(
    "INSERT INTO catalog_categories (name_ar,name_en) VALUES ('تصنيف اختبار','Fixture Category') RETURNING category_id",
  );
  return rows.single[0] as int;
}

Future<int> _insertProduct(Connection c, int categoryId, String suffix) async {
  final rows = await c.execute(
    Sql.named('''INSERT INTO catalog_products
    (name_ar,name_en,barcode,internal_code,category_id)
    VALUES (@name,@name,@barcode,@code,@category) RETURNING product_id'''),
    parameters: {
      'name': 'Fixture product $suffix',
      'barcode': 'fixture-$suffix-barcode',
      'code': 'fixture-$suffix-code',
      'category': categoryId,
    },
  );
  return rows.single[0] as int;
}

Future<void> _grantPromotion(Connection c, int accountId, String action) async {
  final rows = await c.execute(
    Sql.named('''SELECT a.role_id,p.permission_id
    FROM accounts a CROSS JOIN permissions p WHERE a.account_id=@id
      AND p.screen_key=@screen AND p.action_key=@action'''),
    parameters: {
      'id': accountId,
      'screen': PromotionDefinitionService.screenKey,
      'action': action,
    },
  );
  expect(rows, hasLength(1));
  await c.execute(
    Sql.named('''INSERT INTO role_permission_grants(role_id,permission_id)
    VALUES(@role,@permission) ON CONFLICT DO NOTHING'''),
    parameters: {'role': rows.single[0], 'permission': rows.single[1]},
  );
}

Future<void> _grantApproval(Connection c, int accountId) async {
  final rows = await c.execute(
    Sql.named(
      '''SELECT a.role_id,p.permission_id FROM accounts a
    CROSS JOIN permissions p WHERE a.account_id=@id AND p.screen_key=@screen AND p.action_key=@action''',
    ),
    parameters: {
      'id': accountId,
      'screen': DatabaseApprovalPolicy.approvalScreenKey,
      'action': DatabaseApprovalPolicy.approvalActionKey,
    },
  );
  expect(rows, hasLength(1));
  await c.execute(
    Sql.named('''INSERT INTO role_permission_grants(role_id,permission_id)
    VALUES(@role,@permission) ON CONFLICT DO NOTHING'''),
    parameters: {'role': rows.single[0], 'permission': rows.single[1]},
  );
}

Future<void> _insertScope(
  Connection c,
  int accountId,
  int versionId,
) => c.execute(
  Sql.named(
    '''INSERT INTO account_resource_scopes(account_id,resource_key,record_key)
    VALUES(@account,@resource,@record) ON CONFLICT DO NOTHING''',
  ),
  parameters: {
    'account': accountId,
    'resource': PromotionDefinitionRepository.resourceKey,
    'record': versionId.toString(),
  },
);

Future<bool> _hasScope(Connection c, int accountId, int id) async {
  final rows = await c.execute(
    Sql.named(
      '''SELECT 1 FROM account_resource_scopes
    WHERE account_id=@account AND resource_key=@resource AND record_key=@record''',
    ),
    parameters: {
      'account': accountId,
      'resource': PromotionDefinitionRepository.resourceKey,
      'record': id.toString(),
    },
  );
  return rows.isNotEmpty;
}

Future<bool> _hasTable(Connection c, String table) async {
  final rows = await c.execute(
    Sql.named('''SELECT 1 FROM information_schema.tables
    WHERE table_schema=current_schema() AND table_name=@table'''),
    parameters: {'table': table},
  );
  return rows.isNotEmpty;
}

Future<String?> _state(Connection c, int id) async {
  final rows = await c.execute(
    Sql.named('''SELECT state FROM promotion_definition_versions
    WHERE promotion_version_id=@id'''),
    parameters: {'id': id},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<String?> _approvalState(Connection c, int id) async {
  final rows = await c.execute(
    Sql.named('''SELECT status FROM sensitive_approval_requests
    WHERE approval_id=@id'''),
    parameters: {'id': id},
  );
  return rows.isEmpty ? null : rows.single[0] as String;
}

Future<bool> _tryMutation(Connection c, String sql) async {
  try {
    await c.execute(sql);
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> _tryMutationSql(
  Connection c,
  Sql sql,
  Map<String, Object?> parameters,
) async {
  try {
    await c.execute(sql, parameters: parameters);
    return true;
  } catch (_) {
    return false;
  }
}

Future<Object?> _capture<T>(Future<T> Function() action) async {
  try {
    await action();
    return null;
  } catch (error) {
    return error;
  }
}

Future<Object?> _attempt<T>(Future<T> Function() action) async {
  try {
    return await action();
  } catch (error) {
    return error;
  }
}

PromotionDefinitionTerms _terms({
  String name = 'Fixture promotion',
  PromotionKind kind = PromotionKind.discount,
  PromotionScopeKind scopeKind = PromotionScopeKind.product,
  int scopeRefId = 101,
  PromotionValueKind? valueKind = PromotionValueKind.percentage,
  BigInt? valueNumerator,
  BigInt? valueDenominator,
  FxCurrency? valueCurrency,
  FxRoundingMode? valueRoundingMode = FxRoundingMode.halfUp,
  int? buyProductId,
  int? buyQuantity,
  int? getProductId,
  int? getQuantity,
  PromotionBenefitKind? benefitKind,
  BigInt? benefitNumerator,
  BigInt? benefitDenominator,
  FxCurrency? benefitCurrency,
  FxRoundingMode? benefitRoundingMode,
  bool enabled = true,
  String? firstOrderEligibilityKey,
  String? regionKey,
  List<String> customerSegmentKeys = const [],
  BigInt? minimumOrderMinor,
  FxCurrency? minimumOrderCurrency,
  DateTime? startsAtUtc,
  bool includeStart = true,
  DateTime? endsAtUtc,
  bool? includeEnd,
  PromotionFundingSource fundingSource = PromotionFundingSource.platform,
  int? fundingStoreId,
  PromotionCombinationRule combinationRule =
      PromotionCombinationRule.nonCombinable,
}) => PromotionDefinitionTerms(
  name: name,
  kind: kind,
  scopeKind: scopeKind,
  scopeRefId: scopeRefId,
  valueKind: valueKind,
  valueNumerator:
      valueNumerator ??
      (kind == PromotionKind.discount ||
              kind == PromotionKind.discountedDelivery
          ? BigInt.from(15)
          : null),
  valueDenominator:
      valueDenominator ??
      (kind == PromotionKind.discount ||
              kind == PromotionKind.discountedDelivery
          ? BigInt.from(100)
          : null),
  valueCurrency: valueCurrency,
  valueRoundingMode: valueRoundingMode,
  buyProductId: buyProductId,
  buyQuantity: buyQuantity,
  getProductId: getProductId,
  getQuantity: getQuantity,
  benefitKind: benefitKind,
  benefitNumerator: benefitNumerator,
  benefitDenominator: benefitDenominator,
  benefitCurrency: benefitCurrency,
  benefitRoundingMode: benefitRoundingMode,
  enabled: enabled,
  firstOrderEligibilityKey: firstOrderEligibilityKey,
  regionKey: regionKey,
  customerSegmentKeys: customerSegmentKeys,
  minimumOrderMinor: minimumOrderMinor,
  minimumOrderCurrency: minimumOrderCurrency,
  startsAtUtc: startsAtUtc ?? DateTime.utc(2026, 12, 23),
  includeStart: includeStart,
  endsAtUtc: endsAtUtc,
  includeEnd: includeEnd,
  fundingSource: fundingSource,
  fundingStoreId: fundingStoreId,
  combinationRule: combinationRule,
);

class _Settings {
  const _Settings(
    this.host,
    this.port,
    this.database,
    this.username,
    this.password,
  );
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
}

Map<String, Object?> _httpTermsBody(int storeId, DateTime startsAt) => {
  'name': 'Fixture HTTP promotion',
  'kind': 'discount',
  'scopeKind': 'store',
  'scopeRefId': storeId,
  'valueKind': 'percentage',
  'valueNumerator': '15',
  'valueDenominator': '100',
  'valueCurrency': null,
  'valueRoundingMode': 'halfUp',
  'buyProductId': null,
  'buyQuantity': null,
  'getProductId': null,
  'getQuantity': null,
  'benefitKind': null,
  'benefitNumerator': null,
  'benefitDenominator': null,
  'benefitCurrency': null,
  'benefitRoundingMode': null,
  'enabled': true,
  'firstOrderEligibilityKey': null,
  'regionKey': null,
  'customerSegmentKeys': <String>[],
  'minimumOrderMinor': null,
  'minimumOrderCurrency': null,
  'startsAtUtc': startsAt.toIso8601String(),
  'includeStart': true,
  'endsAtUtc': null,
  'includeEnd': null,
  'fundingSource': 'platform',
  'fundingStoreId': null,
  'combinationRule': 'nonCombinable',
};

Future<HttpServer> _startApi({
  required Connection connection,
  required SessionService sessions,
  required AuditEventStore auditEvents,
  required AccountEligibilityPolicy customerPolicy,
  required EmployeeAuthenticationPolicy employeePolicy,
  required SensitiveApprovalService approvals,
  required PromotionDefinitionService promotionService,
}) async {
  final authorization = AuthorizationService(
    AuthorizationRepository(connection),
  );
  final credentials = EmployeeCredentialsRepository(connection);
  final employeeAuth = EmployeeAuthenticationService(
    auditEvents: auditEvents,
    credentials: credentials,
    passwordHasher: Argon2idPasswordHasher(),
    policy: employeePolicy,
    sessions: sessions,
    clock: DateTime.now,
  );
  final adminAccounts = AdminAccountManagementService(
    connection: connection,
    auditEventStore: auditEvents,
    authorization: authorization,
    employeeCredentialsRepository: credentials,
    employeeAuthenticationPolicy: employeePolicy,
    passwordHasher: Argon2idPasswordHasher(),
    roleScreenKey: 't044.unused.roles',
    roleResourceKey: 't044.unused.role-resource',
    accountScreenKey: 't044.unused.accounts',
    accountResourceKey: 't044.unused.account-resource',
    sensitiveApprovalService: approvals,
  );
  final customerOtp = CustomerOtpService(
    auditEvents: auditEvents,
    challenges: CustomerOtpChallenges(
      connection: connection,
      auditEvents: auditEvents,
      hmacKey: utf8.encode(_otpHmacKey),
      eligibilityPolicy: customerPolicy,
      now: DateTime.now,
    ),
    transport: _NoopOtpTransport(),
    policy: OtpPolicy.fromEnvironment(const {
      'OTP_VALIDITY_SECONDS': '120',
      'OTP_MAX_ATTEMPTS': '3',
      'OTP_CODE_LENGTH': '6',
      'OTP_RESEND_WINDOW_SECONDS': '600',
      'OTP_RESEND_MAX_REQUESTS': '5',
    }),
    codeGenerator: _FixedOtpCodeGenerator(),
  );
  return startApiServer(
    customerOtpService: customerOtp,
    sessionService: sessions,
    employeeAuthenticationService: employeeAuth,
    adminAccountManagementService: adminAccounts,
    sensitiveApprovalService: approvals,
    promotionDefinitionRoutes: PromotionDefinitionRoutes(promotionService),
    allowInsecureHttpForTests: true,
    address: InternetAddress.loopbackIPv4,
    port: 0,
  );
}

Future<_HttpResult> _send(
  HttpClient client,
  int port,
  String method,
  String path,
  String? token, {
  Map<String, Object?>? body,
}) async {
  final request = await client.openUrl(
    method,
    Uri.parse('http://127.0.0.1:$port$path'),
  );
  if (token != null) {
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
  }
  if (body != null) {
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(body));
  }
  final response = await request.close();
  final bodyText = await utf8.decoder.bind(response).join();
  final decoded = bodyText.isEmpty ? null : jsonDecode(bodyText);
  return _HttpResult(
    response.statusCode,
    decoded is Map<String, dynamic> ? decoded : const <String, dynamic>{},
    response.headers.value(HttpHeaders.cacheControlHeader),
  );
}

final class _HttpResult {
  const _HttpResult(this.statusCode, this.jsonBody, this.cacheControl);
  final int statusCode;
  final Map<String, dynamic> jsonBody;
  final String? cacheControl;
}

final class _NoopOtpTransport implements OtpTransport {
  @override
  Future<void> sendCode({
    required String phoneNumber,
    required String code,
  }) async {}
}

final class _FixedOtpCodeGenerator implements OtpCodeGenerator {
  @override
  String generate({required int length}) => List.filled(length, '1').join();
}
