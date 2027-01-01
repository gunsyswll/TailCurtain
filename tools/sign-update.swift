// Write update.json for a release, signed with the key that only the developer has.
//
//   sign-update new-key <key file>                                  make a key, print its public half
//   sign-update <key file> <zip> <version> <minimum macOS>          notes on standard input, one per line
import CryptoKit
import Foundation

struct Release: Encodable { var version, minimumSystem: String; var size: Int; var sha256: String; var notes: [String] }
struct Signed: Encodable { var release, signature: Data }

let a = CommandLine.arguments
func stop(_ s: String) -> Never { FileHandle.standardError.write((s + "\n").data(using: .utf8)!); exit(1) }

if a.count == 3, a[1] == "new-key" {
    guard !FileManager.default.fileExists(atPath: a[2]) else { stop("\(a[2]) exists already") }
    let k = Curve25519.Signing.PrivateKey()
    guard FileManager.default.createFile(atPath: a[2], contents: k.rawRepresentation.base64EncodedData(), attributes: [.posixPermissions: 0o600]) else { stop("cannot write \(a[2])") }
    print(k.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}
guard a.count == 5, let text = try? String(contentsOfFile: a[1], encoding: .utf8), let raw = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw), let zip = FileManager.default.contents(atPath: a[2]) else { stop("see the top of tools/sign-update.swift") }
var notes: [String] = []
while let l = readLine() { if !l.isEmpty { notes.append(l) } }
guard !notes.isEmpty else { stop("no release notes") }
let r = try JSONEncoder().encode(Release(version: a[3], minimumSystem: a[4], size: zip.count, sha256: SHA256.hash(data: zip).map { String(format: "%02x", $0) }.joined(), notes: notes))
FileHandle.standardError.write("signed for public key \(key.publicKey.rawRepresentation.base64EncodedString())\n".data(using: .utf8)!)
print(String(data: try JSONEncoder().encode(Signed(release: r, signature: key.signature(for: r))), encoding: .utf8)!)
