import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class SuspiciousEventsScreen extends StatefulWidget {
  const SuspiciousEventsScreen({super.key, required this.apiClient});
  final ApiClient apiClient;

  @override
  State<SuspiciousEventsScreen> createState() => _SuspiciousEventsScreenState();
}

final class _SuspiciousEventsScreenState extends State<SuspiciousEventsScreen> {
  List<Map<String, dynamic>> _events = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(AppLocalizations.of(context)!.adminSecurityTitle),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              key: const Key('suspicious-events-list'),
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Text(
                    AppLocalizations.of(context)!.adminSecurityLoadFailed,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (_events.isEmpty && _error == null)
                  Text(AppLocalizations.of(context)!.adminSecurityEmpty),
                for (final event in _events)
                  Card(
                    child: ListTile(
                      title: Text('${event['operationKey']}'),
                      subtitle: Text(
                        '${AppLocalizations.of(context)!.adminEventId} ${event['eventId']} · account ${event['actorAccountId'] ?? AppLocalizations.of(context)!.adminSystemActor} · ${event['resultKey']}\n${event['occurredAt']}',
                      ),
                      isThreeLine: true,
                    ),
                  ),
              ],
            ),
          ),
  );

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.apiClient.getJson(
        '/api/admin/security/suspicious-events',
        authenticated: true,
      );
      final events = response['events'];
      if (events is! List ||
          events.any(
            (value) =>
                value is! Map<String, dynamic> || value['eventId'] is! int,
          )) {
        throw const ApiProtocolException();
      }
      if (mounted)
        setState(() {
          _events = events.cast<Map<String, dynamic>>();
          _loading = false;
        });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _error = 'error';
        });
    }
  }
}
