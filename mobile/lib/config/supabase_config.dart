class SupabaseConfig {
  // Replace these with your actual Supabase project credentials or pass via --dart-define
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://sunvine-inventory.supabase.co',
  );

  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'public-anon-key',
  );

  // Table Names
  static const String tableParties = 'parties';
  static const String tableInventoryStock = 'inventory_stock';
  static const String tableInwardBatches = 'inward_batches';
  static const String tableDispatchSessions = 'dispatch_sessions';
  static const String tableDispatchItems = 'dispatch_items';
}
