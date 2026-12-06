import 'dart:convert';
import 'dart:typed_data';

import 'package:asn1lib/asn1lib.dart';
import 'package:basic_utils/basic_utils.dart';
import 'package:pointycastle/export.dart';

class CertificateException implements Exception {
  const CertificateException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Finds the first PEM certificate inside [text], which may be a ca.crt or any file that contains one,
/// such as a Markdown note with the certificate in a code block. Returns null when there is none.
String? extractCertificatePem(String text) {
  final match = RegExp(r'-----BEGIN CERTIFICATE-----[\s\S]*?-----END CERTIFICATE-----').firstMatch(text);
  if (match == null) return null;
  // Indentation and Windows line endings from the surrounding file would break the base64 body.
  final lines = match[0]!.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty);
  return '${lines.join('\n')}\n';
}

/// The parts of an X.509 certificate the client needs.
class ParsedCertificate {
  const ParsedCertificate({
    required this.commonName,
    required this.notBefore,
    required this.notAfter,
    required this.publicKey,
    required this.tbsBytes,
    required this.signature,
    required this.fingerprint,
  });

  final String? commonName;
  final DateTime notBefore;
  final DateTime notAfter;
  final RSAPublicKey publicKey;
  final Uint8List tbsBytes;
  final Uint8List signature;

  /// SHA-256 of the DER encoding as lowercase hex (CertificateFingerprint.cs). Changes when the owner
  /// moves to a new device.
  final String fingerprint;

  static const _commonNameOid = '2.5.4.3';

  /// Certificate ::= SEQUENCE { tbsCertificate, signatureAlgorithm, signatureValue }
  factory ParsedCertificate.fromPem(String pem) {
    try {
      final der = CryptoUtils.getBytesFromPEMString(pem);
      final cert = ASN1Parser(der).nextObject() as ASN1Sequence;
      final tbs = cert.elements[0] as ASN1Sequence;
      final signatureBits = cert.elements[2] as ASN1BitString;

      // TBSCertificate: [0] version (explicit, optional), serial, signature, issuer, validity, subject, spki...
      var i = tbs.elements[0].tag == 0xA0 ? 1 : 0;
      i += 3; // serialNumber, signature algorithm, issuer
      final validity = tbs.elements[i++] as ASN1Sequence;
      final subject = tbs.elements[i++] as ASN1Sequence;
      final spki = tbs.elements[i] as ASN1Sequence;

      return ParsedCertificate(
        commonName: _commonName(subject),
        notBefore: _time(validity.elements[0]),
        notAfter: _time(validity.elements[1]),
        publicKey: CryptoUtils.rsaPublicKeyFromDERBytes(spki.encodedBytes),
        tbsBytes: tbs.encodedBytes,
        // The first content byte of a BIT STRING counts unused bits and is always 0 for signatures.
        signature: Uint8List.sublistView(signatureBits.valueBytes(), 1),
        fingerprint: SHA256Digest().process(der).map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      );
    } on CertificateException {
      rethrow;
    } catch (e) {
      throw CertificateException('Certificate could not be parsed: $e');
    }
  }

  static String? _commonName(ASN1Sequence name) {
    for (final rdn in name.elements.cast<ASN1Set>()) {
      final attribute = rdn.elements.first as ASN1Sequence;
      final oid = attribute.elements[0] as ASN1ObjectIdentifier;
      if (oid.identifier == _commonNameOid) {
        return utf8.decode(attribute.elements[1].valueBytes());
      }
    }
    return null;
  }

  static DateTime _time(ASN1Object value) => value is ASN1UtcTime
      ? value.dateTimeValue
      : (value as ASN1GeneralizedTime).dateTimeValue;
}

/// Checks certificates against one server's CA certificate, imported in the server settings (the client's only trust anchor).
class CertVerifier {
  CertVerifier(String caPem) : _ca = ParsedCertificate.fromPem(caPem);

  final ParsedCertificate _ca;

  /// Throws [CertificateException] unless [pem] is signed by the CA, currently valid and
  /// issued to [expectedUsername]. Returns the parsed certificate for its public key.
  ParsedCertificate verify(String pem, String expectedUsername, {DateTime? now}) {
    final cert = ParsedCertificate.fromPem(pem);

    // The CA signs with RSA PKCS#1 v1.5 and SHA-256 (CertificateAuthority.cs).
    final signer = RSASigner(SHA256Digest(), '0609608648016503040201')
      ..init(false, PublicKeyParameter<RSAPublicKey>(_ca.publicKey));
    bool signedByCa;
    try {
      signedByCa = signer.verifySignature(cert.tbsBytes, RSASignature(cert.signature));
    } on ArgumentError {
      signedByCa = false;
    }
    if (!signedByCa) {
      throw const CertificateException('Certificate is not signed by the trusted CA.');
    }

    final at = (now ?? DateTime.now()).toUtc();
    if (at.isBefore(cert.notBefore) || at.isAfter(cert.notAfter)) {
      throw const CertificateException('Certificate is expired or not yet valid.');
    }
    if (cert.commonName != expectedUsername) {
      throw CertificateException('Certificate belongs to "${cert.commonName}", not "$expectedUsername".');
    }
    return cert;
  }
}
