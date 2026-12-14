// Prints the Sparkle EdDSA public key (SUPublicEDKey) for a private key read from
// stdin, in the base64 format `generate_keys -x` exports. Lets CI derive the
// public key from the one SPARKLE_PRIVATE_KEY secret, so the two can't drift.
//
//   swift scripts/sparkle-public-key.swift < sparkle_private_key
import CryptoKit
import Foundation

let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
    .trimmingCharacters(in: .whitespacesAndNewlines)
guard let secret = Data(base64Encoded: input) else {
    FileHandle.standardError.write(Data("Private key is not valid base64\n".utf8))
    exit(1)
}

switch secret.count {
case 32: // current format: the Ed25519 seed
    let key = try Curve25519.Signing.PrivateKey(rawRepresentation: secret)
    print(key.publicKey.rawRepresentation.base64EncodedString())
case 96: // older format: 64-byte private key followed by the public key
    print(secret.suffix(32).base64EncodedString())
default:
    FileHandle.standardError.write(Data("Expected a 32 or 96 byte key, got \(secret.count) bytes\n".utf8))
    exit(1)
}
