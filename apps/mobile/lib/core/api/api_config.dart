/// Runtime API configuration.
///
/// Override on physical devices or production builds with:
/// --dart-define=HLANG_API_BASE_URL=https://api.example.com
class ApiConfig {
  static const baseUrl = String.fromEnvironment(
    'HLANG_API_BASE_URL',
    defaultValue: 'https://hlang.onrender.com',
  );
}
