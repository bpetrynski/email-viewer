import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var eml: UTType {
        UTType(importedAs: "com.apple.mail.email", conformingTo: .data)
    }
    
    static var msg: UTType {
        UTType(importedAs: "com.microsoft.outlook.msg", conformingTo: .data)
    }
}

struct EmailDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.eml, .msg] }
    
    var email: ParsedEmail
    var fileURL: URL?
    
    init() {
        self.email = ParsedEmail()
    }
    
    init(configuration: ReadConfiguration) throws {
        // We need the file URL to pass to Python parser
        // FileDocument doesn't directly give us the URL, so we'll parse from data first
        // and re-parse from URL in the view if needed
        
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        
        // Store raw data for now - will be parsed when URL is available
        self.email = ParsedEmail()
        self.email.error = "__NEEDS_URL_PARSE__"
        
        // Try to get filename from configuration
        if let filename = configuration.file.filename {
            self.email.subject = filename
        }
    }
    
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        throw CocoaError(.fileWriteUnsupportedScheme)
    }
    
    /// Parse the email from a file URL using Python
    mutating func parseFromURL(_ url: URL) {
        self.fileURL = url
        self.email = EmailParser.parse(fileURL: url)
    }
}

/// A document wrapper that handles URL-based parsing
class EmailDocumentController: ObservableObject {
    @Published var email: ParsedEmail = ParsedEmail()
    @Published var isLoading: Bool = false
    @Published var fileURL: URL?
    
    func loadEmail(from url: URL) {
        isLoading = true
        fileURL = url
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let parsed = EmailParser.parse(fileURL: url)
            
            DispatchQueue.main.async {
                self?.email = parsed
                self?.isLoading = false
            }
        }
    }
}

