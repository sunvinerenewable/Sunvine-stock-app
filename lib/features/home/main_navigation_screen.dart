import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/main.dart' show SunvineScannerApp;
import 'package:sunvine_scanner/features/stock_explorer/stock_explorer_screen.dart';
import 'package:sunvine_scanner/features/home/user_management_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/features/admin_stock/inward_batches_screen.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/services/excel_export_service.dart';
import 'package:sunvine_scanner/data/services/shorebird_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/dashboard/stock_dashboard_view.dart';
import 'package:sunvine_scanner/features/scanner/continuous_scanner_view.dart';
import 'package:sunvine_scanner/features/scanner/scanner_manual_page.dart';
import 'package:sunvine_scanner/features/home/widgets/bottom_nav_dock.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';
import 'package:sunvine_scanner/shared/widgets/app_toast.dart';
import 'package:sunvine_scanner/shared/widgets/sunvine_logo.dart';

enum UpdateDialogOutcome { later, updated, dismissed }

Future<UpdateDialogOutcome> showAppUpdateDialog(
  BuildContext context,
  int build, {
  bool preview = false,
  Future<String?> Function()? download,
  ValueNotifier<int?>? updateProgress,
}) async {
  var busy = false;
  var retryInstall = false;
  var lastResult = '';
  var status = 'Build $build is available to install.';
  final outcome = await showDialog<UpdateDialogOutcome>(
    context: context,
    barrierDismissible: !busy,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setState) => PopScope(
        canPop: !busy,
        child: AlertDialog(
          title: const Text('Update available'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(preview ? '$status This is a preview.' : status),
              if (busy)
                ValueListenableBuilder<int?>(
                  valueListenable: updateProgress ?? ValueNotifier<int?>(null),
                  builder: (context, progress, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 12),
                      LinearProgressIndicator(
                        value: progress == null ? null : progress / 100,
                      ),
                      const SizedBox(height: 8),
                      Text(progress == null
                          ? 'Preparing update…'
                          : progress == 100
                              ? 'Verifying APK and opening installer…'
                              : '$progress%'),
                    ],
                  ),
                ),
            ],
          ),
          actions: [
            if (preview)
              TextButton(
                onPressed: () => Navigator.pop(
                    dialogContext, UpdateDialogOutcome.dismissed),
                child: const Text('Close preview'),
              )
            else ...[
              TextButton(
                onPressed: busy
                    ? null
                    : () => Navigator.pop(
                        dialogContext, UpdateDialogOutcome.later),
                child: const Text('Later'),
              ),
              TextButton(
                onPressed: busy || download == null
                    ? null
                    : () async {
                        try {
                          final cubit = context.read<ContinuousScannerCubit?>();
                          if (cubit != null && cubit.state.isSaving) {
                            setState(() {
                              status =
                                  'Stock submission in progress. Please wait.';
                            });
                            return;
                          }
                        } catch (_) {}

                        if (updateProgress != null) {
                          updateProgress.value = null;
                        }
                        setState(() => busy = true);
                        var message =
                            'Could not prepare the update. Try again.';
                        try {
                          final result = await download();
                          if (result == 'current' || result == 'installed') {
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext)
                                  .pop(UpdateDialogOutcome.updated);
                            }
                            return;
                          }
                          lastResult = result ?? '';
                          retryInstall = result == 'permission' ||
                              result == 'cancelled' ||
                              result == 'installer_error' ||
                              result == 'installer_opened';
                          message = switch (result) {
                            'permission' =>
                              'Allow "Install unknown apps" for Sunvine Scanner to continue.',
                            'cancelled' =>
                              'Installation was cancelled. Your verified download is ready to install.',
                            'installer_error' =>
                              'Android could not complete installation. Try installing again.',
                            'installer_opened' =>
                              'Confirm the update in the Android installer.',
                            _ => message,
                          };
                        } on PlatformException catch (error) {
                          message = error.message ?? message;
                        } catch (_) {
                          // Keep the update dialog available for retry.
                        }
                        if (!dialogContext.mounted) return;
                        setState(() {
                          busy = false;
                          status = message;
                        });
                      },
                child: Text(busy
                    ? 'Updating…'
                    : retryInstall
                        ? (lastResult == 'permission'
                            ? 'Grant permission'
                            : 'Install update')
                        : 'Update now'),
              ),
            ],
          ],
        ),
      ),
    ),
  );
  return outcome ??
      (preview ? UpdateDialogOutcome.dismissed : UpdateDialogOutcome.later);
}

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({
    super.key,
    this.onSignOut,
    this.adminClient,
    this.catalogClient,
    this.initialCanViewStock = false,
    this.initialCanEditStock = false,
  });

  final SupabaseClient? adminClient;
  final SupabaseClient? catalogClient;
  final VoidCallback? onSignOut;
  final bool initialCanViewStock;
  final bool initialCanEditStock;

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  bool get _supportsAppUpdate => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const _updateChannel = MethodChannel('sunvine/app-update');
  final _updateProgress = ValueNotifier<int?>(null);
  final _shorebirdService = ShorebirdService();
  int? _installedBuild;
  bool _checkingUpdate = false;
  DateTime? _lastUpdateCheck;
  int _activeTab = 0;
  bool _exporting = false;
  late bool _canViewStock;
  late bool _canEditStock;
  late final PageController _pageController;
  Timer? _statusWatchdog;
  RealtimeChannel? _realtimeSubscription;
  late final AppLifecycleListener _lifecycleListener;

  String get _versionDisplay {
    final patch = _shorebirdService.currentPatch;
    final versionStr = _installedBuild != null ? 'v1.0.2+$_installedBuild' : 'v1.0.2';
    if (patch != null) {
      return '$versionStr · patch $patch';
    }
    return versionStr;
  }

  @override
  void initState() {
    super.initState();
    unawaited(_shorebirdService.init().then((_) {
      if (mounted) setState(() {});
    }));
    if (_supportsAppUpdate) {
      _updateChannel.invokeMethod<int>('installedBuild').then((build) {
        if (mounted && build != null) {
          setState(() => _installedBuild = build);
        }
      });
    }
    if (_supportsAppUpdate && widget.catalogClient != null) {
      _updateChannel.setMethodCallHandler((call) async {
        if (mounted && call.method == 'updateProgress') {
          _updateProgress.value = call.arguments as int;
        }
      });
    }
    _canViewStock = widget.initialCanViewStock;
    _canEditStock = widget.initialCanEditStock;
    _pageController = PageController(initialPage: _activeTab);
    _lifecycleListener = AppLifecycleListener(onResume: () {
      unawaited(_checkAccountStatus());
      unawaited(_checkAppUpdate());
      unawaited(_shorebirdService.checkForUpdatesInBackground());
    });
    _setupAccountWatchdog();
    unawaited(_checkAccountStatus());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_checkAppUpdate());
        unawaited(_shorebirdService.checkForUpdatesInBackground());
      }
    });
  }

  int? _sessionDeferredVersion;
  DateTime? _sessionDeferredUntil;

  Future<bool> _isVersionDeferred(int version) async {
    final now = DateTime.now();
    if (_sessionDeferredVersion == version &&
        _sessionDeferredUntil != null &&
        now.isBefore(_sessionDeferredUntil!)) {
      return true;
    }
    try {
      final isDeferred = await _updateChannel.invokeMethod<bool>('isDeferred', {
        'version': version,
      });
      return isDeferred == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _deferUpdate(int version) async {
    final until = DateTime.now().add(const Duration(hours: 24));
    _sessionDeferredVersion = version;
    _sessionDeferredUntil = until;
    try {
      await _updateChannel.invokeMethod<bool>('rememberDeferred', {
        'version': version,
        'until': until.millisecondsSinceEpoch,
      });
    } catch (_) {
      // In-memory deferral remains active for session.
    }
  }

  bool _isSafeToPromptUpdate() {
    if (!mounted) return false;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return false;
    if (_activeTab != 0) return false;
    try {
      final cubit = context.read<ContinuousScannerCubit?>();
      if (cubit != null) {
        final state = cubit.state;
        if (state.isSaving || state.isReading || state.stagingItems.isNotEmpty) {
          return false;
        }
      }
    } catch (_) {}
    return true;
  }

  Future<void> _checkAppUpdate({bool manual = false}) async {
    if (!_supportsAppUpdate) return;
    final client = widget.catalogClient;
    final userId = client?.auth.currentUser?.id;
    if (client == null || userId == null) {
      if (manual) AppToast.error(context, 'Sign in to check for updates.');
      return;
    }
    if (_checkingUpdate) {
      if (manual) {
        AppToast.info(context, 'An update check is already in progress.');
      }
      return;
    }
    final now = DateTime.now();
    final lastCheck = _lastUpdateCheck;
    if (!manual &&
        lastCheck != null &&
        now.difference(lastCheck) < const Duration(minutes: 5)) {
      AppLogger.record(
          LogEvent.appUpdateCheck, LogCategory.lifecycle, LogOutcome.ignored);
      return;
    }
    if (!manual && !_isSafeToPromptUpdate()) {
      AppLogger.record(
          LogEvent.appUpdateCheck, LogCategory.lifecycle, LogOutcome.ignored);
      return;
    }
    _lastUpdateCheck = now;
    _checkingUpdate = true;
    final operation = AppLogger.operation();
    bool sessionIsCurrent() => mounted && client.auth.currentUser?.id == userId;
    try {
      final installed =
          await _updateChannel.invokeMethod<int>('installedBuild');
      if (installed != null && mounted) {
        setState(() => _installedBuild = installed);
      }
      if (installed == null) {
        AppLogger.record(LogEvent.appUpdateCheck, LogCategory.lifecycle,
            LogOutcome.unavailable,
            level: LogLevel.warning, operation: operation);
        if (manual && mounted && sessionIsCurrent()) {
          AppToast.error(context, 'Updates are unavailable for this build.');
        }
        return;
      }

      int? latestBuild;
      try {
        final response = await client.functions.invoke('scanner-update',
            body: {'action': 'check'}).timeout(const Duration(seconds: 12));
        final data = response.data;
        final latest = data is Map ? data['versionCode'] : null;
        if (latest is int && latest > 0) {
          latestBuild = latest;
        } else {
          AppLogger.record(LogEvent.appUpdateLookup, LogCategory.network,
              LogOutcome.rejected,
              level: LogLevel.warning, operation: operation, timed: true);
        }
      } catch (error) {
        AppLogger.record(LogEvent.appUpdateLookup, LogCategory.network,
            error is TimeoutException ? LogOutcome.timeout : LogOutcome.failed,
            level: LogLevel.warning,
            operation: operation,
            error: error,
            timed: true);
      }
      if (!sessionIsCurrent()) return;

      if (latestBuild == null) {
        AppLogger.record(LogEvent.appUpdateCheck, LogCategory.lifecycle,
            LogOutcome.fallback,
            operation: operation,
            timed: true,
            installedBuild: installed);
        if (manual && mounted && sessionIsCurrent()) {
          AppToast.error(context, 'Could not check for updates. Try again.');
        }
        return;
      }

      AppLogger.record(LogEvent.appUpdateCheck, LogCategory.lifecycle,
          LogOutcome.success,
          operation: operation,
          timed: true,
          installedBuild: installed,
          requiredBuild: latestBuild);

      if (latestBuild <= installed) {
        if (manual && mounted && sessionIsCurrent()) {
          AppToast.success(context, 'You are up to date.');
        }
        return;
      }

      if (!manual && await _isVersionDeferred(latestBuild)) {
        AppLogger.record(LogEvent.appUpdateCheck, LogCategory.lifecycle,
            LogOutcome.ignored,
            operation: operation);
        return;
      }

      if (!manual && !_isSafeToPromptUpdate()) {
        return;
      }

      try {
        await _updateChannel.invokeMethod<bool>('rememberRequired', {
          'version': latestBuild,
        });
      } catch (_) {}

      final outcome = await _showUpdateDialog(latestBuild, download: () async {
        final latest = await client.functions.invoke('scanner-update',
            body: {'action': 'check'}).timeout(const Duration(seconds: 12));
        final data = latest.data;
        final version = data is Map ? data['versionCode'] : null;
        if (version is! int || version <= installed) {
          if (version is int && version > 0) {
            await _updateChannel.invokeMethod<bool>('rememberRequired', {
              'version': version,
            });
            return 'current';
          }
          throw StateError('Update version is missing.');
        }
        final download = await client.functions.invoke('scanner-update', body: {
          'action': 'download',
          'versionCode': version,
        }).timeout(const Duration(seconds: 12));
        if (!mounted || client.auth.currentUser?.id != userId) return null;
        final metadata = download.data;
        final url = metadata is Map ? metadata['url'] : null;
        if (url is! String) throw StateError('Update link is missing.');
        final result =
            await _updateChannel.invokeMethod<String>('installUpdate', {
          'url': url,
          'version': version,
          'size': data is Map ? data['size'] : null,
          'sha256': data is Map ? data['sha256'] : null,
        });
        return result;
      });

      if (outcome == UpdateDialogOutcome.later) {
        await _deferUpdate(latestBuild);
      }
    } catch (error) {
      AppLogger.record(
          LogEvent.appUpdateCheck, LogCategory.lifecycle, LogOutcome.failed,
          level: LogLevel.warning,
          operation: operation,
          error: error,
          timed: true);
      if (manual && mounted && sessionIsCurrent()) {
        AppToast.error(context, 'Could not check for updates. Try again.');
      }
    } finally {
      _checkingUpdate = false;
    }
  }

  Future<UpdateDialogOutcome> _showUpdateDialog(int build, {
    bool preview = false,
    Future<String?> Function()? download,
  }) {
    return showAppUpdateDialog(
      context,
      build,
      preview: preview,
      download: download,
      updateProgress: _updateProgress,
    );
  }

  void _setupAccountWatchdog() {
    SupabaseClient? client;
    try {
      client = Supabase.instance.client;
    } catch (_) {}
    final uid = client?.auth.currentUser?.id;
    if (client == null || uid == null) return;

    try {
      _realtimeSubscription = client
          .channel('account-status-$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'scanner_users',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'id',
              value: uid,
            ),
            callback: (payload) {
              final newRecord = payload.newRecord;
              if (newRecord.isNotEmpty && newRecord['active'] == false) {
                _triggerDeactivationSignOut();
              }
            },
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.delete,
            schema: 'public',
            table: 'scanner_users',
            callback: (payload) {
              if (mounted &&
                  client?.auth.currentUser?.id == uid &&
                  payload.oldRecord['id'] == uid) {
                _triggerDeactivationSignOut();
              }
            },
          )
          .subscribe();
    } catch (_) {}

    _statusWatchdog = Timer.periodic(const Duration(seconds: 4), (_) {
      _checkAccountStatus();
    });
  }

  Future<void> _checkAccountStatus() async {
    SupabaseClient? client;
    try {
      client = Supabase.instance.client;
    } catch (_) {}
    final uid = client?.auth.currentUser?.id;
    if (client == null || uid == null || !mounted) return;
    try {
      Map<String, dynamic>? res;
      try {
        res = await client
            .from('scanner_users')
            .select('role,active,can_view_stock,can_edit_stock')
            .eq('id', uid)
            .maybeSingle();
      } catch (_) {
        try {
          res = await client
              .from('scanner_users')
              .select('role,active,can_view_stock')
              .eq('id', uid)
              .maybeSingle();
        } catch (_) {
          res = await client
              .from('scanner_users')
              .select('role,active')
              .eq('id', uid)
              .maybeSingle();
        }
      }
      if (!mounted || client.auth.currentUser?.id != uid) return;
      if (res == null || res['active'] != true) {
        _triggerDeactivationSignOut();
        return;
      }
      final allowed =
          res['role'] == 'super_admin' || res['can_view_stock'] == true;
      final editAllowed =
          res['role'] == 'super_admin' || res['can_edit_stock'] == true;
      if (_canViewStock != allowed || _canEditStock != editAllowed) {
        setState(() {
          _canViewStock = allowed;
          _canEditStock = editAllowed;
        });
      }
    } on PostgrestException catch (e) {
      if (!mounted || client.auth.currentUser?.id != uid) return;
      if (e.code == '42501' ||
          e.message.toLowerCase().contains('active scanner account required') ||
          e.message.toLowerCase().contains('deactivated')) {
        _triggerDeactivationSignOut();
      }
    } catch (_) {}
  }

  void _triggerDeactivationSignOut() {
    _statusWatchdog?.cancel();
    _realtimeSubscription?.unsubscribe();
    SunvineScannerApp.deactivationNotice.value =
        'Your scanner account is deactivated. Contact your administrator.';
    if (widget.onSignOut != null) {
      widget.onSignOut!();
    } else {
      try {
        Supabase.instance.client.auth.signOut();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    if (_supportsAppUpdate && widget.catalogClient != null) _updateChannel.setMethodCallHandler(null);
    _updateProgress.dispose();
    _statusWatchdog?.cancel();
    _realtimeSubscription?.unsubscribe();
    _lifecycleListener.dispose();
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _openReturn() async {
    String serial = '';
    String brand = '';
    String action = 'RETURN';
    final form = GlobalKey<FormState>();
    final colors = AppColors.of(context);
    final movement =
        await showDialog<({String serial, String brand, String action})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          actionsPadding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.sheet),
            side: BorderSide(color: colors.separator, width: 1),
          ),
          title: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: colors.accentTint,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: colors.accentBorder),
                ),
                child: Icon(
                  LucideIcons.undo2,
                  size: 16,
                  color: colors.accentText,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Return or inspection'),
              ),
            ],
          ),
          content: SizedBox(
            width: 360,
            child: Form(
              key: form,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      textInputAction: TextInputAction.next,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        suffixIcon: ScannerKeyboardButton(),
                        suffixIconConstraints: BoxConstraints(),
                        labelText: 'Exact serial',
                      ),
                      validator: (value) => value?.trim().isNotEmpty == true
                          ? null
                          : 'Enter a serial',
                      onSaved: (value) => serial = value!.trim(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      textInputAction: TextInputAction.done,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        suffixIcon: ScannerKeyboardButton(),
                        suffixIconConstraints: BoxConstraints(),
                        labelText: 'Brand',
                      ),
                      validator: (value) => value?.trim().isNotEmpty == true
                          ? null
                          : 'Enter the brand',
                      onSaved: (value) => brand = value!.trim(),
                    ),
                    const SizedBox(height: 14),
                    AppDropdown<String>(
                      label: 'Movement',
                      value: action,
                      searchable: false,
                      items: const [
                        AppDropdownItem(
                            value: 'RETURN', label: 'Receive into quarantine'),
                        AppDropdownItem(
                            value: 'AVAILABLE', label: 'Inspection passed'),
                        AppDropdownItem(
                            value: 'DAMAGED', label: 'Mark damaged'),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          setDialogState(() => action = value);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (!form.currentState!.validate()) return;
                form.currentState!.save();
                Navigator.pop(dialogContext,
                    (serial: serial, brand: brand, action: action));
              },
              child: const Text('Submit'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || movement == null) return;
    String message;
    var ok = false;
    try {
      final status = await context.read<SupabaseService>().updateReturn(
            serial: movement.serial,
            brand: movement.brand,
            disposition: movement.action == 'RETURN' ? null : movement.action,
          );
      message = 'Stock status updated to $status.';
      ok = true;
      if (mounted) {
        context.read<DashboardCubit>().loadStockSummary(afterWrite: true);
      }
    } catch (_) {
      message =
          'Movement not confirmed. Check access, stock status and connection.';
    }
    if (mounted) {
      if (ok) {
        AppToast.success(context, message);
      } else {
        AppToast.error(context, message);
      }
    }
  }

  Future<void> _openDispatchHistory() async {
    setState(() => _exporting = true);
    final service = context.read<SupabaseService>();
    try {
      final recent = await service.getRecentDispatches();
      if (!mounted) return;
      final session = await showDialog<DispatchSessionModel>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('Recent dispatches'),
          children: [
            if (recent.isEmpty)
              const SimpleDialogOption(
                  child: Text('No dispatches in this warehouse.')),
            for (final dispatch in recent)
              SimpleDialogOption(
                onPressed: () => Navigator.of(dialogContext).pop(dispatch),
                child: ListTile(
                  title: Text(dispatch.partyName),
                  subtitle: Text(
                      '${dispatch.dispatchDate} · ${dispatch.challanNo ?? dispatch.id}'),
                  trailing: const Icon(Icons.download_outlined),
                ),
              ),
          ],
        ),
      );
      if (session == null || !mounted) return;
      final items = await service.getDispatchItemsForSessions([session.id]);
      if (items.length != session.totalPanels + session.totalInverters) {
        throw StateError('The saved dispatch has missing lines.');
      }
      final file = await ExcelExportService.generateDispatchExcel(
        dispatchId: session.id,
        partyName: session.partyName,
        dispatchDate: session.dispatchDate,
        challanNo: session.challanNo,
        vehicleNo: session.vehicleNo,
        remarks: session.remarks,
        location: session.location,
        items: items,
      );
      if (mounted) {
        await ExcelExportService.shareExcelFile(file, 'Sunvine Dispatch');
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(context, 'Could not export the saved dispatch. Try again.');
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: colors.bgGrouped,
      extendBody: false,
      drawer: Drawer(
        backgroundColor: colors.bgCell,
        child: SafeArea(
          minimum: EdgeInsets.only(
            bottom: AppTheme.bottomBarClearance(
              context,
              extra: 8.0,
              minClearance: 16.0,
            ),
          ),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    if (_supportsAppUpdate && widget.catalogClient != null)
                      ListTile(
                        leading: const Icon(Icons.system_update),
                        title: const Text('Check for Updates'),
                        subtitle: _shorebirdService.isAvailable
                            ? Text(_shorebirdService.patchLabel)
                            : null,
                        onTap: () {
                          Navigator.of(context).pop();
                          unawaited(_checkAppUpdate(manual: true));
                          unawaited(
                              _shorebirdService.checkForUpdatesInBackground());
                        },
                      ),
                    if (_supportsAppUpdate && kDebugMode)
                      ListTile(
                        leading: const Icon(Icons.system_update),
                        title: const Text('Preview update popup'),
                        onTap: () {
                          Navigator.of(context).pop();
                          unawaited(_showUpdateDialog(999, preview: true));
                        },
                      ),
                    if (widget.adminClient != null)
                      ListTile(
                          leading: const Icon(Icons.manage_accounts),
                          title: const Text('User Management'),
                          onTap: () {
                            final nav = Navigator.of(context);
                            nav.pop();
                            nav.push(MaterialPageRoute<void>(
                                builder: (_) => UserManagementScreen(
                                    client: widget.adminClient!)));
                          }),
                    if (_canEditStock)
                      ListTile(
                        leading: const Icon(LucideIcons.clipboardPenLine),
                        title: const Text('Inward Batches & Audit'),
                        onTap: () {
                          final nav = Navigator.of(context);
                          final cubit = context.read<DashboardCubit>();
                          nav.pop();
                          nav.push(MaterialPageRoute<void>(
                            builder: (_) => InwardBatchesScreen(
                              dashboardCubit: cubit,
                              client: widget.catalogClient,
                            ),
                          ));
                        },
                      ),
                    if (_canViewStock)
                      ListTile(
                        leading: const Icon(LucideIcons.boxes),
                        title: const Text('Stock & Series Explorer'),
                        onTap: () {
                          final nav = Navigator.of(context);
                          final cubit = context.read<DashboardCubit>();
                          nav.pop();
                          nav.push(MaterialPageRoute<void>(
                            builder: (_) => StockExplorerScreen(
                              dashboardCubit: cubit,
                            ),
                          ));
                        },
                      ),
                    ListTile(
                      leading: const Icon(Icons.menu_book_outlined),
                      title: const Text('Scanner Manual'),
                      onTap: () {
                        final navigator = Navigator.of(context);
                        navigator.pop();
                        navigator.push<void>(MaterialPageRoute(
                          builder: (_) => const ScannerManualPage(),
                        ));
                      },
                    ),
                    const Divider(height: 16, indent: 16, endIndent: 16),
                    ValueListenableBuilder<ThemeMode>(
                      valueListenable: appThemeMode,
                      builder: (context, _, __) {
                        final isDark =
                            Theme.of(context).brightness == Brightness.dark;
                        return ListTile(
                          leading: Icon(
                            isDark ? LucideIcons.moon : LucideIcons.sun,
                          ),
                          title: const Text('Dark Mode'),
                          trailing: Switch.adaptive(
                            value: isDark,
                            activeTrackColor: colors.accentFill,
                            inactiveTrackColor: isDark
                                ? const Color(0xFF3A3A3C)
                                : const Color(0xFFC7C7CC),
                            thumbColor: const WidgetStatePropertyAll(
                              Colors.white,
                            ),
                            trackOutlineColor: const WidgetStatePropertyAll(
                              Colors.transparent,
                            ),
                            onChanged: (_) => toggleDarkMode(context),
                          ),
                          onTap: () => toggleDarkMode(context),
                        );
                      },
                    ),
                    if (widget.onSignOut != null)
                      ListTile(
                        leading: const Icon(Icons.logout),
                        title: const Text('Sign out'),
                        onTap: () {
                          Navigator.of(context).pop();
                          widget.onSignOut!();
                        },
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      _versionDisplay,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.labelSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                    ),
                    Text(
                      'made with ♥ by shubhhh.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.labelSecondary,
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        toolbarHeight: 58,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        backgroundColor: colors.bgGrouped,
        foregroundColor: colors.label,
        systemOverlayStyle:
            AppTheme.systemOverlayStyle(Theme.of(context).brightness),
        leading: Builder(
          builder: (drawerContext) => IconButton(
            tooltip: 'Menu',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: Icon(LucideIcons.menu, size: 21, color: colors.label),
            onPressed: () => Scaffold.of(drawerContext).openDrawer(),
          ),
        ),
        titleSpacing: 4,
        title: const SunvineLogo(height: 27),
        actions: [
          Container(
            height: 40,
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: colors.bgCell,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: colors.separator, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_activeTab == 0)
                  _AppBarAction(
                    tooltip: 'Return or inspection',
                    icon: LucideIcons.undo2,
                    color: colors.label,
                    onPressed: _openReturn,
                  ),
                _AppBarAction(
                  tooltip: 'Dispatch history and export',
                  icon: LucideIcons.history,
                  color: _exporting ? colors.labelSecondary : colors.label,
                  onPressed: _exporting ? null : _openDispatchHistory,
                ),
                _AppBarAction(
                  tooltip: 'Refresh Stock',
                  icon: LucideIcons.refreshCw,
                  iconSize: 17,
                  color: colors.label,
                  onPressed: () {
                    context.read<DashboardCubit>().loadStockSummary();
                    _checkAccountStatus();
                  },
                ),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: PageView(
          controller: _pageController,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            const StockDashboardView(),
            ContinuousScannerView(
              active: _activeTab == 1,
              catalogClient: widget.catalogClient,
            ),
          ],
        ),
      ),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : ColoredBox(
              color: colors.bgGrouped,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: colors.separator, width: 0.5),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  minimum: EdgeInsets.only(
                    bottom: AppTheme.bottomBarClearance(
                      context,
                      extra: 0.0,
                      minClearance: 10.0,
                    ),
                  ),
                  child: BlocSelector<ContinuousScannerCubit,
                      ContinuousScannerState, int>(
                    selector: (state) => state.stagingItems.length,
                    builder: (context, stagingCount) {
                      return BottomNavDock(
                        activeIndex: _activeTab,
                        stagingCount: stagingCount,
                        onIndexChanged: (idx) {
                          if (idx == _activeTab) return;
                          FocusManager.instance.primaryFocus?.unfocus();
                          setState(() => _activeTab = idx);
                          if (reduceMotion) {
                            _pageController.jumpToPage(idx);
                          } else {
                            _pageController.animateToPage(
                              idx,
                              duration: const Duration(milliseconds: 240),
                              curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                            );
                          }
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
    );
  }
}

class _AppBarAction extends StatelessWidget {
  const _AppBarAction({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onPressed,
    this.iconSize = 18,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: iconSize, color: color),
    );
  }
}
