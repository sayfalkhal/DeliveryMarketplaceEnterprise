import 'dart:convert';
import 'dart:io';

import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/config/environment.dart';
import 'package:delivery_marketplace_client/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final stage = Platform.environment['B03_OPERATIONAL_STAGE'];
  final apiUrl = Platform.environment['B03_OPERATIONAL_API_URL'];
  final certificate = Platform.environment['B03_RUNTIME_TLS_CERT'];
  final resultPath = Platform.environment['B03_OPERATIONAL_RESULT_FILE'];

  if (stage == null || stage.isEmpty) {
    test('operational identity security stages are opt-in', () {}, skip: true);
    return;
  }
  if (apiUrl == null || !apiUrl.startsWith('https://')) {
    test('operational API URL must be HTTPS', () {
      fail('B03_OPERATIONAL_API_URL must be configured with HTTPS.');
    });
    return;
  }
  if (certificate == null || certificate.isEmpty) {
    test('pinned runtime certificate is required', () {
      fail(
        'B03_RUNTIME_TLS_CERT must point to the trusted test CA/certificate.',
      );
    });
    return;
  }
  if (resultPath == null || resultPath.isEmpty) {
    test('operational result file is required', () {
      fail('B03_OPERATIONAL_RESULT_FILE must be configured.');
    });
    return;
  }

  final pinnedHttpClient = HttpClient(
    context: SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificates(certificate),
  );
  testWidgets(
    'manager creates staff account and requests credential approval',
    (tester) async {
      addTearDown(() => pinnedHttpClient.close(force: true));
      _useDesktopViewport(tester);
      final managerUsername = _requiredEnv('B03_OPERATIONAL_MANAGER_USERNAME');
      final managerPassword = _requiredEnv('B03_OPERATIONAL_MANAGER_PASSWORD');
      final newUsername = _requiredEnv('B03_OPERATIONAL_NEW_EMPLOYEE_USERNAME');
      final environment = _environment(apiUrl);
      final resultFile = File(resultPath);
      if (resultFile.existsSync()) resultFile.deleteSync();
      await _login(
        tester,
        environment,
        managerUsername,
        managerPassword,
        pinnedHttpClient,
      );

      expect(find.byKey(const Key('admin-nav-accounts')), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin-nav-accounts')));
      await _settleNetwork(tester);
      await _waitForAccountScreenLoad(tester);
      expect(
        find.byKey(const Key('admin-create-account-card')),
        findsOneWidget,
      );

      final roleDropdown = tester.widget<DropdownButtonFormField<int>>(
        find.byKey(const Key('admin-create-account-role')),
      );
      expect(roleDropdown.initialValue, isNull);
      await _chooseFirstServerDropdown(tester, 'admin-create-account-role');
      await _chooseFirstServerDropdown(tester, 'admin-create-account-status');
      await tester.tap(find.byKey(const Key('admin-create-account')));
      await _settleNetwork(tester);
      await _waitForAccountScreenLoad(tester);
      expect(find.byKey(const Key('admin-accounts-table')), findsOneWidget);

      final accountId = _createdAccountIdFromUi(tester);
      final usernameField = find.byKey(
        Key('admin-credential-username-$accountId'),
      );
      await tester.ensureVisible(usernameField);
      await tester.enterText(usernameField, newUsername);
      await tester.tap(
        find.byKey(Key('admin-request-credential-approval-$accountId')),
      );
      await _settleNetwork(tester);
      final referenceText = tester
          .widgetList<Text>(find.byType(Text))
          .firstWhere(
            (widget) => widget.data?.contains('Approval reference') ?? false,
          );
      final reference = int.parse(referenceText.data!.split(':').last.trim());
      await tester.runAsync(
        () => resultFile.writeAsString(
          jsonEncode({'accountId': accountId, 'approvalId': reference}),
        ),
      );
      expect(find.textContaining(newUsername), findsOneWidget);
      expect(
        find.text(_requiredEnv('B03_OPERATIONAL_NEW_EMPLOYEE_PASSWORD')),
        findsNothing,
      );
    },
    skip: stage != 'managerCreate',
  );

  testWidgets('reviewer sees nonsecret request and approves it', (
    tester,
  ) async {
    addTearDown(() => pinnedHttpClient.close(force: true));
    _usePhoneViewport(tester);
    final reviewerUsername = _requiredEnv('B03_OPERATIONAL_REVIEWER_USERNAME');
    final reviewerPassword = _requiredEnv('B03_OPERATIONAL_REVIEWER_PASSWORD');
    final newUsername = _requiredEnv('B03_OPERATIONAL_NEW_EMPLOYEE_USERNAME');
    final result = await _readResult(tester, resultPath);
    final approvalId = result['approvalId']! as int;
    final accountId = result['accountId']! as int;
    await _login(
      tester,
      _environment(apiUrl),
      reviewerUsername,
      reviewerPassword,
      pinnedHttpClient,
    );
    await tester.tap(find.byKey(const Key('admin-nav-approvals')));
    await _waitForKey(tester, Key('approval-approve-$approvalId'));
    expect(find.textContaining(newUsername), findsOneWidget);
    expect(find.textContaining('/ $accountId'), findsOneWidget);
    expect(find.byKey(Key('approval-approve-$approvalId')), findsOneWidget);
    expect(
      find.text(_requiredEnv('B03_OPERATIONAL_NEW_EMPLOYEE_PASSWORD')),
      findsNothing,
    );
    await tester.tap(find.byKey(Key('approval-approve-$approvalId')));
    await _settleNetwork(tester);
    expect(find.text('Approval recorded.'), findsOneWidget);
  }, skip: stage != 'reviewerApprove');

  testWidgets(
    'requester sets approved password once and new staff signs in with scoped permissions',
    (tester) async {
      addTearDown(() => pinnedHttpClient.close(force: true));
      _usePhoneViewport(tester);
      final managerUsername = _requiredEnv('B03_OPERATIONAL_MANAGER_USERNAME');
      final managerPassword = _requiredEnv('B03_OPERATIONAL_MANAGER_PASSWORD');
      final newUsername = _requiredEnv('B03_OPERATIONAL_NEW_EMPLOYEE_USERNAME');
      final newPassword = _requiredEnv('B03_OPERATIONAL_NEW_EMPLOYEE_PASSWORD');
      final result = await _readResult(tester, resultPath);
      final approvalId = result['approvalId']! as int;

      await _login(
        tester,
        _environment(apiUrl),
        managerUsername,
        managerPassword,
        pinnedHttpClient,
      );
      await tester.tap(find.byKey(const Key('admin-nav-approvals')));
      await _waitForKey(tester, Key('my-approval-$approvalId'));
      expect(find.byKey(Key('my-approval-$approvalId')), findsOneWidget);
      expect(find.byKey(Key('my-approval-status-$approvalId')), findsOneWidget);
      expect(find.byKey(Key('approval-password-$approvalId')), findsOneWidget);
      await tester.enterText(
        find.byKey(Key('approval-password-$approvalId')),
        newPassword,
      );
      await tester.tap(find.byKey(Key('approval-set-password-$approvalId')));
      await _waitForAnyText(tester, const [
        'Credentials updated.',
        'Could not set credentials. The approval may no longer be usable.',
      ]);
      expect(find.text('Credentials updated.'), findsOneWidget);
      expect(find.text(newPassword), findsNothing);

      await _logout(tester);
      await _login(
        tester,
        _environment(apiUrl),
        newUsername,
        newPassword,
        pinnedHttpClient,
      );
      expect(find.byKey(const Key('admin-nav-accounts')), findsOneWidget);
      expect(find.byKey(const Key('admin-nav-roles')), findsNothing);
      await tester.tap(find.byKey(const Key('admin-nav-accounts')));
      await _settleNetwork(tester);
      expect(find.byKey(const Key('admin-accounts-empty')), findsOneWidget);
    },
    skip: stage != 'requesterFinish',
  );
}

