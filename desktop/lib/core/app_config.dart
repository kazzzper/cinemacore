/// Build-time release identity injected via `--dart-define`, matching
/// `scripts/version --env` and `web/README.md`.
class AppConfig {
  const AppConfig._();

  static const String desktopVersion = String.fromEnvironment(
    'DESKTOP_VERSION',
    defaultValue: '0.0.1',
  );

  static const String version = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '0.0.0-dev',
  );

  static const String buildNumber = String.fromEnvironment(
    'BUILD_NUMBER',
    defaultValue: '1',
  );

  static const String commit = String.fromEnvironment(
    'APP_COMMIT',
    defaultValue: 'local',
  );

  static const String sidecarPath = String.fromEnvironment(
    'CINEMACORE_SIDECAR_PATH',
    defaultValue: '',
  );

  static String get displayVersion =>
      'desktop v$desktopVersion · core v$version ($buildNumber) $commit';
}
