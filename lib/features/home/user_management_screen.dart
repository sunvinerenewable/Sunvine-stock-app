import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class UserManagementScreen extends StatefulWidget {
  const UserManagementScreen({super.key, required this.client});
  final SupabaseClient client;
  @override
  State<UserManagementScreen> createState() => _UserManagementScreenState();
}

class _UserManagementScreenState extends State<UserManagementScreen> {
  late var accounts = load();
  bool saving = false;

  Future<List<Map<String, dynamic>>> load() async {
    try {
      final currentUid = widget.client.auth.currentUser?.id;
      if (currentUid == null) return const [];
      final caller = await widget.client
          .from('scanner_users')
          .select('role')
          .eq('id', currentUid)
          .maybeSingle();
      if (caller?['role'] != 'super_admin') {
        return const [];
      }
      final result = <Map<String, dynamic>>[];
      while (true) {
        List<Map<String, dynamic>> page;
        try {
          page = await widget.client
              .from('scanner_users')
              .select('id,email,role,active,can_view_stock,can_edit_stock')
              .order('id')
              .range(result.length, result.length + 99);
        } catch (_) {
          page = await widget.client
              .from('scanner_users')
              .select('id,email,role,active,can_view_stock')
              .order('id')
              .range(result.length, result.length + 99);
        }
        result.addAll(page);
        if (page.length < 100) break;
      }
      result.sort((a, b) =>
          (a['email'] as String? ?? '').compareTo(b['email'] as String? ?? ''));
      return result;
    } catch (e) {
      rethrow;
    }
  }

