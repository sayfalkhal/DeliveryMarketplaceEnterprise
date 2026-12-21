import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/core/session/session_token_store.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

/// Shows the signed-in account's sessions and allows the user to revoke them.
final class SessionScreen extends StatefulWidget {
  const SessionScreen({
    super.key,
    required this.apiClient,
    required this.tokenStore,
    required this.onSignedOut,
  });

  final ApiClient apiClient;
  final SessionTokenStore tokenStore;
  final ValueChanged<StoredSessionToken> onSignedOut;

  @override
  State<SessionScreen> createState() => _SessionScreenState();
}

final class _SessionScreenState extends State<SessionScreen> {
  List<_SessionSummary> _sessions = const [];
  bool _loading = true;
  bool _signingOut = false;
  final Set<int> _revoking = {};
  String? _error;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.sessionTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              key: const Key('session-list'),
              padding: const EdgeInsets.all(16),
              children: [
                if (_loading)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(
                        key: Key('session-loading'),
                      ),
                    ),
                  )
                else if (_error != null)
                  _InlineError(
                    message: l10n.sessionLoadFailed,
                    onRetry: _loadSessions,
                  )
                else if (_sessions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Text(l10n.sessionEmpty, textAlign: TextAlign.center),
                  )
                else
                  for (final session in _sessions)
                    Card(
                      child: ListTile(
                        leading: Icon(
                          session.isCurrent
                              ? Icons.phone_android
                              : Icons.devices,
                        ),
                        title: Text(
                          session.isCurrent
                              ? l10n.sessionCurrentDevice
                              : (session.deviceId ?? l10n.sessionTitle),
                        ),
                        subtitle: Text(
                          '${l10n.sessionStartedAt}: ${_formatTime(session.createdAt)}\n'
                          '${l10n.sessionExpiresAt}: ${_formatTime(session.expiresAt)}',
                        ),
                        isThreeLine: true,
                        trailing: session.isCurrent
                            ? null
                            : IconButton(
                                key: Key('session-revoke-${session.sessionId}'),
                                tooltip: l10n.sessionRevoke,
                                onPressed:
                                    _revoking.contains(session.sessionId) ||
                                        _signingOut
                                    ? null
                                    : () => _revoke(session.sessionId),
                                icon: _revoking.contains(session.sessionId)
                                    ? const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.logout),
                              ),
                      ),
                    ),
                if (_error != null && !_loading)
                  Text(
                    _error!,
                    key: const Key('session-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (_statusMessage != null)
                  Text(
                    _statusMessage!,
                    key: const Key('session-status'),
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const Key('session-logout'),
                  onPressed: _signingOut || _revoking.isNotEmpty
                      ? null
                      : _logOut,
                  icon: _signingOut
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.logout),
                  label: Text(l10n.sessionLogOut),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _loadSessions() async {
    StoredSessionToken? currentSession;
    setState(() {
      _loading = true;
      _error = null;
      _statusMessage = null;
    });
    try {
      currentSession = await widget.tokenStore.read();
      final response = await widget.apiClient.getJson(
        '/api/sessions',
        authenticated: true,
      );
      final rawSessions = response['sessions'];
      if (rawSessions is! List) throw const ApiProtocolException();
      final currentSessionId = currentSession?.sessionId;
      final sessions = rawSessions
          .map((value) => _SessionSummary.fromJson(value, currentSessionId))
          .where((session) => session.isActive)
          .toList();
      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _loading = false;
      });
    } on ApiClientException catch (error) {
      if (error.statusCode == 401) {
        await _signOutWithoutRevoke(currentSession);
        return;
      }
      _setLoadError();
    } on ApiProtocolException {
      _setLoadError();
    } on SessionRequiredException {
      await _signOutWithoutRevoke(currentSession);
    } catch (_) {
      _setLoadError();
    }
  }

  void _setLoadError() {
    if (!mounted) return;
    setState(() {
      _error = AppLocalizations.of(context)!.sessionLoadFailed;
      _loading = false;
    });
  }

  Future<void> _revoke(int sessionId) async {
    StoredSessionToken? currentSession;
    setState(() {
      _revoking.add(sessionId);
      _error = null;
      _statusMessage = null;
    });
    try {
      currentSession = await widget.tokenStore.read();
      await widget.apiClient.postJson(
        '/api/sessions/$sessionId/revoke',
        const {},
        authenticated: true,
      );
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        setState(() {
          _sessions = _sessions
              .where((item) => item.sessionId != sessionId)
              .toList();
          _revoking.remove(sessionId);
          _statusMessage = l10n.sessionRevoked;
        });
      }
    } on SessionRequiredException {
      await _signOutWithoutRevoke(currentSession);
    } on ApiClientException catch (error) {
      if (error.statusCode == 401) {
        await _signOutWithoutRevoke(currentSession);
        return;
      }
      if (mounted) {
        setState(() {
          _revoking.remove(sessionId);
          _error = AppLocalizations.of(context)!.sessionLoadFailed;
        });
      }
    }
  }

  Future<void> _logOut() async {
    final session = await widget.tokenStore.read();
    if (session == null) {
      await _signOutWithoutRevoke();
      return;
    }
    setState(() => _signingOut = true);
    try {
      await widget.apiClient.postJson(
        '/api/sessions/${session.sessionId}/revoke',
        const {},
        authenticated: true,
      );
    } on SessionRequiredException {
      // The credential is already unusable; clearing it is still a logout.
    } on ApiClientException catch (error) {
      if (error.statusCode != 401) {
        if (mounted) {
          setState(() {
            _signingOut = false;
            _error = AppLocalizations.of(context)!.sessionLoadFailed;
          });
        }
        return;
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _signingOut = false;
          _error = AppLocalizations.of(context)!.sessionLoadFailed;
        });
      }
      return;
    }
    await widget.tokenStore.clear();
    if (mounted) widget.onSignedOut(session);
  }

  Future<void> _signOutWithoutRevoke([StoredSessionToken? fallback]) async {
    final session = await widget.tokenStore.read() ?? fallback;
    await widget.tokenStore.clear();
    if (mounted && session != null) widget.onSignedOut(session);
  }

  String _formatTime(DateTime value) => value.toLocal().toString();
}

