import Foundation
import AppKit
import WebKit

/// A book returned by the Z-Library search API.
struct ZLibraryBook: Decodable {
    let id: Int?
    let hash: String?
    let title: String?
    let author: String?
    let language: String?
    let ext: String?
    let href: String?

    private enum CodingKeys: String, CodingKey {
        case id, hash, title, author, language, href
        case ext = "extension"
    }
}

enum ZLibraryError: LocalizedError {
    case missingCredentials
    case notReady
    case loginFailed(String)
    case searchFailed(Int)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "No Z-Library login was found. Add ZLIB_EMAIL and ZLIB_PASSWORD to BookFinder's .env file."
        case .notReady:
            return "The Z-Library browser session is not ready."
        case .loginFailed(let message):
            return "Couldn't log in to Z-Library: \(message)"
        case .searchFailed(let code):
            return "Z-Library search failed with error \(code)."
        case .invalidResponse:
            return "Z-Library returned an unexpected response."
        }
    }
}

/// Drives Z-Library through an offscreen WKWebView. Its browser session gets through
/// DiamWall's verification, which blocks plain URLSession/requests calls with HTTP 513.
@MainActor
final class ZLibraryClient: NSObject, WKNavigationDelegate {
    static let shared = ZLibraryClient()

    private var webView: WKWebView?
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var preparationTask: Task<Void, Error>?
    private var isPrepared = false

    private let homeURL = URL(string: "https://1lib.sk/")!

    private struct HTTPResult: Decodable {
        let status: Int
        let text: String
    }

    private struct LoginResponse: Decodable {
        let success: Int?
        let error: String?
    }

    private struct SearchResponse: Decodable {
        let success: Int?
        let books: [ZLibraryBook]?
        let error: String?
    }

    private struct FileResponse: Decodable {
        let success: Int?
        let file: FileInfo?
        let error: String?
    }

    private struct FileInfo: Decodable {
        let description: String?
        let author: String?
        let ext: String?
        let downloadLink: String?

        private enum CodingKeys: String, CodingKey {
            case description, author, downloadLink
            case ext = "extension"
        }
    }