EnvironmentConfig _environment(String url) => EnvironmentConfig.fromMap({
  EnvironmentConfig.appEnvKey: 'test',
  EnvironmentConfig.apiBaseUrlKey: url,
});

String _requiredEnv(String name) {
  final value = Platform.environment[name];
  if (value == null || value.isEmpty) {
    throw StateError('$name is required for this operational stage.');
  }
  return value;
}

Future<Map<String, dynamic>> _readResult(
  WidgetTester tester,
  String? path,
) async {
  if (path == null || path.isEmpty) throw StateError('Result file is missing.');
  final file = File(path);
  if (!file.existsSync()) throw StateError('Previous stage result is missing.');
  final contents = await tester.runAsync(file.readAsString);
  if (contents == null) throw StateError('Result file could not be read.');
  final decoded = jsonDecode(contents);
  if (decoded is! Map<String, dynamic> ||
      decoded['accountId'] is! int ||
      decoded['approvalId'] is! int) {
    throw const FormatException('Invalid operational result file.');
  }
  return decoded;
}

Future<void> _login(
  WidgetTester tester,
  EnvironmentConfig environment,
  String username,
  String password,
  HttpClient httpClient,
) async {
  await tester.pumpWidget(
    DeliveryMarketplaceApp(
      environmentConfig: environment,
      tokenStore: _MemorySessionTokenStore(),
      httpClient: httpClient,
      locale: const Locale('en'),
    ),
  );
  await _settle(tester);
  if (find.byKey(const Key('auth-username')).evaluate().isEmpty) {
    await tester.tap(find.text('Employee'));
    await _settle(tester);
  }
  await tester.enterText(find.byKey(const Key('auth-username')), username);
  await tester.enterText(find.byKey(const Key('auth-password')), password);
  await tester.tap(find.byKey(const Key('auth-employee-login')));
  await _settleNetwork(tester);
  await _waitForAdminAreas(tester);
  expect(find.byKey(const Key('employee-admin-shell')), findsOneWidget);
}

