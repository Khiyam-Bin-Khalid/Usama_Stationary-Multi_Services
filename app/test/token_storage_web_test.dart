@TestOn('browser')
library;

// Run with: flutter test --platform chrome test/token_storage_web_test.dart
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:flutter_secure_storage_web/flutter_secure_storage_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:usama_book_depot/data/remote/token_storage.dart';

void main() {
  test('the first sign-in in a new browser can be read back', () async {
    FlutterSecureStoragePlatform.instance = FlutterSecureStorageWeb(); // tests don't register plugins
    await const FlutterSecureStorage().deleteAll(); // no encryption key yet
    final storage = TokenStorage();
    await storage.save(accessToken: 'access', refreshToken: 'refresh', role: 'customer');
    expect(await storage.accessToken, 'access');
    expect(await storage.refreshToken, 'refresh');
    expect(await storage.role, 'customer');
    expect(await storage.isLoggedOut, isFalse);
  });
}