  void _showFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    final isSuccess = !isError;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        elevation: 6,
        backgroundColor:
            isSuccess ? const Color(0xFF1E293B) : const Color(0xFF991B1B),
        margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        content: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: (isSuccess ? AppTheme.primaryGreen : Colors.white)
                    .withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isSuccess
                    ? Icons.check_circle_rounded
                    : Icons.error_outline_rounded,
                color: isSuccess ? AppTheme.primaryGreen : Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> edit(String action, [Map<String, dynamic>? user]) async {
    if (saving) return;
    final currentUid = widget.client.auth.currentUser?.id;
    Map<String, dynamic>? caller;
    try {
      caller = await widget.client
          .from('scanner_users')
          .select('role')
          .eq('id', currentUid ?? '')
          .maybeSingle();
    } catch (_) {
      if (!mounted) return;
      _showFeedback(
        'Could not verify admin access. Check connection and retry.',
        isError: true,
      );
      return;
    }
    if (!mounted) return;
    if (caller?['role'] != 'super_admin') {
      _showFeedback('Administrator access required.', isError: true);
      return;
    }

    if (action == 'toggle_stock_permission') {
      final newPermission = user?['can_view_stock'] != true;
      setState(() => saving = true);
      var message = newPermission
          ? 'Stock Explorer access granted.'
          : 'Stock Explorer access revoked.';
      var isError = false;
      try {
        try {
          await widget.client.rpc('set_operator_stock_permission', params: {
            'p_operator_id': user!['id'],
            'p_can_view': newPermission,
          });
        } catch (_) {
          await widget.client.functions.invoke('manage-scanner-user', body: {
            'action': 'toggle_stock_permission',
            'id': user!['id'],
            'can_view_stock': newPermission,
          });
        }
      } on PostgrestException catch (e) {
        isError = true;
        message = e.message;
      } on FunctionException catch (e) {
        isError = true;
        final details = e.details;
        message = details is Map && details['message'] is String
            ? details['message'] as String
            : 'Could not update permission.';
      } catch (_) {
        isError = true;
        message = 'Change not confirmed. Refresh accounts before retrying.';
      }
      if (!mounted) return;
      setState(() {
        saving = false;
        accounts = load();
      });
      _showFeedback(message, isError: isError);
      return;
    }

    if (action == 'toggle_edit_permission') {
      final newPermission = user?['can_edit_stock'] != true;
      setState(() => saving = true);
      var message = newPermission
          ? 'Stock Edit & Soft-Delete access granted.'
          : 'Stock Edit & Soft-Delete access revoked.';
      var isError = false;
      try {
        await widget.client.rpc('set_operator_edit_permission', params: {
          'p_operator_id': user!['id'],
          'p_can_edit': newPermission,
        });
      } on PostgrestException catch (e) {
        isError = true;
        message = e.message;
      } catch (_) {
        isError = true;
        message = 'Change not confirmed. Refresh accounts before retrying.';
      }
      if (!mounted) return;
      setState(() {
        saving = false;
        accounts = load();
      });
      _showFeedback(message, isError: isError);
      return;
    }

    final needsEmail = action == 'create' || action == 'email';
    final needsPassword = action == 'create' || action == 'password';
    var email = user?['email'] as String? ?? '';
    var password = '';
    var obscurePassword = true;
    final title = switch (action) {
      'create' => 'New operator',
      'email' => 'Edit email',
      'password' => 'Set password',
      'reactivate' => 'Reactivate operator',
      _ => 'Deactivate operator',
    };
    final form = GlobalKey<FormState>();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
              builder: (ctx, setDialogState) {
                final isEmailValid = !needsEmail ||
                    (email.trim().contains('@') &&
                        email.trim().contains('.') &&
                        email.trim().length >= 5);
                final isPasswordValid =
                    !needsPassword || (password.trim().length >= 6);
                final canSubmit = isEmailValid && isPasswordValid;

                final colors = AppColors.of(ctx);
                return AlertDialog(
                  backgroundColor: colors.bgCell,
                  surfaceTintColor: Colors.transparent,
                  insetPadding: const EdgeInsets.symmetric(
                      horizontal: 18, vertical: 24),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24)),
                  titlePadding:
                      const EdgeInsets.fromLTRB(22, 22, 22, 12),
                  title: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: (action == 'deactivate'
                                  ? Colors.red
                                  : AppTheme.primaryGreen)
                              .withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          action == 'deactivate'
                              ? Icons.person_off_rounded
                              : action == 'password'
                                  ? Icons.lock_outline_rounded
                                  : Icons.person_add_rounded,
                          color: action == 'deactivate'
                              ? Colors.red.shade700
                              : AppTheme.primaryGreen,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                              color: AppColors.of(ctx).label),
                        ),
                      ),
                    ],
                  ),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                  content: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 320, maxWidth: 440),
                    child: SingleChildScrollView(
                      child: Form(
                        key: form,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (user != null) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.grey.shade100,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: Colors.grey.shade300),
                                ),
                                child: Text(
                                  user['email'] as String? ?? 'No email',
                                  style: TextStyle(
                                      fontSize: 14,
                                      color: Colors.grey.shade800,
                                      fontWeight: FontWeight.w600),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (action == 'deactivate') ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                      color: Colors.red.shade200),
                                ),
                                child: Text(
                                  'Access will be disabled immediately. Stock history will remain preserved.',
                                  style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.red.shade800,
                                      height: 1.3),
                                ),
                              ),
                            ],
                            if (needsEmail) ...[
                              TextFormField(
                                initialValue: email,
                                autofocus: true,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: needsPassword
                                    ? TextInputAction.next
                                    : TextInputAction.done,
                                style: const TextStyle(fontSize: 16),
                                decoration: InputDecoration(
                                  labelText: 'Work email',
                                  hintText: 'name@sunvine.com',
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 16),
                                  border: OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.circular(14)),
                                  enabledBorder: OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.circular(14),
                                      borderSide: BorderSide(
                                          color: Colors.grey.shade300,
                                          width: 1.5)),
                                  focusedBorder: OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.circular(14),
                                      borderSide: const BorderSide(
                                          color: AppTheme.primaryGreen,
                                          width: 2)),
                                  suffixIcon:
                                      const ScannerKeyboardButton(),
                                ),
                                validator: (v) =>
                                    v?.trim().contains('@') == true &&
                                            v?.trim().contains('.') == true
                                        ? null
                                        : 'Enter a valid email address',
                                onChanged: (v) {
                                  email = v.trim();
                                  setDialogState(() {});
                                },
                              ),
                              if (needsPassword) const SizedBox(height: 16),
                            ],
                            if (needsPassword) ...[
                              TextFormField(
                                obscureText: obscurePassword,
                                autofocus: !needsEmail,
                                enableSuggestions: false,
                                autocorrect: false,
                                textInputAction: TextInputAction.done,
                                style: const TextStyle(fontSize: 16),
                                onFieldSubmitted: (_) {
                                  if (canSubmit &&
                                      form.currentState!.validate()) {
                                    Navigator.pop(dialog, true);
                                  }
                                },
                                decoration: InputDecoration(
                                  labelText: 'New password',
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 16),
                                  helperText: password.isEmpty
                                      ? 'Minimum 6 characters'
                                      : password.length < 6
                                          ? '${password.length}/6 characters (minimum 6 required)'
                                          : '✓ Password length requirement met',
                                  helperStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: password.isEmpty
                                        ? FontWeight.normal
                                        : FontWeight.w600,
                                    color: password.isEmpty
                                        ? Colors.grey.shade600
                                        : password.length < 6
                                            ? Colors.orange.shade800
                                            : Colors.green.shade700,
                                  ),
                                  border: OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.circular(14)),
                                  enabledBorder: OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.circular(14),
                                      borderSide: BorderSide(
                                          color: Colors.grey.shade300,
                                          width: 1.5)),
                                  focusedBorder: OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.circular(14),
                                      borderSide: const BorderSide(
                                          color: AppTheme.primaryGreen,
                                          width: 2)),
                                  suffixIcon: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        icon: Icon(
                                          obscurePassword
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          color: Colors.grey.shade700,
                                          size: 22,
                                        ),
                                        tooltip: obscurePassword
                                            ? 'Show password'
                                            : 'Hide password',
                                        onPressed: () => setDialogState(
                                            () => obscurePassword =
                                                !obscurePassword),
                                      ),
                                      const ScannerKeyboardButton(),
                                    ],
                                  ),
                                ),
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) {
                                    return 'Enter a password';
                                  }
                                  if (v.trim().length < 6) {
                                    return 'Password must be at least 6 characters';
                                  }
                                  return null;
                                },
                                onChanged: (v) {
                                  password = v;
                                  setDialogState(() {});
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  actionsPadding:
                      const EdgeInsets.fromLTRB(16, 12, 16, 18),
                  actions: [
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.grey.shade700,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.pop(dialog),
                      child: const Text('Cancel',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: action == 'deactivate'
                            ? Colors.red.shade700
                            : AppTheme.primaryGreen,
                        disabledBackgroundColor: Colors.grey.shade300,
                        disabledForegroundColor: Colors.grey.shade500,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 12),
                      ),
                      onPressed: canSubmit
                          ? () {
                              if (form.currentState!.validate()) {
                                Navigator.pop(dialog, true);
                              }
                            }
                          : null,
                      child: Text(
                        action == 'deactivate'
                            ? 'Deactivate'
                            : action == 'create'
                                ? 'Create'
                                : 'Save',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                );
              },
            ));
    if (!mounted || confirmed != true) return;
    setState(() => saving = true);
    var message = 'Account saved.';
    var isError = false;
    try {
      await widget.client.functions.invoke('manage-scanner-user', body: {
        'action': action,
        if (user != null) 'id': user['id'],
        if (needsEmail) 'email': email,
        if (needsPassword) 'password': password,
      });
    } on FunctionException catch (e) {
      isError = true;
      final details = e.details;
      message = details is Map && details['message'] is String
          ? details['message'] as String
          : 'Could not save the account. Check access and retry.';
    } catch (_) {
      isError = true;
      message = 'Change not confirmed. Check the account before retrying.';
    }
    if (!mounted) return;
    setState(() {
      saving = false;
      accounts = load();
    });
    _showFeedback(message, isError: isError);
  }

  void _refreshAccounts() {
    final next = load();
    setState(() {
      accounts = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.bgGrouped,
      appBar: AppBar(
        title: const Text('User Management'),
        actions: [
          IconButton(
            onPressed: saving ? null : _refreshAccounts,
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
          child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: saving ? null : () => edit('create'),
                icon: const Icon(Icons.person_add),
                label: const Text('New operator',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
          ),
        ),
        Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
                future: accounts,
                builder: (context, snapshot) {
                  final isBusy =
                      snapshot.connectionState == ConnectionState.waiting;
                  if (saving || isBusy) {
                    // Show a thin indeterminate bar at top during reload/save
                  }

                  if (!snapshot.hasData && isBusy) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError && !snapshot.hasData) {
                    return Center(
                        child: TextButton(
                            onPressed: _refreshAccounts,
                            child:
                                const Text('Could not load accounts. Retry')));
                  }
                  final users = snapshot.data ?? const [];
                  return Column(
                    children: [
                      if (saving || isBusy)
                        const LinearProgressIndicator(
                          color: AppTheme.primaryGreen,
                          minHeight: 2,
                        ),
                      Expanded(
                        child: RefreshIndicator(
                          color: AppTheme.primaryGreen,
                          onRefresh: () async {
                            final next = load();
                            setState(() {
                              accounts = next;
                            });
                            await next;
                          },
                          child: users.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: const [
                                    Padding(
                                      padding: EdgeInsets.all(32),
                                      child: Center(
                                          child: Text(
                                              'No operator accounts found.')),
                                    ),
                                  ],
                                )
                              : ListView.separated(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  itemCount: users.length,
                                  separatorBuilder: (_, __) =>
                                      const Divider(height: 1),
                                  itemBuilder: (_, index) {
                                    final user = users[index];
                                    final admin = user['role'] == 'super_admin';
                                    final active = user['active'] == true;
                                    return ListTile(
                                        title: Text(
                                          user['email'] as String? ?? 'No email',
                                          style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                              color: colors.label),
                                        ),
                                        subtitle: Text(
                                          admin
                                              ? 'Super admin (Full access)'
                                              : active
                                                  ? 'Active operator • ${user['can_view_stock'] == true ? 'Stock Explorer' : 'No Explorer'} • ${user['can_edit_stock'] == true ? 'Can Edit Stock' : 'Read-Only'}'
                                                  : 'Inactive operator',
                                          style: TextStyle(
                                              fontSize: 13,
                                              color: admin
                                                  ? colors.labelSecondary
                                                  : active
                                                      ? colors.accentText
                                                      : colors.danger),
                                        ),
                                        trailing: PopupMenuButton<String>(
                                            enabled: !saving,
                                            onSelected: (action) =>
                                                edit(action, user),
                                            itemBuilder: (_) => [
                                                  if (!admin)
                                                    const PopupMenuItem(
                                                        value: 'email',
                                                        child:
                                                            Text('Edit email')),
                                                  const PopupMenuItem(
                                                      value: 'password',
                                                      child:
                                                          Text('Set password')),
                                                  if (!admin) ...[
                                                    PopupMenuItem(
                                                        value:
                                                            'toggle_stock_permission',
                                                        child: Text(user['can_view_stock'] ==
                                                                true
                                                            ? 'Revoke Stock Explorer'
                                                            : 'Grant Stock Explorer')),
                                                    PopupMenuItem(
                                                        value:
                                                            'toggle_edit_permission',
                                                        child: Text(user['can_edit_stock'] ==
                                                                true
                                                            ? 'Revoke Stock Edit'
                                                            : 'Grant Stock Edit')),
                                                    PopupMenuItem(
                                                        value: active
                                                            ? 'deactivate'
                                                            : 'reactivate',
                                                        child: Text(active
                                                            ? 'Deactivate'
                                                            : 'Reactivate')),
                                                  ],
                                                ]));
                                  }),
                        ),
                      ),
                    ],
                  );
                })),
      ])));
  }
}