    func search(_ query: String) async throws -> [ZLibraryBook] {
        try await prepare()

        var lastStatus = 0
        for attempt in 0..<3 {
            let result = try await fetchSearch(query)
            lastStatus = result.status
            if result.status == 200 {
                guard let data = result.text.data(using: .utf8),
                      let response = try? JSONDecoder().decode(SearchResponse.self, from: data)
                else { throw ZLibraryError.invalidResponse }
                if let success = response.success, success == 0 {
                    throw ZLibraryError.loginFailed(response.error ?? "search was rejected")
                }
                return response.books ?? []
            }
            if result.status == 513 || result.status == 429, attempt < 2 {
                try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 2_000_000_000)
                continue
            }
            break
        }
        throw ZLibraryError.searchFailed(lastStatus)
    }

    /// Asks Z-Library for the book's file link, then downloads the bytes.
    func download(id: Int, hash: String) async throws -> (filename: String, data: Data) {
        try await prepare()
        let js = """
        const res = await fetch('/eapi/book/\(id)/\(hash)/file', {
            method: 'GET',
            credentials: 'include'
        });
        const text = await res.text();
        return JSON.stringify({ status: res.status, text: text });
        """
        let result = try await runJSONRequest(js)
        if result.status != 200 {
            throw ZLibraryError.searchFailed(result.status)
        }
        guard let data = result.text.data(using: .utf8),
              let response = try? JSONDecoder().decode(FileResponse.self, from: data),
              let link = response.file?.downloadLink,
              let url = URL(string: link)
        else {
            let message = responseError(result.text) ?? "file link was missing"
            throw ZLibraryError.loginFailed(message)
        }

        let bytes = try await BookSearch.fetchData(url, timeout: 180)
        let baseName = response.file?.description?.ifEmpty("book") ?? "book"
        let ext = response.file?.ext?.ifEmpty("epub") ?? "epub"
        return ("\(baseName).\(ext)", bytes)
    }

    private func responseError(_ text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return obj["error"] as? String
    }

    // MARK: Session setup and login

    private func prepare() async throws {
        if isPrepared { return }
        if let task = preparationTask {
            try await task.value
            return
        }
        let task = Task { @MainActor in
            try await self.setupAndLogin()
        }
        preparationTask = task
        do {
            try await task.value
            isPrepared = true
        } catch {
            preparationTask = nil
            throw error
        }
    }

    private func setupAndLogin() async throws {
        if webView == nil {
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800), configuration: config)
            web.navigationDelegate = self
            webView = web
            try await loadHome()
            // Let DiamWall's verification iframe settle before using the session.
            try await Task.sleep(nanoseconds: 2_000_000_000)
        }
        try await login()
    }

    private func loadHome() async throws {
        guard let web = webView else { throw ZLibraryError.notReady }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loadContinuation = continuation
            web.load(URLRequest(url: homeURL))
        }
    }

    private func login() async throws {
        guard let credentials = ZLibraryCredentials.load() else {
            throw ZLibraryError.missingCredentials
        }
        let js = """
        const email = \(jsLiteral(credentials.email));
        const password = \(jsLiteral(credentials.password));
        const body = new URLSearchParams({ email: email, password: password }).toString();
        const res = await fetch('/eapi/user/login', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: body,
            credentials: 'include'
        });
        const text = await res.text();
        if (res.status !== 200) throw new Error('HTTP ' + res.status);
        return text;
        """
        let raw = try await runJavaScript(js)
        guard let text = raw as? String,
              let data = text.data(using: .utf8),
              let response = try? JSONDecoder().decode(LoginResponse.self, from: data),
              response.success == 1
        else {
            let message = (raw as? String)?.prefix(200) ?? "unexpected response"
            throw ZLibraryError.loginFailed(String(message))
        }
    }

    // MARK: Search request

    private func fetchSearch(_ query: String) async throws -> HTTPResult {
        let js = """
        const body = new URLSearchParams({
            message: \(jsLiteral(query)),
            limit: '12',
            'extensions[]': 'epub'
        }).toString();
        const res = await fetch('/eapi/book/search', {
            method: 'POST',
            headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
            body: body,
            credentials: 'include'
        });
        const text = await res.text();
        return JSON.stringify({ status: res.status, text: text });
        """
        return try await runJSONRequest(js)
    }

    private func runJSONRequest(_ js: String) async throws -> HTTPResult {
        let raw = try await runJavaScript(js)
        guard let text = raw as? String,
              let data = text.data(using: .utf8),
              let result = try? JSONDecoder().decode(HTTPResult.self, from: data)
        else { throw ZLibraryError.invalidResponse }
        return result
    }

    // MARK: WKWebView helpers

    private func runJavaScript(_ body: String) async throws -> Any? {
        guard let web = webView else { throw ZLibraryError.notReady }
        return try await withCheckedThrowingContinuation { continuation in
            web.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) { result in
                switch result {
                case .success(let value): continuation.resume(returning: value)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
    }

    private func jsLiteral(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        return "\"\(escaped)\""
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in
            self.loadContinuation?.resume()
            self.loadContinuation = nil
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.loadContinuation?.resume(throwing: error)
            self.loadContinuation = nil
        }
    }

    nonisolated func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in
            self.loadContinuation?.resume(throwing: error)
            self.loadContinuation = nil
        }
    }
}

/// Reads Z-Library credentials from environment variables or a .env file.
enum ZLibraryCredentials {
    struct Credentials {
        let email: String
        let password: String
    }

    static func load() -> Credentials? {
        let env = ProcessInfo.processInfo.environment
        if let email = env["ZLIB_EMAIL"], let password = env["ZLIB_PASSWORD"] {
            return Credentials(email: email, password: password)
        }

        let fm = FileManager.default
        var candidates: [URL] = []
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(support.appendingPathComponent("BookFinder/.env"))
        }
        // Dev/layout locations: cwd and next to BookFinder.app.
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(".env"))
        candidates.append(Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent(".env"))
        candidates.append(fm.homeDirectoryForCurrentUser.appendingPathComponent("Code/bookfinder/.env"))

        for url in candidates {
            if let content = try? String(contentsOf: url, encoding: .utf8),
               let creds = parse(content) {
                return creds
            }
        }
        return nil
    }

    static func save(email: String, password: String) throws {
        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return
        }
        let dir = support.appendingPathComponent("BookFinder", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(".env")
        let contents = "ZLIB_EMAIL=\(email)\nZLIB_PASSWORD=\(password)\n"
        try contents.write(to: file, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    private static func parse(_ content: String) -> Credentials? {
        var values: [String: String] = [:]
        for line in content.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"),
                  let eq = trimmed.firstIndex(of: "=") else { continue }
            let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
            var value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            } else if value.count >= 2, value.hasPrefix("'"), value.hasSuffix("'") {
                value = String(value.dropFirst().dropLast())
            }
            values[key] = value
        }
        guard let email = values["ZLIB_EMAIL"], let password = values["ZLIB_PASSWORD"],
              !email.isEmpty, !password.isEmpty else { return nil }
        return Credentials(email: email, password: password)
    }
}
