import 'dart:async';
import 'dart:io';

import '../core/crypto/cert_verifier.dart';
import '../core/crypto/key_store.dart';
import '../core/protocol/packet.dart';
import '../core/protocol/payloads.dart';
import '../l10n/app_localizations.dart';
import '../services/chat_client.dart';
import '../state/servers.dart';

/// Turns whatever the client threw into a sentence for the user.
String errorText(AppLocalizations l, Object error) => switch (error) {
      ServerError(:final code) => switch (code) {
          ErrorCodes.authFailed => l.errAuthFailed,
          ErrorCodes.usernameTaken => l.errUsernameTaken,
          ErrorCodes.serverFull => l.errServerFull,
          ErrorCodes.userNotFound => l.errUserNotFound,
          ErrorCodes.badRequest => l.errBadRequest,
          ErrorCodes.invalidCsr => l.errInvalidCsr,
          ErrorCodes.notAMember => l.errNotMember,
          ErrorCodes.deviceReplaced => l.errDeviceReplaced,
          _ => l.errGeneric,
        },
      WrongPasswordException() => l.errWrongPassword,
      NoIdentityException() => l.errNoIdentity,
      CertificateException() => l.errCertificate,
      CaMissingException() => l.errCaMissing,
      TlsException() => l.errTls,
      SocketException() || TimeoutException() => l.errNetwork,
      _ => l.errGeneric,
    };
