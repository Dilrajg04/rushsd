import Foundation
import XCTest
@testable import RushSDKit

enum Fixture {
    static func data(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"),
                                "missing fixture \(name)")
        return try Data(contentsOf: url)
    }

    static func decode<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
        try RushJSON.decoder.decode(T.self, from: data(name))
    }
}

/// Returns canned responses and records requested URLs.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var _urls: [URL] = []
    let body: Data
    let status: Int

    init(body: Data, status: Int = 200) {
        self.body = body
        self.status = status
    }

    var urls: [URL] {
        lock.withLock { _urls }
    }

    func get(_ url: URL) async throws -> (Data, Int) {
        lock.withLock { _urls.append(url) }
        return (body, status)
    }
}

/// Wed 2026-12-16 07:50:00 PST, the `generatedAt` of the schedule fixtures.
let wed0750 = Date(timeIntervalSince1970: 1_797_436_200)

func at(_ seconds: Int) -> Date { wed0750.addingTimeInterval(TimeInterval(seconds)) }