Future<void> _waitForAdminAreas(WidgetTester tester) async {
  for (var attempt = 0; attempt < 50; attempt++) {
    if (find.byKey(const Key('admin-nav-accounts')).evaluate().isNotEmpty ||
        find
            .text('Could not load your current permissions.')
            .evaluate()
            .isNotEmpty ||
        find
            .text('No administration areas are available for this account.')
            .evaluate()
            .isNotEmpty) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _waitForAccountScreenLoad(WidgetTester tester) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (find.byKey(const Key('admin-accounts-loading')).evaluate().isEmpty) {
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _waitForKey(WidgetTester tester, Key key) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (find.byKey(key).evaluate().isNotEmpty) return;
    if (find.byKey(const Key('approvals-list')).evaluate().isNotEmpty &&
        find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      final visibleText = tester
          .widgetList<Text>(find.byType(Text))
          .map((item) => item.data)
          .whereType<String>()
          .join(' | ');
      throw TestFailure(
        'Loaded approvals screen did not show $key; statusUnavailable=${find.text('Could not load approval status.').evaluate().length}, empty=${find.text('No pending approvals.').evaluate().length}; visible=$visibleText',
      );
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  if (find.byKey(key).evaluate().isEmpty) {
    final visibleText = tester
        .widgetList<Text>(find.byType(Text))
        .map((item) => item.data)
        .whereType<String>()
        .join(' | ');
    throw TestFailure(
      'Timed out waiting for $key; approvals-list=${find.byKey(const Key('approvals-list')).evaluate().length}, loading=${find.byType(CircularProgressIndicator).evaluate().length}, statusUnavailable=${find.text('Could not load approval status.').evaluate().length}, empty=${find.text('No pending approvals.').evaluate().length}; visible=$visibleText',
    );
  }
}

Future<void> _waitForAnyText(WidgetTester tester, List<String> values) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (values.any((value) => find.text(value).evaluate().isNotEmpty)) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  final visibleText = tester
      .widgetList<Text>(find.byType(Text))
      .map((item) => item.data)
      .whereType<String>()
      .join(' | ');
  throw TestFailure('Timed out waiting for $values; visible=$visibleText');
}

Future<void> _logout(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('admin-nav-sessions')));
  await _settleNetwork(tester);
  await tester.tap(find.byKey(const Key('session-logout')));
  await _settleNetwork(tester);
  expect(find.byKey(const Key('auth-screen')), findsOneWidget);
}

Future<void> _chooseFirstServerDropdown(WidgetTester tester, String key) async {
  final field = find.byKey(Key(key));
  expect(field, findsOneWidget);
  await tester.tap(field);
  await _settle(tester);
  final menuText = tester.widgetList<Text>(find.byType(Text)).toList();
  expect(
    menuText,
    isNotEmpty,
    reason: 'Dropdown must show API-provided options.',
  );
  final optionLabel = menuText
      .lastWhere(
        (widget) => widget.data != null && widget.data!.trim().isNotEmpty,
      )
      .data!;
  await tester.tap(find.text(optionLabel).last);
  await _settle(tester);
}

int _createdAccountIdFromUi(WidgetTester tester) {
  final status = tester.widget<Text>(
    find.byKey(const Key('admin-assignment-status')),
  );
  final match = RegExp(r'Account (\d+) created\.')
      .firstMatch(status.data ?? '');
  if (match == null)
    throw StateError('Creation result did not expose its account reference.');
  return int.parse(match.group(1)!);
}

Future<void> _settle(WidgetTester tester) async {
  for (var attempt = 0; attempt < 12; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _settleNetwork(WidgetTester tester) async {
  for (var attempt = 0; attempt < 10; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _usePhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(480, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _useDesktopViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

final class _MemorySessionTokenStore implements SessionTokenStore {
  StoredSessionToken? _session;

  @override
  Future<StoredSessionToken?> read() async => _session;

  @override
  Future<void> write(StoredSessionToken session) async => _session = session;

  @override
  Future<void> clear() async => _session = null;
}
