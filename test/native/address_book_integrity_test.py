"""Run production iOS address-book verification on macOS with isolated storage.

Only Flutter UI, authentication and Keychain access are replaced; CryptoKit,
format handling, migration and read/write verification use the production code.
Run: python3 test/native/address_book_integrity_test.py
"""
from pathlib import Path
import subprocess
import tempfile
import uuid

root = Path(__file__).resolve().parents[2]
source = (root / 'ios/Runner/AppDelegate.swift').read_text()
source = source.split('private final class AddressBookChannel {', 1)[1]
source = 'private final class AddressBookChannel {' + source.split(
    '/// Authentication-bound receive-address', 1)[0]
source = source.replace('com.huaxin.wallet.qwold.address-book.v1',
                        'test.address-book.' + uuid.uuid4().hex)
source = source.replace(
    'directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]\n      .appendingPathComponent("address_book_v1", isDirectory: true)',
    'directory = URL(fileURLWithPath: CommandLine.arguments[1])')
start = source.index('  private func macKey(create: Bool)')
end = source.index('  private func authenticatedBytes', start)
source = source[:start] + '''
  private var testKey: Data?
  private func macKey(create: Bool) throws -> Data? {
    if testKey == nil && create { testKey = Data(repeating: 0x42, count: 32) }
    return testKey
  }
''' + source[end:]
shim = '''
import Foundation
import Security
import LocalAuthentication
import CryptoKit
protocol FlutterBinaryMessenger {}
class Messenger: FlutterBinaryMessenger {}
typealias FlutterResult = (Any?) -> Void
let FlutterMethodNotImplemented = "not implemented"
class FlutterMethodCall { let method: String; let arguments: Any?
  init(_ method: String, _ arguments: Any? = nil) { self.method = method; self.arguments = arguments }
}
class FlutterStandardTypedData { let data: Data; init(bytes: Data) { data = bytes } }
class FlutterError { let code: String
  init(code: String, message: String, details: Any?) { self.code = code }
}
class FlutterMethodChannel {
  init(name: String, binaryMessenger: FlutterBinaryMessenger) {}
  func setMethodCallHandler(_ handler: @escaping (FlutterMethodCall, @escaping FlutterResult) -> Void) {}
}
'''
tests = r'''
extension AddressBookChannel {
  static func runTests() throws {
    let book = AddressBookChannel(messenger: Messenger())
    defer { try? FileManager.default.removeItem(at: book.directory) }
    var checks = 0
    func rejects(_ body: () throws -> Void) {
      do { try body(); fatalError("Expected rejection") } catch { checks += 1 }
    }
    func invoke(_ method: String, _ args: Any? = nil) -> Any? {
      var value: Any?
      book.handle(FlutterMethodCall(method, args), result: { value = $0 })
      return value
    }
    let json = Data(#"{"version":1,"entries":[{"id":"1","name":"Alice","chain":"EVM:1","address":"0x123","memo":"42"}]}"#.utf8)
    assert(try book.readVerified() == nil)
    let original = try book.encodeAuthenticated(json)
    try book.save(original)
    assert(try book.readVerified() == json)
    // Every byte, including the version, tag, and each JSON field, is covered.
    for i in original.indices {
      var changed = original
      changed[i] ^= 1
      try book.save(changed)
      rejects { _ = try book.readVerified() }
    }
    for size in [0, 1, 20, 32, 33] {
      try book.save(Data(original.prefix(size)))
      rejects { _ = try book.readVerified() }
    }
    try book.save(original)
    book.testKey = nil
    rejects { _ = try book.readVerified() }
    book.testKey = Data(repeating: 0x43, count: 32)
    rejects { _ = try book.readVerified() }
    book.testKey = Data(repeating: 0x42, count: 32)
    try FileManager.default.removeItem(at: book.dataURL)
    rejects { _ = try book.readVerified() }
    try book.save(Data([0]) + json)
    rejects { _ = try book.readVerified() } // Downgrade is forbidden.
    book.migrationAuthorized = true
    assert(invoke("migrateLegacy") is FlutterError)
    book.testKey = nil
    rejects { _ = try book.readVerified() } // Unsigned legacy never auto-migrates.
    assert(invoke("migrateLegacy") is FlutterError) // Fresh authentication required.
    book.migrationAuthorized = true
    assert(invoke("migrateLegacy") == nil)
    assert(try book.readVerified() == json)
    // A failed read/write must preserve the original corrupted document.
    var damaged = try Data(contentsOf: book.dataURL)
    damaged[40] ^= 1
    try book.save(damaged)
    assert(invoke("write", ["data": FlutterStandardTypedData(bytes: json)]) is FlutterError)
    assert(try Data(contentsOf: book.dataURL) == damaged)
    // Authenticated GCM legacy migrates only after a successful GCM verification.
    book.testKey = nil
    book.sessionKey = Data(repeating: 0x13, count: 32)
    let sealed = try AES.GCM.seal(json, using: SymmetricKey(data: book.sessionKey!), authenticating: book.aad).combined!
    var broken = Data([1]) + sealed
    broken[20] ^= 1
    try book.save(broken)
    rejects { _ = try book.readVerified() }
    assert(book.testKey == nil)
    try book.save(Data([1]) + sealed)
    assert(try book.readVerified() == json)
    assert(try Data(contentsOf: book.dataURL).first == 2)
    book.endSession()
    assert(try book.readVerified() == json) // HMAC reads do not need app unlock.
    assert(invoke("clear") == nil)
    assert(try book.readVerified() == Data(#"{"version":1,"entries":[]}"#.utf8))
    print("Native integrity checks passed (\(checks) rejected corrupt/unsafe reads).")
  }
}
try AddressBookChannel.runTests()
'''
# Swift assert uses a non-throwing autoclosure; evaluate throwing comparisons first.
import re
tests = re.sub(r'assert\(try (.*)\)', r'do { let ok = try \1; assert(ok) }', tests)
with tempfile.TemporaryDirectory(prefix='address-book-test-') as temp:
    path = Path(temp) / 'main.swift'
    path.write_text(shim + source + tests)
    subprocess.run(['xcrun', 'swift', str(path), str(Path(temp) / 'vault')], check=True)
