import Domain
import Foundation
import Testing

struct EndpointURLTests {
    @Test func acceptsValidHTTPSURLWithAPISuffix() throws {
        let result = EndpointURL.validate("https://budget.prod.carsonnetworks.net/api", allowLocalHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.prod.carsonnetworks.net/api")
        #expect(!validated.missingAPISuffix)
    }

    @Test func normalizesTrailingSlashesAndWhitespace() throws {
        let result = EndpointURL.validate("  https://Budget.Example.COM/api///  ", allowLocalHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.example.com/api")
        #expect(!validated.missingAPISuffix)
    }

    @Test func hintsWhenAPISuffixIsMissingWithoutModifyingURL() throws {
        let result = EndpointURL.validate("https://budget.example.com/", allowLocalHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.example.com")
        #expect(validated.missingAPISuffix)
    }

    @Test func hintsWhenPathDoesNotEndWithAPI() throws {
        let result = EndpointURL.validate("https://budget.example.com/v1", allowLocalHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.example.com/v1")
        #expect(validated.missingAPISuffix)
    }

    @Test(arguments: [
        "http://localhost:8080/api/",
        "http://127.0.0.1:8080/api",
        "http://192.168.1.10:8080/api",
        "http://10.0.0.5:8080/api",
        "http://172.16.0.1:8080/api",
        "http://169.254.1.1:8080/api",
        "http://macbook.local:8080/api",
    ])
    func allowsLocalHTTPWhenEnabled(raw: String) throws {
        let result = EndpointURL.validate(raw, allowLocalHTTP: true)
        let validated = try #require(try? result.get())

        #expect(!validated.missingAPISuffix)
    }

    @Test(arguments: [
        "http://localhost:8080/api",
        "http://127.0.0.1:8080/api",
        "http://192.168.1.10:8080/api",
        "http://10.0.0.5:8080/api",
        "http://macbook.local:8080/api",
    ])
    func rejectsLocalHTTPWhenDisabled(raw: String) {
        #expect(EndpointURL.validate(raw, allowLocalHTTP: false) == .failure(.httpsRequired))
    }

    @Test(arguments: [
        "http://budget.example.com/api",
        "http://8.8.8.8:8080/api",
        "http://172.32.0.1:8080/api",
        "ftp://budget.example.com/api",
    ])
    func rejectsNonHTTPSRemoteURLs(raw: String) {
        #expect(EndpointURL.validate(raw, allowLocalHTTP: true) == .failure(.httpsRequired))
        #expect(EndpointURL.validate(raw, allowLocalHTTP: false) == .failure(.httpsRequired))
    }

    @Test(arguments: ["", "   \n\t  "])
    func rejectsEmptyInput(raw: String) {
        #expect(EndpointURL.validate(raw, allowLocalHTTP: true) == .failure(.empty))
    }

    @Test(arguments: [
        "not a url",
        "budget.example.com/api",
        "https://",
        "://missing-scheme",
    ])
    func rejectsUnparseableOrHostlessURLs(raw: String) {
        #expect(EndpointURL.validate(raw, allowLocalHTTP: true) == .failure(.invalidURL))
    }
}
