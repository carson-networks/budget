import Domain
import Foundation
import Testing

struct EndpointURLTests {
    @Test func acceptsValidHTTPSURLWithAPISuffix() throws {
        let result = EndpointURL.validate("https://budget.prod.carsonnetworks.net/api", allowLocalhostHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.prod.carsonnetworks.net/api")
        #expect(!validated.missingAPISuffix)
    }

    @Test func normalizesTrailingSlashesAndWhitespace() throws {
        let result = EndpointURL.validate("  https://Budget.Example.COM/api///  ", allowLocalhostHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.example.com/api")
        #expect(!validated.missingAPISuffix)
    }

    @Test func hintsWhenAPISuffixIsMissingWithoutModifyingURL() throws {
        let result = EndpointURL.validate("https://budget.example.com/", allowLocalhostHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.example.com")
        #expect(validated.missingAPISuffix)
    }

    @Test func hintsWhenPathDoesNotEndWithAPI() throws {
        let result = EndpointURL.validate("https://budget.example.com/v1", allowLocalhostHTTP: false)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "https://budget.example.com/v1")
        #expect(validated.missingAPISuffix)
    }

    @Test func allowsLocalhostHTTPWhenEnabled() throws {
        let result = EndpointURL.validate("http://localhost:8080/api/", allowLocalhostHTTP: true)
        let validated = try #require(try? result.get())

        #expect(validated.url.absoluteString == "http://localhost:8080/api")
        #expect(!validated.missingAPISuffix)
    }

    @Test func rejectsLocalhostHTTPWhenDisabled() {
        let result = EndpointURL.validate("http://localhost:8080/api", allowLocalhostHTTP: false)
        #expect(result == .failure(.httpsRequired))
    }

    @Test(arguments: [
        "http://budget.example.com/api",
        "http://192.168.1.10:8080/api",
        "ftp://budget.example.com/api",
    ])
    func rejectsNonHTTPSRemoteURLs(raw: String) {
        #expect(EndpointURL.validate(raw, allowLocalhostHTTP: true) == .failure(.httpsRequired))
        #expect(EndpointURL.validate(raw, allowLocalhostHTTP: false) == .failure(.httpsRequired))
    }

    @Test(arguments: ["", "   \n\t  "])
    func rejectsEmptyInput(raw: String) {
        #expect(EndpointURL.validate(raw, allowLocalhostHTTP: true) == .failure(.empty))
    }

    @Test(arguments: [
        "not a url",
        "budget.example.com/api",
        "https://",
        "://missing-scheme",
    ])
    func rejectsUnparseableOrHostlessURLs(raw: String) {
        #expect(EndpointURL.validate(raw, allowLocalhostHTTP: true) == .failure(.invalidURL))
    }
}
