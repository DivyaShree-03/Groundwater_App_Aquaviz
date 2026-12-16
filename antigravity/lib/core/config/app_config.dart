class AppConfig {
  static const String appName = 'NOVA';
  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://127.0.0.1:8000',
  );

  // Timeouts
  static const int connectTimeout = 30000;
  static const int receiveTimeout = 30000;

  // Pagination
  static const int defaultPageSize = 20;

  // Feature Flags
  static const bool enableLogging = true;
  static const bool useMockData = false;
}
