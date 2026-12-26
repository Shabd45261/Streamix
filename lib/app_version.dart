/// Single source of truth for the user-visible release version.
///
/// Keep in sync with `pubspec.yaml` (`version:`), `update_service.dart` and
/// the NSIS installer script. `test/version_test.dart` enforces this.
const String kAppVersion = '1.1.4';
const String kAppBuild = '289';
const String kAppVersionLabel = '$kAppVersion+$kAppBuild';
const String kAppUserAgent = 'Streamix/$kAppVersion';
