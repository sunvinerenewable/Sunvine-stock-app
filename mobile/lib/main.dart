import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'config/supabase_config.dart';
import 'config/theme.dart';
import 'services/supabase_service.dart';
import 'blocs/dashboard/dashboard_cubit.dart';
import 'blocs/scanner/continuous_scanner_cubit.dart';
import 'blocs/party/party_cubit.dart';
import 'views/splash/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Supabase Client
  final url = SupabaseConfig.url;
  final anonKey = SupabaseConfig.anonKey;

  if (url.isNotEmpty && anonKey.isNotEmpty) {
    try {
      await Supabase.initialize(
        url: url,
        anonKey: anonKey,
      );
    } catch (e) {
      debugPrint('Supabase initialization error: $e');
    }
  } else {
    debugPrint('Supabase credentials not found in environment');
  }

  runApp(const SunvineScannerApp());
}

class SunvineScannerApp extends StatelessWidget {
  const SunvineScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    final supabaseService = SupabaseService();

    return MultiBlocProvider(
      providers: [
        BlocProvider<DashboardCubit>(
          create: (_) => DashboardCubit(supabaseService),
        ),
        BlocProvider<ContinuousScannerCubit>(
          create: (_) => ContinuousScannerCubit(supabaseService),
        ),
        BlocProvider<PartyCubit>(
          create: (_) => PartyCubit(supabaseService),
        ),
      ],
      child: MaterialApp(
        title: 'Sunvine Scanner',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        home: const SplashScreen(),
      ),
    );
  }
}