final class _SessionSummary {
  const _SessionSummary({
    required this.sessionId,
    required this.deviceId,
    required this.createdAt,
    required this.expiresAt,
    required this.currentSessionId,
    required this.revokedAt,
  });

  final int sessionId;
  final String? deviceId;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int? currentSessionId;
  final DateTime? revokedAt;
  bool get isCurrent => currentSessionId == sessionId;
  bool get isActive =>
      revokedAt == null && expiresAt.isAfter(DateTime.now().toUtc());

  static _SessionSummary fromJson(Object? value, int? currentSessionId) {
    if (value is! Map<String, dynamic>) throw const ApiProtocolException();
    final id = value['sessionId'];
    final deviceId = value['deviceId'];
    final createdAt = value['createdAt'];
    final expiresAt = value['expiresAt'];
    final revokedAt = value['revokedAt'];
    if (id is! int ||
        id <= 0 ||
        (deviceId != null && deviceId is! String) ||
        createdAt is! String ||
        expiresAt is! String ||
        (revokedAt != null && revokedAt is! String)) {
      throw const ApiProtocolException();
    }
    final created = DateTime.tryParse(createdAt);
    final expires = DateTime.tryParse(expiresAt);
    final revoked = revokedAt is String ? DateTime.tryParse(revokedAt) : null;
    if (created == null ||
        expires == null ||
        (revokedAt is String && revoked == null)) {
      throw const ApiProtocolException();
    }
    return _SessionSummary(
      sessionId: id,
      deviceId: deviceId as String?,
      createdAt: created,
      expiresAt: expires,
      currentSessionId: currentSessionId,
      revokedAt: revoked,
    );
  }
}

final class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(message, textAlign: TextAlign.center),
      TextButton(onPressed: onRetry, child: const Icon(Icons.refresh)),
    ],
  );
}
