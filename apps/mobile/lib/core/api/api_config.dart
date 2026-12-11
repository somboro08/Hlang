/// Runtime API configuration.
///
/// Override on physical devices or production builds with:
/// --dart-define=HLANG_API_BASE_URL=https://api.example.com
class ApiConfig {
  const ApiConfig._();

  static const baseUrl = String.fromEnvironment(
    'HLANG_API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );
}
