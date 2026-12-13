/// License signing and key storage. Only the Zahi Tech License Generator
/// imports this library; the customer app must never import it.
library;

export 'src/license.dart' show License, LicenseSigner, LicenseError, ActivationCode, LicenseVerifier, encodeB64, decodeB64;
export 'src/vault.dart';
