import Foundation

final class APIClient {
    var baseURL = "https://demo.invalid"
    let session: URLSession
    init() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Stub.self]
        session = URLSession(configuration: config)
    }

    func prepareRequest(url: URL, method: String, contentType: String, attachAccessToken: Bool) -> URLRequest {
        precondition(!attachAccessToken && method == "POST" && contentType == "application/json")
        var request = URLRequest(url: url)
        request.httpMethod = method
        return request
    }
}

final class Stub: URLProtocol {
    nonisolated(unsafe) static var count = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Stub.count += 1
        let url = request.url!
        precondition(url.path == "/auth/lk/login")
        let code = Int(url.host!.split(separator: ".")[0])!
        let json = code == 200 && url.host == "200.test"
            ? #"{"access_token":"a","refresh_token":"b","token_type":"bearer","user_id":"user","expires_in":3600}"#
            : url.host == "401.outage.test" ? #"{"detail":{"code":"lk_unavailable"}}"#
            : url.host == "502.password.test" ? #"{"detail":{"code":"invalid_credentials"}}"#
            : "{}"
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: code,
            httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: Data(json.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
}

@main
struct Checks {
    static func main() async throws {
        let client = APIClient()
        precondition(LKSignIn.unlinkMessage(status: 409, body: nil).contains("единственный"))
        precondition(LKSignIn.unlinkMessage(status: 500, body: #"{"detail":{"code":"last_sign_in_method"}}"#).contains("единственный"))
        precondition(!LKSignIn.unlinkMessage(status: 409, body: #"{"detail":{"code":"another"}}"#).contains("единственный"))
        precondition(!LKSignIn.unlinkMessage(status: 503, body: nil).contains("единственный"))
        let input = LKSignIn(login: " student\n", password: " test ", deviceLabel: "iPhone")
        let label = LKSignIn.label(displayName: String(repeating: "🙌", count: 300), model: "iPhone")
        precondition(label.unicodeScalars.count == 255 && label.hasSuffix(" · iPhone"))
        precondition(LKSignIn.label(displayName: "Campus", model: "iPad") == "Campus · iPad")
        let data = try JSONEncoder().encode(input)
        let fields = try JSONDecoder().decode([String: String].self, from: data)
        precondition(fields == ["login":"student", "password":" test ", "device_label":"iPhone", "platform":"ios"])
        precondition(!LKSignIn(login: " ", password: "test", deviceLabel: "").isValid)
        precondition(!LKSignIn(login: "a", password: "", deviceLabel: "").isValid)
        client.baseURL = "https://200.test"
        for (login, password) in [("", "test"), ("  ", "test"), ("student", ""),
                                  (String(repeating: "a", count: 256), "test"),
                                  ("student", String(repeating: "a", count: 1025))] {
            let before = Stub.count
            let bad = LKSignIn(login: login, password: password, deviceLabel: "Phone")
            do {
                _ = try await client.signInWithLK(bad)
                fatalError("Invalid input accepted")
            } catch let failure as LKSignIn.Failure {
                precondition(failure.localizedDescription.contains("Проверьте логин и пароль"))
                precondition(Stub.count == before)
            }
        }
        let cases: [(String, LKSignIn.Failure)] = [
            ("demo.invalid", .configuration), ("401.test", .invalid), ("422.test", .configuration),
            ("401.outage.test", .unavailable), ("502.password.test", .invalid),
            ("409.test", .conflict), ("307.test", .unavailable), ("308.test", .unavailable),
            ("403.test", .configuration), ("429.test", .busy), ("502.test", .unavailable),
            ("503.test", .unavailable), ("200.empty.test", .malformed)
        ]
        for (host, expected) in cases {
            let before = Stub.count
            client.baseURL = "https://" + host
            do {
                _ = try await client.signInWithLK(input)
                fatalError("Unexpected success: " + host)
            } catch let failure as LKSignIn.Failure {
                precondition(failure == expected, host)
                precondition(Stub.count - before == (host == "demo.invalid" ? 0 : 1))
            }
        }
        client.baseURL = "https://200.test"
        let result = try await client.signInWithLK(input)
        precondition(result.user_id == "user" && result.refresh_token == "b" && result.expires_in == 3600)
        print("LK sign-in checks passed")
    }
}
