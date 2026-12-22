import 'package:delivery_marketplace_client/core/network/api_client.dart';
import 'package:delivery_marketplace_client/features/admin_accounts/admin_accounts_service.dart';
import 'package:delivery_marketplace_client/features/approvals/approval_history_service.dart';
import 'package:delivery_marketplace_client/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

final class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({
    super.key,
    required this.apiClient,
    this.canReview = false,
    this.canViewPending = true,
  });
  final ApiClient apiClient;
  final bool canReview;
  final bool canViewPending;

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

final class _ApprovalsScreenState extends State<ApprovalsScreen> {
  List<Map<String, dynamic>> _requests = const [];
  List<RequesterApprovalSummary> _mine = const [];
  final Map<int, TextEditingController> _setupControllers = {};
  bool _loading = true;
  int? _busyId;
  String? _message;
  bool _historyUnavailable = false;

  @override
  void dispose() {
    for (final controller in _setupControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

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
                  if (widget.canViewPending && _requests.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        l10n.adminApprovalsEmpty,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final request in _requests) _requestCard(request),
                  const SizedBox(height: 20),
                  Text(
                    l10n.adminMyRequests,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (_historyUnavailable)
                    Text(l10n.adminApprovalStatusUnavailable)
                  else if (_mine.isEmpty)
                    Text(l10n.adminApprovalsEmpty)
                  else
                    for (final request in _mine) _requesterCard(request),
                ],
              ),
            ),
    );
  }

  Widget _requesterCard(RequesterApprovalSummary request) {
    final l10n = AppLocalizations.of(context)!;
    final approvalAllowsSetup =
        request.status == 'approved' &&
        request.operationKey == 'admin.account.credentials.set' &&
        request.targetAccountId != null &&
        request.username != null;
    final setupController = _setupControllers.putIfAbsent(
      request.approvalId,
      TextEditingController.new,
    );
    return Card(
      key: Key('my-approval-${request.approvalId}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${l10n.adminApprovalReference}: ${request.approvalId}'),
            if (request.targetAccountId != null)
              Text('${l10n.adminTargetAccount}: ${request.targetAccountId}'),
            if (request.username != null)
              Text('${l10n.adminCredentialUsername}: ${request.username}'),
            Text(
              _statusLabel(request.status, l10n),
              key: Key('my-approval-status-${request.approvalId}'),
            ),
            if (approvalAllowsSetup) ...[
              TextField(
                key: Key('approval-password-${request.approvalId}'),
                controller: setupController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: l10n.adminOneTimePassword,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                key: Key('approval-set-password-${request.approvalId}'),
                onPressed: _busyId == request.approvalId
                    ? null
                    : () => _setApprovedPassword(request, setupController),
                child: Text(l10n.adminSetPassword),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _statusLabel(String status, AppLocalizations l10n) => switch (status) {
    'pending' => l10n.adminApprovalPending,
    'approved' => l10n.adminApprovalApproved,
    'rejected' => l10n.adminApprovalRejectedStatus,
    'consumed' => l10n.adminApprovalConsumed,
    _ => l10n.adminApprovalStatusUnavailable,
  };

  Future<void> _setApprovedPassword(
    RequesterApprovalSummary request,
    TextEditingController controller,
  ) async {
    final password = controller.text;
    if (password.isEmpty ||
        request.targetAccountId == null ||
        request.username == null)
      return;
    setState(() {
      _busyId = request.approvalId;
      _message = null;
    });
    try {
      await AdminAccountsService(widget.apiClient).setEmployeeCredentials(
        targetAccountId: request.targetAccountId!,
        approvalId: request.approvalId,
        username: request.username!,
        password: password,
      );
        controller.clear();
      await _load();
      if (mounted)
        setState(() {
          _busyId = null;
          _message = AppLocalizations.of(context)!.adminCredentialsSaved;
        });
    } catch (_) {
      controller.clear();
      if (mounted)
        setState(() {
          _busyId = null;
          _message = AppLocalizations.of(context)!.adminCredentialsSaveFailed;
        });
    }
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
            if (request['operationParameters'] is Map<String, dynamic> &&
                (request['operationParameters']
                        as Map<String, dynamic>)['username']
                    is String)
              Text(
                '${AppLocalizations.of(context)!.adminCredentialUsername}: ${(request['operationParameters'] as Map<String, dynamic>)['username']}',
                key: Key('approval-username-$id'),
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
      var pending = <Map<String, dynamic>>[];
      var pendingUnavailable = false;
      if (widget.canViewPending) {
        try {
          final response = await widget.apiClient.getJson(
            '/api/admin/approvals',
            authenticated: true,
          );
          final requests = response['requests'];
          if (requests is! List ||
              requests.any(
                (value) =>
                    value is! Map<String, dynamic> ||
                    value['approvalId'] is! int,
              )) {
            throw const ApiProtocolException();
          }
          pending = requests.cast<Map<String, dynamic>>();
        } catch (_) {
          pendingUnavailable = true;
        }
      }
      var historyUnavailable = false;
      var mine = <RequesterApprovalSummary>[];
      try {
        mine = await ApprovalHistoryService(widget.apiClient).listMine();
      } catch (_) {
        historyUnavailable = true;
      }
      if (!mounted) return;
      setState(() {
        _requests = pending;
        _mine = mine;
        _historyUnavailable = historyUnavailable;
        _loading = false;
        _message = pendingUnavailable
            ? AppLocalizations.of(context)!.adminApprovalsLoadFailed
            : null;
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
