import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:securechat_mobile/core/crypto/cert_verifier.dart';
import 'package:securechat_mobile/state/remember_store.dart';

void main() {
  group('extractCertificatePem', () {
    const body = 'MIIBszCCAVmgAwIBAgIUQ0FfVEVTVA==';
    const pem = '-----BEGIN CERTIFICATE-----\n$body\n-----END CERTIFICATE-----';

    test('returns a plain ca.crt unchanged apart from the final newline', () {
      expect(extractCertificatePem(pem), '$pem\n');
    });

    test('finds the certificate inside a Markdown note', () {
      final markdown = '# Sunucu CA\n\nSertifika:\n\n```\n$pem\n```\n\nKopyala ve yapıştır.\n';
      expect(extractCertificatePem(markdown), '$pem\n');
    });

    test('cleans Windows line endings and indentation', () {
      final text = '  -----BEGIN CERTIFICATE-----\r\n  $body\r\n  -----END CERTIFICATE-----\r\n';
      expect(extractCertificatePem(text), '$pem\n');
    });

    test('takes the first of several certificates', () {
      final first = extractCertificatePem('$pem\n-----BEGIN CERTIFICATE-----\nOTHER\n-----END CERTIFICATE-----');
      expect(first, contains(body));
      expect(first, isNot(contains('OTHER')));
    });

    test('returns null when there is no certificate', () {
      expect(extractCertificatePem('just some notes'), isNull);
      expect(extractCertificatePem('-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----'), isNull);
    });
  });

  group('RememberStore', () {
    final start = DateTime(2026, 11, 30, 12);

    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('returns nothing before anything was saved', () async {
      expect(await RememberStore(scope: 'srv').load(), isNull);
    });

    test('keeps the credentials for 30 days', () async {
      final store = RememberStore(scope: 'srv');
      await store.save('emu_ali', 'correct-horse', now: start);

      final day29 = await store.load(now: start.add(const Duration(days: 29, hours: 23)));
      expect(day29?.username, 'emu_ali');
      expect(day29?.password, 'correct-horse');
    });

    test('drops them after 30 days and deletes the entry', () async {
      final store = RememberStore(scope: 'srv');
      await store.save('emu_ali', 'correct-horse', now: start);

      expect(await store.load(now: start.add(const Duration(days: 30, minutes: 1))), isNull);
      // Even if the clock goes back, the expired entry is gone.
      expect(await store.load(now: start), isNull);
    });

    test('clear forgets them', () async {
      final store = RememberStore(scope: 'srv');
      await store.save('emu_ali', 'correct-horse', now: start);
      await store.clear();

      expect(await store.load(now: start), isNull);
    });

    test('a damaged entry is treated as expired', () async {
      FlutterSecureStorage.setMockInitialValues({'remember': 'not json'});
      expect(await RememberStore(scope: 'srv').load(), isNull);
    });
  });
}
