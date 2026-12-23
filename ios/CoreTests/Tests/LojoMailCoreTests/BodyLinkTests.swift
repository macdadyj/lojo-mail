import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import LojoMailCore

final class BodyLinkTests: XCTestCase {
    override func tearDown() {
        BodyLinkProtocol.reset()
        super.tearDown()
    }

    func testInlineBodyReplyStillDecodes() async throws {
        BodyLinkProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/messages/msg_1/body")
            XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer hs_t")
            return (200, #"{"id":"msg_1","envelope":{"v":2,"alg":"P-256-ECDH+HKDF-SHA256+AES-256-GCM","epk":{"kty":"EC","crv":"P-256","x":"x","y":"y"},"iv":"aXY","ct":"Y3Q"}}"#)
        }
        let blob = try await client().body("msg_1")
        XCTAssertEqual(blob.v, 2)
        XCTAssertEqual(blob.ct, "Y3Q")
        XCTAssertEqual(BodyLinkProtocol.requests.count, 1)
    }

    func testPresignedBodyLinkIsFetchedWithoutTheBearer() async throws {
        BodyLinkProtocol.handler = { request in
            if request.url?.host == "s3.test" {
                XCTAssertNil(request.value(forHTTPHeaderField: "authorization"), "S3 must not see the session token")
                XCTAssertEqual(request.url?.path, "/objects/msg_1.bin")
                return (200, #"{"v":2,"alg":"P-256-ECDH+HKDF-SHA256+AES-256-GCM","epk":{"kty":"EC","crv":"P-256","x":"x","y":"y"},"iv":"aXY","ct":"Y3Q"}"#)
            }
            XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer hs_t")
            return (200, #"{"id":"msg_1","url":"https://s3.test/objects/msg_1.bin","size":8480000}"#)
        }
        let blob = try await client().body("msg_1")
        XCTAssertEqual(blob.v, 2)
        XCTAssertEqual(blob.alg, "P-256-ECDH+HKDF-SHA256+AES-256-GCM")
        XCTAssertEqual(BodyLinkProtocol.requests.count, 2)
        XCTAssertEqual(BodyLinkProtocol.requests.last?.url?.host, "s3.test")
        XCTAssertNil(BodyLinkProtocol.requests.last?.value(forHTTPHeaderField: "authorization"))
    }

    private func client() -> APIClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [BodyLinkProtocol.self]
        return APIClient(baseURL: URL(string: "https://api.example.com")!, token: "hs_t", session: URLSession(configuration: config))
    }
}

final class BodyLinkProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) -> (Int, String))?
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func reset() {
        handler = nil
        requests = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        BodyLinkProtocol.requests.append(request)
        let reply = BodyLinkProtocol.handler?(request) ?? (500, #"{"error":"unstubbed"}"#)
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.0, httpVersion: "HTTP/1.1", headerFields: ["content-type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.1.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
