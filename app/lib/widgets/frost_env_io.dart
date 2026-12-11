import 'dart:io' show Platform;

bool glassDisabledByEnvironment() {
  try {
    return Platform.environment['SYNCNOTES_GLASS'] == '0';
  } catch (_) {
    return false;
  }
}
