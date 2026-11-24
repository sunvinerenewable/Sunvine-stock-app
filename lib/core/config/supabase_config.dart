class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  // Table Names
  static const String tableParties = 'parties';
  static const String tableBrands = 'brands';
  static const String tableInventoryStock = 'inventory_stock';
  static const String tableInwardBatches = 'inward_batches';
  static const String tableDispatchSessions = 'dispatch_sessions';
  static const String tableDispatchItems = 'dispatch_items';
}
