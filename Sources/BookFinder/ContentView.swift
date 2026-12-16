#if canImport(SwiftUI)
import SwiftUI
import AppKit

struct ContentView: View {
    @State private var query = ""
    @State private var results: [Book] = []
    @State private var isSearching = false
    @State private var message: String?
    @State private var downloading: Set<String> = []
    @State private var saved: [String: URL] = [:]
    @State private var showingLogin = false
    @State private var didCheckLogin = false
    @State private var loginEmail = ""
    @State private var loginPassword = ""

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("Search for a book title…", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await runSearch() } }
                Button("Search") { Task { await runSearch() } }
                    .disabled(trimmedQuery.isEmpty || isSearching)
            }

            Text(message ?? " ")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)

            Group {
                if isSearching {
                    ProgressView("Searching…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    Text("Type a title above and press Return.")
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(results) { book in
                                row(for: book)
                                Divider()
                            }
                        }
                    }
                }
            }
            .frame(height: 320)

            Divider()
            HStack {
                Button("Z-Library Login…") { openLoginPrompt() }
                    .buttonStyle(.link)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }
            .font(.caption)
        }
        .padding(12)
        .frame(width: 380)
        .onAppear {
            guard !didCheckLogin else { return }
            didCheckLogin = true
            if ZLibraryCredentials.load() == nil {
                showingLogin = true
            }
        }
        .sheet(isPresented: $showingLogin) {
            loginPrompt
        }
    }

    private var loginPrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Z-Library Login").font(.headline)
            Text("Enter your Z-Library account to search and download from Z-Library. You can skip this and add it later.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Email", text: $loginEmail)
                .textFieldStyle(.roundedBorder)
            SecureField("Password", text: $loginPassword)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Skip") { showingLogin = false }
                Spacer()
                Button("Save") { saveLogin() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(loginEmail.trimmingCharacters(in: .whitespaces).isEmpty || loginPassword.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private func openLoginPrompt() {
        if let creds = ZLibraryCredentials.load() {
            loginEmail = creds.email
            loginPassword = creds.password
        }
        showingLogin = true
    }

    private func saveLogin() {
        do {
            try ZLibraryCredentials.save(email: loginEmail.trimmingCharacters(in: .whitespaces), password: loginPassword)
            showingLogin = false
        } catch {
            message = "Couldn't save Z-Library login: \(error.localizedDescription)"
        }
    }

    @ViewBuilder
    private func row(for book: Book) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).font(.headline).lineLimit(2)
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(book.detail ?? book.source.note).font(.caption).foregroundStyle(.tertiary)
            }
            Spacer()
            if let file = saved[book.id] {
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            } else if downloading.contains(book.id) {
                ProgressView().controlSize(.small)
            } else if book.downloadURL == nil, book.archiveID == nil, book.zlibraryID == nil, let page = book.pageURL {
                Button("Open") { NSWorkspace.shared.open(page) }
            } else {
                Button("Download") { Task { await download(book) } }
            }
        }
    }

    @MainActor
    private func runSearch() async {
        guard !trimmedQuery.isEmpty else { return }
        isSearching = true
        message = nil
        results = await BookSearch.search(trimmedQuery)
        isSearching = false
        if results.isEmpty {
            message = "No free EPUBs found. Newer books usually aren't free."
        }
    }

    @MainActor
    private func download(_ book: Book) async {
        downloading.insert(book.id)
        do {
            let result = try await BookSearch.download(book, improve: true)
            saved[book.id] = result.file
            message = "Saved “\(book.title)” to Downloads. \(result.summary)"
        } catch {
            message = "Couldn't download that one: \(error.localizedDescription)"
        }
        downloading.remove(book.id)
    }
}
#endif
