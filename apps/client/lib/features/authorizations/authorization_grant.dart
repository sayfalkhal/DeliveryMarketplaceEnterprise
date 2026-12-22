final class AuthorizationGrant {
  const AuthorizationGrant({required this.screenKey, required this.actionKey});

  final String screenKey;
  final String actionKey;

  bool allows(String screen, String action) =>
      screenKey == screen && actionKey == action;

  static AuthorizationGrant fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['screenKey'] is! String ||
        value['actionKey'] is! String) {
      throw const FormatException('Invalid authorization grant.');
    }
    return AuthorizationGrant(
      screenKey: value['screenKey'] as String,
      actionKey: value['actionKey'] as String,
    );
  }
}
