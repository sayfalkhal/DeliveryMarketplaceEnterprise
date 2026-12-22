import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({
    super.key,
    required this.apiClient,
    this.canReview = false,
  });
  final ApiClient apiClient;
  final bool canReview;

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

final class _ApprovalsScreenState extends State<ApprovalsScreen> {
  List<Map<String, dynamic>> _requests = const [];
  bool _loading = true;
  int? _busyId;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.adminApprovalsTitle)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                key: const Key('approvals-list'),
                padding: const EdgeInsets.all(16),
                children: [
                  if (_message != null) Text(_message!),
                  if (_requests.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        l10n.adminApprovalsEmpty,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final request in _requests) _requestCard(request),
                ],
              ),
            ),
    );
  }

  Widget _requestCard(Map<String, dynamic> request) {
    final id = request['approvalId'] as int;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${request['operationKey']}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '${AppLocalizations.of(context)!.adminApprovalTarget}: ${request['targetResourceKey']} / ${request['targetRecordKey']}',
            ),
            Text(
              '${AppLocalizations.of(context)!.adminApprovalRequester} ${request['requesterAccountId']}',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  key: Key('approval-reject-$id'),
                  onPressed: widget.canReview && _busyId == null
                      ? () => _review(id, 'reject')
                      : null,
                  child: Text(
                    AppLocalizations.of(context)!.adminApprovalReject,
                  ),
                ),
                FilledButton(
                  key: Key('approval-approve-$id'),
                  onPressed: widget.canReview && _busyId == null
                      ? () => _review(id, 'approve')
                      : null,
                  child: Text(
                    _busyId == id
                        ? AppLocalizations.of(context)!.adminApprovalSaving
                        : AppLocalizations.of(context)!.adminApprovalApprove,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    try {
      final response = await widget.apiClient.getJson(
        '/api/admin/approvals',
        authenticated: true,
      );
      final requests = response['requests'];
      if (requests is! List ||
          requests.any(
            (value) =>
                value is! Map<String, dynamic> || value['approvalId'] is! int,
          )) {
        throw const ApiProtocolException();
      }
      if (!mounted) return;
      setState(() {
        _requests = requests.cast<Map<String, dynamic>>();
        _loading = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _message = AppLocalizations.of(context)!.adminApprovalsLoadFailed;
        });
    }
  }

  Future<void> _review(int id, String decision) async {
    setState(() {
      _busyId = id;
      _message = null;
    });
    try {
      await widget.apiClient.postJson('/api/admin/approvals/$id/review', {
        'decision': decision,
      }, authenticated: true);
      if (!mounted) return;
      setState(() {
        _requests = _requests
            .where((request) => request['approvalId'] != id)
            .toList();
        _busyId = null;
        _message = decision == 'approve'
            ? AppLocalizations.of(context)!.adminApprovalRecorded
            : AppLocalizations.of(context)!.adminApprovalRejected;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _busyId = null;
          _message = AppLocalizations.of(context)!.adminApprovalReviewFailed;
        });
    }
  }
}
