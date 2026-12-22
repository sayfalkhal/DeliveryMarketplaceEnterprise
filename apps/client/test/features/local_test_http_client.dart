import 'dart:io';

/// Bypasses flutter_test's network-denying HttpOverrides for loopback fixtures.
HttpClient createLocalTestHttpClient() =>
    _LocalHttpOverrides().createHttpClient(null);

final class _LocalHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
}
