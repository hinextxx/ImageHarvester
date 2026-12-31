import CryptoKit
import Foundation

// Verify the generated signatures with the application's embedded public key.
let arguments = CommandLine.arguments
guard arguments.count >= 4, arguments.count.isMultiple(of: 2),
    let keyData = Data(base64Encoded: arguments[1])
else { fatalError("Missing public key, archive or signature") }
let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
for index in stride(from: 2, to: arguments.count, by: 2) {
    let url = URL(fileURLWithPath: arguments[index])
    let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
    guard let signature = Data(base64Encoded: arguments[index + 1]),
        key.isValidSignature(signature, for: bytes)
    else {
        FileHandle.standardError.write(Data("Update signature does not match the app's public key.\n".utf8))
        exit(1)
    }
}
