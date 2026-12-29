import 'dart:io';

import 'package:delivery_marketplace_api/accounts/account_repository.dart';
import 'package:delivery_marketplace_api/approvals/database_approval_policy.dart';
import 'package:delivery_marketplace_api/approvals/sensitive_approval_service.dart';
import 'package:delivery_marketplace_api/audit/audit_event_store.dart';
import 'package:delivery_marketplace_api/authorization/authorization_repository.dart';
import 'package:delivery_marketplace_api/authorization/authorization_service.dart';
import 'package:delivery_marketplace_api/database/migrations/runner.dart';
import 'package:delivery_marketplace_api/database/postgres.dart';
import 'package:delivery_marketplace_api/pricing/money/fx_money_policy.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_context_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/postgres_quote_source_provider.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_models.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_repository.dart';
import 'package:delivery_marketplace_api/pricing/quotes/quote_service.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_models.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_repository.dart';
import 'package:delivery_marketplace_api/promotions/definitions/promotion_definition_service.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

void main() {
  test('Postgres quote source loads only visible priced branch and approved fee/FX refs', () async {
    final connection = await _connect(Platform.environment);
    final schema =
        't048_quote_source_${pid}_${DateTime.now().microsecondsSinceEpoch}';
    var schemaCreated = false;
    try {
      await connection.execute('CREATE SCHEMA "$schema"');
      schemaCreated = true;
      await connection.execute('SET search_path TO "$schema"');
      await applyMigrations(
        connection: connection,
        migrationsDirectory: Directory('lib/database/migrations'),
      );

      final accounts = AccountRepository(connection);
      final actor = await accounts.createAccount(
        roleKey: 'admin',
        status: 't048-source-staff-active',
      );
      final reviewer = await accounts.createAccount(
        roleKey: 'supervisor',
        status: 't048-source-staff-active',
      );
      final customer = await accounts.createAccount(
        roleKey: 'customer',
        status: 't048-source-customer-active',
      );
      final customerWithoutBalance = await accounts.createAccount(
        roleKey: 'customer',
        status: 't048-source-customer-active',
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO loyalty_customer_balances (customer_account_id, points_balance)
          VALUES (@customerId, 7300)
        '''),
        parameters: {'customerId': customer.accountId},
      );
      final storeRows = await connection.execute(
        Sql.named('''
          INSERT INTO stores (name_en, name_ar, status, is_visible)
          VALUES (@nameEn, @nameAr, 'open', TRUE) RETURNING store_id
        '''),
        parameters: {'nameEn': 'Fixture source store', 'nameAr': 'متجر تجريبي'},
      );
      final storeId = storeRows.single[0] as int;
      final branchRows = await connection.execute(
        Sql.named('''
          INSERT INTO store_branches
            (store_id, address, latitude, longitude, phone, opening_hours,
             delivery_zone, is_visible)
          VALUES (@storeId, 'fixture-address', 0, 0, '+15550104803',
                  'fixture-hours', 'fixture-region', TRUE)
          RETURNING branch_id
        '''),
        parameters: {'storeId': storeId},
      );
      final branchId = branchRows.single[0] as int;
      final ownedAddressRows = await connection.execute(
        Sql.named('''
          INSERT INTO customer_addresses
            (customer_account_id, label, address_text, delivery_region_key,
             location_source)
          VALUES (@customerId, 'home', 'Fixture address', 'fixture-region', 'manual')
          RETURNING address_id
        '''),
        parameters: {'customerId': customer.accountId},
      );
      final ownedAddressId = ownedAddressRows.single[0] as int;
      final foreignAddressRows = await connection.execute(
        Sql.named('''
          INSERT INTO customer_addresses
            (customer_account_id, label, address_text, delivery_region_key,
             location_source)
          VALUES (@customerId, 'other', 'Fixture foreign address', 'fixture-region', 'manual')
          RETURNING address_id
        '''),
        parameters: {'customerId': customerWithoutBalance.accountId},
      );
      final foreignAddressId = foreignAddressRows.single[0] as int;
      final categoryRows = await connection.execute(
        Sql.named('''
          INSERT INTO catalog_categories (name_ar, name_en)
          VALUES ('فئة تجريبية', 'Fixture category') RETURNING category_id
        '''),
      );
      final productRows = await connection.execute(
        Sql.named('''
          INSERT INTO catalog_products
            (name_ar, name_en, barcode, internal_code, category_id, is_visible)
          VALUES ('منتج تجريبي', 'Fixture product', 't048-barcode-$storeId',
                  't048-product-$storeId', @categoryId, TRUE)
          RETURNING product_id
        '''),
        parameters: {'categoryId': categoryRows.single[0]},
      );
      final productId = productRows.single[0] as int;
      await connection.execute(
        Sql.named('''
          INSERT INTO branch_items (branch_id, product_id, is_available)
          VALUES (@branchId, @productId, TRUE)
        '''),
        parameters: {'branchId': branchId, 'productId': productId},
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO branch_item_prices
            (branch_id, product_id, currency, original_minor, discounted_minor)
          VALUES (@branchId, @productId, 'LBP', 730, 700)
        '''),
        parameters: {'branchId': branchId, 'productId': productId},
      );
      final bonusProductRows = await connection.execute(
        Sql.named('''
          INSERT INTO catalog_products
            (name_ar, name_en, barcode, internal_code, category_id, is_visible)
          VALUES ('هدية تجريبية', 'Fixture bonus product', 't048-bonus-barcode-$storeId',
                  't048-bonus-product-$storeId', @categoryId, TRUE)
          RETURNING product_id
        '''),
        parameters: {'categoryId': categoryRows.single[0]},
      );
      final bonusProductId = bonusProductRows.single[0] as int;
      await connection.execute(
        Sql.named('''
          INSERT INTO branch_items (branch_id, product_id, is_available)
          VALUES (@branchId, @productId, TRUE)
        '''),
        parameters: {'branchId': branchId, 'productId': bonusProductId},
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO branch_item_prices
            (branch_id, product_id, currency, original_minor, discounted_minor)
          VALUES (@branchId, @productId, 'LBP', 450, 400)
        '''),
        parameters: {'branchId': branchId, 'productId': bonusProductId},
      );

      final now = DateTime.now().toUtc();
      final fxApprovalId = await _insertApproval(
        connection,
        actorId: actor.accountId,
        reviewerId: reviewer.accountId,
        operationKey: 'fixture.fx.approval',
        targetResource: 'fixture.fx',
        targetRecord: 'fx-rate',
        atUtc: now,
      );
      final fxRows = await connection.execute(
        Sql.named('''
          INSERT INTO fx_rate_versions
            (source_currency, target_currency, rate_numerator, rate_denominator,
             margin_numerator, margin_denominator, rounding_mode, effective_from,
             state, approval_id, created_by_account_id)
          VALUES ('USD', 'LBP', '2', '1', '0', '1', 'halfUp', @effectiveFrom,
                  'approved', @approvalId, @actorId)
          RETURNING fx_rate_version_id
        '''),
        parameters: {
          'effectiveFrom': now.subtract(const Duration(days: 1)),
          'approvalId': fxApprovalId,
          'actorId': actor.accountId,
        },
      );
      final fxVersionId = fxRows.single[0] as int;
      final feeRows = await connection.execute(
        Sql.named('''
          INSERT INTO delivery_fee_versions
            (fx_rate_version_id, currency, region_key, effective_from,
             aggregation_policy, state, approval_id, created_by_account_id)
          VALUES (@fxVersionId, 'LBP', 'fixture-region', @effectiveFrom,
                  'additive', 'draft', NULL, @actorId)
          RETURNING delivery_fee_version_id
        '''),
        parameters: {
          'fxVersionId': fxVersionId,
          'effectiveFrom': now.subtract(const Duration(days: 1)),
          'actorId': actor.accountId,
        },
      );
      final feeVersionId = feeRows.single[0] as int;
      await connection.execute(
        Sql.named('''
          INSERT INTO delivery_fee_rules
            (delivery_fee_version_id, rule_order, component, enabled, kind,
             amount_minor_numerator, amount_minor_denominator, currency,
             rounding_mode, unit_key)
          VALUES (@versionId, 1, 'base', TRUE, 'flat', '25', '1', 'LBP',
                  'halfUp', 'order')
        '''),
        parameters: {'versionId': feeVersionId},
      );
      await connection.execute(
        Sql.named('''
          INSERT INTO delivery_fee_rules
            (delivery_fee_version_id, rule_order, component, enabled, kind,
             amount_minor_numerator, amount_minor_denominator, currency,
             rounding_mode, unit_key)
          VALUES (@versionId, 2, 'distance', TRUE, 'perUnit', '10', '1', 'LBP',
                  'halfUp', 'km')
        '''),
        parameters: {'versionId': feeVersionId},
      );
      final feeApprovalId = await _insertPendingFeeApproval(
        connection,
        actorId: actor.accountId,
        operationKey: 'admin.pricing.fees.activate',
        targetResource: 'pricing.delivery_fee.version',
        targetRecord: feeVersionId.toString(),
        versionId: feeVersionId,
        atUtc: now,
      );
      await connection.execute(
        Sql.named('''
          UPDATE delivery_fee_versions
          SET state='pending', approval_id=@approvalId
          WHERE delivery_fee_version_id=@versionId
        '''),
        parameters: {'approvalId': feeApprovalId, 'versionId': feeVersionId},
      );
      await _approvePending(
        connection,
        approvalId: feeApprovalId,
        reviewerId: reviewer.accountId,
        atUtc: now,
      );
      await connection.execute(
        Sql.named('''
          UPDATE delivery_fee_versions SET state='approved'
          WHERE delivery_fee_version_id=@versionId
        '''),
        parameters: {'versionId': feeVersionId},
      );

      final atUtc = now.add(const Duration(minutes: 1));
      for (final action in ['view', 'add', 'edit']) {
        await _grantPermission(
          connection,
          actor.accountId,
          screenKey: PromotionDefinitionService.screenKey,
          actionKey: action,
        );
      }
      await _grantPermission(
        connection,
        reviewer.accountId,
        screenKey: DatabaseApprovalPolicy.approvalScreenKey,
        actionKey: DatabaseApprovalPolicy.approvalActionKey,
      );
      final auditEvents = AuditEventStore(connection);
      final approvals = SensitiveApprovalService(
        connection: connection,
        policy: DatabaseApprovalPolicy(
          connection: connection,
          eligibleStatusKeys: const {'t048-source-staff-active'},
          accountResourceKey: 'fixture.account',
          accountScreenKey: 'fixture.accounts',
        ),
        auditEvents: auditEvents,
      );
      final promotionService = PromotionDefinitionService(
        repository: PromotionDefinitionRepository(connection),
        authorization: AuthorizationService(
          AuthorizationRepository(connection),
        ),
        approvals: approvals,
      );
      for (var index = 0; index < 2; index++) {
        final draft = await promotionService.createVersion(
          actorAccountId: actor.accountId,
          terms: PromotionDefinitionTerms(
            name: 'Fixture shared bonus ${index + 1}',
            kind: PromotionKind.buyXGetY,
            scopeKind: PromotionScopeKind.store,
            scopeRefId: storeId,
            valueKind: null,
            valueNumerator: null,
            valueDenominator: null,
            valueCurrency: null,
            valueRoundingMode: null,
            buyProductId: productId,
            buyQuantity: 2,
            getProductId: bonusProductId,
            getQuantity: 1,
            benefitKind: PromotionBenefitKind.free,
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
            startsAtUtc: now.subtract(const Duration(minutes: 1)),
            includeStart: true,
            endsAtUtc: null,
            includeEnd: null,
            fundingSource: PromotionFundingSource.platform,
            fundingStoreId: null,
            combinationRule: PromotionCombinationRule.combinable,
          ),
        );
        await _insertPromotionScope(
          connection,
          actor.accountId,
          draft.promotionVersionId,
        );
        final pending = await promotionService.requestApproval(
          actorAccountId: actor.accountId,
          versionId: draft.promotionVersionId,
        );
        await _insertPromotionScope(
          connection,
          reviewer.accountId,
          draft.promotionVersionId,
        );
        await approvals.review(
          reviewerAccountId: reviewer.accountId,
          approvalId: pending.approvalId!,
          approve: true,
        );
        await promotionService.activate(
          actorAccountId: actor.accountId,
          versionId: draft.promotionVersionId,
          approvalId: pending.approvalId!,
        );
      }
      final contextProvider = PostgresQuoteContextProvider(
        connection,
        utcNow: () => atUtc,
      );
      expect(await contextProvider.listAvailableRegions(), ['fixture-region']);
      final request = QuoteRequest(
        lines: [
          QuoteLineRequest(
            storeId: storeId,
            branchId: branchId,
            productId: productId,
            quantity: 2,
          ),
        ],
        customerAddressId: ownedAddressId,
        reportCurrency: FxCurrency.LBP,
        optionalCustomerFeeAccepted: false,
      );
      final context = await contextProvider.resolve(
        customerAccountId: customer.accountId,
        request: request,
      );
      expect(context.regionKey, 'fixture-region');
      expect(context.feeQuantities.containsKey('km'), isFalse);
      await expectLater(
        contextProvider.resolve(
          customerAccountId: customer.accountId,
          request: QuoteRequest(
            lines: request.lines,
            reportCurrency: FxCurrency.LBP,
            optionalCustomerFeeAccepted: false,
          ),
        ),
        throwsA(isA<QuoteContextUnavailableException>()),
      );
      await expectLater(
        contextProvider.resolve(
          customerAccountId: customer.accountId,
          request: QuoteRequest(
            lines: request.lines,
            customerAddressId: foreignAddressId,
            reportCurrency: FxCurrency.LBP,
            optionalCustomerFeeAccepted: false,
          ),
        ),
        throwsA(isA<QuoteContextUnavailableException>()),
      );
      await expectLater(
        contextProvider.resolve(
          customerAccountId: customer.accountId,
          request: QuoteRequest(
            lines: request.lines,
            customerAddressId: ownedAddressId + 100000,
            reportCurrency: FxCurrency.LBP,
            optionalCustomerFeeAccepted: false,
          ),
        ),
        throwsA(isA<QuoteContextUnavailableException>()),
      );
      await connection.execute(
        Sql.named('''
          UPDATE customer_addresses
          SET delivery_region_key = 'fixture-inactive-region'
          WHERE address_id = @addressId
        '''),
        parameters: {'addressId': ownedAddressId},
      );
      await expectLater(
        contextProvider.resolve(
          customerAccountId: customer.accountId,
          request: request,
        ),
        throwsA(isA<QuoteContextUnavailableException>()),
      );
      await connection.execute(
        Sql.named('''
          UPDATE customer_addresses
          SET delivery_region_key = 'fixture-region'
          WHERE address_id = @addressId
        '''),
        parameters: {'addressId': ownedAddressId},
      );
      expect(
        await PostgresQuotePointsBalanceProvider(connection)
            .balanceForCustomer(customer.accountId),
        BigInt.from(7300),
      );
      final pointsProvider = PostgresQuotePointsBalanceProvider(connection);
      expect(
        await pointsProvider.balanceForCustomer(
          customerWithoutBalance.accountId,
        ),
        BigInt.zero,
      );
      final ledgerCount = await connection.execute(
        Sql.named('''
          SELECT count(*)::int FROM loyalty_ledger_entries
          WHERE customer_account_id IN (@customerId, @customerWithoutBalanceId)
        '''),
        parameters: {
          'customerId': customer.accountId,
          'customerWithoutBalanceId': customerWithoutBalance.accountId,
        },
      );
      expect(
        ledgerCount.single[0],
        0,
        reason: 'reading quote points does not create loyalty usage',
      );
      final bundle = await PostgresQuoteSourceProvider(connection)
          .load(request: request, context: context);
      expect(bundle.pricedLines, hasLength(1));
      expect(bundle.pricedLines.single.storeId, storeId);
      expect(bundle.pricedLines.single.branchId, branchId);
      expect(bundle.pricedLines.single.productId, productId);
      expect(bundle.pricedLines.single.quantity, 2);
      expect(
        bundle.pricedLines.single.originalUnitPriceMinor,
        BigInt.from(730),
      );
      expect(
        bundle.pricedLines.single.effectiveUnitPriceMinor,
        BigInt.from(700),
      );
      expect(bundle.deliveryFeePolicy?.deliveryFeeVersionId, feeVersionId);
      expect(bundle.deliveryFeeFxVersion?.fxRateVersionId, fxVersionId);
      expect(bundle.fxVersions.map((version) => version.fxRateVersionId), [
        fxVersionId,
      ]);
      expect(bundle.publicVersionRefs['deliveryFeeVersionId'], feeVersionId);
      expect(
        bundle.publicVersionRefs['deliveryFeeFxRateVersionId'],
        fxVersionId,
      );
      expect(
        bundle.publicVersionRefs.containsKey('merchantAgreementVersionIds'),
        isFalse,
      );
      expect(
        bundle.sourceVersions.containsKey('merchantAgreementVersionIds'),
        isTrue,
      );

      final sourceProvider = PostgresQuoteSourceProvider(connection);
      await connection.execute(
        Sql.named(
          'UPDATE catalog_products SET is_visible=FALSE WHERE product_id=@id',
        ),
        parameters: {'id': bonusProductId},
      );
      final hiddenBonusBundle = await sourceProvider.load(
        request: request,
        context: context,
      );
      expect(hiddenBonusBundle.bonusItemPrices, isEmpty);
      await connection.execute(
        Sql.named(
          'UPDATE catalog_products SET is_visible=TRUE WHERE product_id=@id',
        ),
        parameters: {'id': bonusProductId},
      );
      final sharedBonusBundle = await sourceProvider.load(
        request: request,
        context: context,
      );
      expect(sharedBonusBundle.bonusItemPrices, hasLength(1));
      expect(
        sharedBonusBundle.bonusItemPrices.single.productId,
        bonusProductId,
      );
      expect(sharedBonusBundle.bonusItemPrices.single.storeId, storeId);
      expect(sharedBonusBundle.bonusItemPrices.single.branchId, branchId);
      expect(
        sharedBonusBundle.bonusItemPrices.single.unitPriceMinor,
        BigInt.from(400),
      );
      expect(sharedBonusBundle.bonusItemPrices.single.currency, FxCurrency.LBP);
      Future<void> expectUnavailableLine() => expectLater(
        sourceProvider.load(request: request, context: context),
        throwsA(
          isA<QuotePricingException>().having(
            (error) => error.code,
            'code',
            QuoteError.unavailableLine,
          ),
        ),
      );
      await connection.execute(
        Sql.named(
          'UPDATE catalog_products SET is_visible=FALSE WHERE product_id=@id',
        ),
        parameters: {'id': productId},
      );
      await expectUnavailableLine();
      await connection.execute(
        Sql.named(
          'UPDATE catalog_products SET is_visible=TRUE WHERE product_id=@id',
        ),
        parameters: {'id': productId},
      );
      await connection.execute(
        Sql.named(
          'UPDATE store_branches SET is_visible=FALSE WHERE branch_id=@id',
        ),
        parameters: {'id': branchId},
      );
      await expectUnavailableLine();
      await connection.execute(
        Sql.named(
          'UPDATE store_branches SET is_visible=TRUE WHERE branch_id=@id',
        ),
        parameters: {'id': branchId},
      );
      await connection.execute(
        Sql.named('UPDATE stores SET is_visible=FALSE WHERE store_id=@id'),
        parameters: {'id': storeId},
      );
      await expectUnavailableLine();
      await connection.execute(
        Sql.named('UPDATE stores SET is_visible=TRUE WHERE store_id=@id'),
        parameters: {'id': storeId},
      );
      await connection.execute(
        Sql.named(
          'UPDATE branch_items SET is_available=FALSE WHERE branch_id=@branchId AND product_id=@productId',
        ),
        parameters: {'branchId': branchId, 'productId': productId},
      );
      await expectUnavailableLine();
      await connection.execute(
        Sql.named(
          'UPDATE branch_items SET is_available=TRUE WHERE branch_id=@branchId AND product_id=@productId',
        ),
        parameters: {'branchId': branchId, 'productId': productId},
      );

      final quoteService = QuoteService(
        repository: QuoteRepository(connection),
        contextProvider: contextProvider,
        sourceProvider: PostgresQuoteSourceProvider(connection),
        pointsBalanceProvider: PostgresQuotePointsBalanceProvider(connection),
      );
      await expectLater(
        quoteService.createQuote(
          customerAccountId: customer.accountId,
          request: request,
        ),
        throwsA(
          isA<QuotePricingException>().having(
            (error) => error.code,
            'code',
            QuoteError.missingDeliveryQuantity,
          ),
        ),
      );
    } finally {
      if (schemaCreated)
        await connection.execute('DROP SCHEMA "$schema" CASCADE');
      await closePostgresConnection(connection);
    }
  });
}

Future<void> _grantPermission(
  Connection connection,
  int accountId, {
  required String screenKey,
  required String actionKey,
}) async {
  final rows = await connection.execute(
    Sql.named('''
      SELECT account.role_id, permission.permission_id
      FROM accounts account
      CROSS JOIN permissions permission
      WHERE account.account_id=@accountId
        AND permission.screen_key=@screenKey
        AND permission.action_key=@actionKey
    '''),
    parameters: {
      'accountId': accountId,
      'screenKey': screenKey,
      'actionKey': actionKey,
    },
  );
  expect(rows, hasLength(1));
  await connection.execute(
    Sql.named('''
      INSERT INTO role_permission_grants(role_id, permission_id)
      VALUES (@roleId, @permissionId)
      ON CONFLICT DO NOTHING
    '''),
    parameters: {'roleId': rows.single[0], 'permissionId': rows.single[1]},
  );
}

Future<void> _insertPromotionScope(
  Connection connection,
  int accountId,
  int versionId,
) => connection.execute(
  Sql.named('''
    INSERT INTO account_resource_scopes(account_id, resource_key, record_key)
    VALUES (@accountId, @resourceKey, @recordKey)
    ON CONFLICT DO NOTHING
  '''),
  parameters: {
    'accountId': accountId,
    'resourceKey': PromotionDefinitionRepository.resourceKey,
    'recordKey': versionId.toString(),
  },
);

Future<int> _insertApproval(
  Connection connection, {
  required int actorId,
  required int reviewerId,
  required String operationKey,
  required String targetResource,
  required String targetRecord,
  required DateTime atUtc,
}) async {
  final requestAudit = await connection.execute(
    Sql.named('''
      INSERT INTO audit_events (actor_account_id, operation_key, occurred_at, result_key)
      VALUES (@actorId, 'fixture.approval.request', @atUtc, 'requested')
      RETURNING event_id
    '''),
    parameters: {'actorId': actorId, 'atUtc': atUtc},
  );
  final reviewAudit = await connection.execute(
    Sql.named('''
      INSERT INTO audit_events (actor_account_id, operation_key, occurred_at, result_key)
      VALUES (@actorId, 'fixture.approval.review', @atUtc, 'approved')
      RETURNING event_id
    '''),
    parameters: {'actorId': reviewerId, 'atUtc': atUtc},
  );
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO sensitive_approval_requests
        (operation_key, target_resource_key, target_record_key, operation_parameters,
         requester_account_id, requested_at, request_audit_event_id, status,
         reviewer_account_id, reviewed_at, review_audit_event_id)
      VALUES (@operationKey, @targetResource, @targetRecord, '{}'::jsonb,
              @actorId, @atUtc, @requestAuditId, 'approved', @reviewerId,
              @atUtc, @reviewAuditId)
      RETURNING approval_id
    '''),
    parameters: {
      'operationKey': operationKey,
      'targetResource': targetResource,
      'targetRecord': targetRecord,
      'actorId': actorId,
      'reviewerId': reviewerId,
      'atUtc': atUtc,
      'requestAuditId': requestAudit.single[0],
      'reviewAuditId': reviewAudit.single[0],
    },
  );
  return rows.single[0] as int;
}

Future<int> _insertPendingFeeApproval(
  Connection connection, {
  required int actorId,
  required String operationKey,
  required String targetResource,
  required String targetRecord,
  required int versionId,
  required DateTime atUtc,
}) async {
  final audit = await connection.execute(
    Sql.named('''
      INSERT INTO audit_events (actor_account_id, operation_key, occurred_at, result_key)
      VALUES (@actorId, 'admin.approval.request', @atUtc, 'requested')
      RETURNING event_id
    '''),
    parameters: {'actorId': actorId, 'atUtc': atUtc},
  );
  final rows = await connection.execute(
    Sql.named('''
      INSERT INTO sensitive_approval_requests
        (operation_key, target_resource_key, target_record_key, operation_parameters,
         requester_account_id, requested_at, request_audit_event_id, status)
      VALUES (@operationKey, @targetResource, @targetRecord,
              jsonb_build_object('versionId', @versionId::BIGINT),
              @actorId, @atUtc, @auditId, 'pending')
      RETURNING approval_id
    '''),
    parameters: {
      'operationKey': operationKey,
      'targetResource': targetResource,
      'targetRecord': targetRecord,
      'versionId': versionId,
      'actorId': actorId,
      'atUtc': atUtc,
      'auditId': audit.single[0],
    },
  );
  return rows.single[0] as int;
}

Future<void> _approvePending(
  Connection connection, {
  required int approvalId,
  required int reviewerId,
  required DateTime atUtc,
}) async {
  final audit = await connection.execute(
    Sql.named('''
      INSERT INTO audit_events (actor_account_id, operation_key, occurred_at, result_key)
      VALUES (@reviewerId, 'admin.approval.review', @atUtc, 'approved')
      RETURNING event_id
    '''),
    parameters: {'reviewerId': reviewerId, 'atUtc': atUtc},
  );
  await connection.execute(
    Sql.named('''
      UPDATE sensitive_approval_requests
      SET status='approved', reviewer_account_id=@reviewerId,
          reviewed_at=@atUtc, review_audit_event_id=@auditId
      WHERE approval_id=@approvalId
    '''),
    parameters: {
      'approvalId': approvalId,
      'reviewerId': reviewerId,
      'atUtc': atUtc,
      'auditId': audit.single[0],
    },
  );
}

Future<Connection> _connect(Map<String, String> environment) async {
  final requiredSettings = <String, String>{};
  for (final key in ['PGHOST', 'PGDATABASE', 'PGUSER', 'PGPASSWORD']) {
    final value = environment[key]?.trim();
    if (value == null || value.isEmpty)
      throw FormatException('Missing PostgreSQL setting $key.');
    requiredSettings[key] = value;
  }
  final sslMode = switch (environment['PGSSLMODE']) {
    null || 'require' => SslMode.require,
    'disable' => SslMode.disable,
    'verify-full' => SslMode.verifyFull,
    _ => throw const FormatException('Unsupported PGSSLMODE.'),
  };
  return openPostgresConnection(
    host: requiredSettings['PGHOST']!,
    port: int.tryParse(environment['PGPORT'] ?? '5432') ?? 5432,
    database: requiredSettings['PGDATABASE']!,
    username: requiredSettings['PGUSER']!,
    password: requiredSettings['PGPASSWORD']!,
    sslMode: sslMode,
    sslRootCertFile: sslMode == SslMode.verifyFull
        ? environment['PGSSLROOTCERT_FILE']
        : null,
  );
}
