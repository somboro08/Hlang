/// Runtime API configuration.
///
/// Override for local development or a different deployment with:
/// --dart-define=HLANG_API_BASE_URL=http://10.0.2.2:8080
class ApiConfig {
  static const baseUrl = String.fromEnvironment(
    'HLANG_API_BASE_URL',
    defaultValue: 'https://hlang.onrender.com',
  );
}
