// The Touch ID helper of mail.py (features/mail.md), compiled on the user's Mac by `mail.py setup`.
//   mail-touch check                    can Touch ID be used now? Shows no prompt
//   mail-touch seal FILE < secret       lock stdin with a new key of this Mac's chip, write FILE
//   mail-touch open FILE SECONDS TEXT   ask for a finger, print the secret; closes its prompt after SECONDS
// Exit 3: the user pressed Cancel. 4: Touch ID can't be used, didn't accept the finger, or nobody answered.
// 1: anything else, a FILE this Mac can't open included. A 3 or 4 prints `LA CODE`, macOS's LAError code. The key takes a finger only, no typed way in.
import CryptoKit
import Foundation
import LocalAuthentication

struct Sealed: Codable { let key, encapsulated, box: Data }
typealias EnclaveKey = SecureEnclave.P256.KeyAgreement.PrivateKey
let suite = HPKE.Ciphersuite.P256_SHA256_AES_GCM_256
let info = Data("session-orchestration-mail".utf8)

func fail(_ text: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data((text + "\n").utf8))
    exit(code)
}

// The LAError behind a failed unlock: the error itself, or one it wraps. Nil when macOS named none.
func laCode(_ error: Error) -> Int? {
    var next: NSError? = error as NSError
    while let e = next {
        if e.domain == LAErrorDomain { return e.code }
        next = e.userInfo[NSUnderlyingErrorKey] as? NSError
    }
    return nil
}

let args = CommandLine.arguments
do {
    if args.count == 2, args[1] == "check" {
        var error: NSError?
        guard LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        else { fail("LA \(error?.code ?? 0)", 4) }
    } else if args.count == 3, args[1] == "seal" {
        let secret = FileHandle.standardInput.readDataToEndOfFile()
        if secret.isEmpty { fail("nothing to lock", 1) }
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .biometryAny], nil)
        else { fail("cannot create the access rule", 1) }
        let key = try EnclaveKey(accessControl: access)
        var sender = try HPKE.Sender(recipientKey: key.publicKey, ciphersuite: suite, info: info)
        let box = try sender.seal(secret)
        let out = try JSONEncoder().encode(
            Sealed(key: key.dataRepresentation, encapsulated: sender.encapsulatedKey, box: box))
        try out.write(to: URL(fileURLWithPath: args[2]), options: .atomic)
    } else if args.count == 5, args[1] == "open", let seconds = Double(args[3]) {
        let s = try JSONDecoder().decode(Sealed.self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
        let context = LAContext()
        context.localizedReason = args[4]
        let key = try EnclaveKey(dataRepresentation: s.key, authenticationContext: context)
        // the prompt belongs to this process: take it back before giving up, whatever became of the caller
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) {
            context.invalidate()
            sleep(1)
            fail("LA \(LAError.appCancel.rawValue)", 4)
        }
        do {
            var recipient = try HPKE.Recipient(
                privateKey: key, ciphersuite: suite, info: info, encapsulatedKey: s.encapsulated)
            FileHandle.standardOutput.write(try recipient.open(s.box))
        } catch {
            let code = laCode(error), e = error as NSError
            // without an LAError only the chip's own cancelled, not authenticated and must authenticate are about the
            // finger; the rest is a damaged file or another Mac's
            if code == nil, e.domain != "CryptoTokenKit" || ![-4, -5, -9].contains(e.code) { throw error }
            fail("LA \(code ?? 0) (\(e.domain) \(e.code))", code == LAError.userCancel.rawValue ? 3 : 4)
        }
    } else { fail("usage: mail-touch check | seal FILE | open FILE SECONDS TEXT", 1) }
} catch {
    let e = error as NSError
    fail("mail-touch: \(e.domain) \(e.code)", 1)
}
