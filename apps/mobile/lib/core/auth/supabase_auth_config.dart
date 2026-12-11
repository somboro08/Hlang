/// Public Supabase Auth configuration.
///
/// The project URL is not a secret. Keep the publishable key configurable at
/// build time; never put a secret/service-role key in a mobile build.
class SupabaseAuthConfig {
  static const projectUrl = String.fromEnvironment(
    'HLANG_SUPABASE_URL',
    defaultValue: 'https://yeocimdvrjseybsfxlll.supabase.co',
  );

  static const publishableKey = String.fromEnvironment(
    'HLANG_SUPABASE_PUBLISHABLE_KEY',
  );
}
