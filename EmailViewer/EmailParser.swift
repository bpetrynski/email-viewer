import Foundation

struct ParsedEmail {
    var from: String = ""
    var to: String = ""
    var cc: String = ""
    var subject: String = ""
    var date: Date?
    var dateString: String = ""
    var body: String = ""
    var htmlBody: String = ""
    var rawMessage: String = ""  // Full raw message with headers
    var attachments: [Attachment] = []
    var hasHTML: Bool { !htmlBody.isEmpty }
    var error: String?
}

struct Attachment: Identifiable {
    let id = UUID()
    var filename: String
    var mimeType: String
    var data: Data
}

class EmailParser {
    
    /// Parse an email file (EML or MSG) using Python
    static func parse(fileURL: URL) -> ParsedEmail {
        let ext = fileURL.pathExtension.lowercased()
        
        if ext == "msg" {
            return parseMSG(fileURL: fileURL)
        } else {
            return parseEML(fileURL: fileURL)
        }
    }
    
    /// Get the path to a bundled resource
    private static func resourcePath(for name: String, ofType type: String) -> String? {
        // Try Bundle.main first
        if let path = Bundle.main.path(forResource: name, ofType: type) {
            print("[EmailParser] Found via Bundle.main: \(path)")
            return path
        }
        
        // Try constructing path from bundle
        let bundlePath = Bundle.main.bundlePath
        print("[EmailParser] Bundle path: \(bundlePath)")
        
        let resourcePath = "\(bundlePath)/Contents/Resources/\(name).\(type)"
        if FileManager.default.fileExists(atPath: resourcePath) {
            print("[EmailParser] Found at: \(resourcePath)")
            return resourcePath
        }
        
        // For development, try the source directory
        let sourcePath = "\(bundlePath)/../../../EmailViewer/\(name).\(type)"
        if FileManager.default.fileExists(atPath: sourcePath) {
            print("[EmailParser] Found at dev path: \(sourcePath)")
            return sourcePath
        }
        
        print("[EmailParser] Resource not found: \(name).\(type)")
        return nil
    }
    
    /// Parse EML file using Python's email library
    private static func parseEML(fileURL: URL) -> ParsedEmail {
        guard let scriptPath = resourcePath(for: "email_parser", ofType: "py") else {
            var email = ParsedEmail()
            email.error = "email_parser.py not found in bundle"
            return email
        }
        
        return runPythonParser(scriptPath: scriptPath, filePath: fileURL.path)
    }
    
    /// Parse MSG file using Python's olefile library
    private static func parseMSG(fileURL: URL) -> ParsedEmail {
        guard let scriptPath = resourcePath(for: "msg_parser", ofType: "py") else {
            var email = ParsedEmail()
            email.error = "msg_parser.py not found in bundle"
            return email
        }
        
        return runPythonParser(scriptPath: scriptPath, filePath: fileURL.path)
    }
    
    /// Run a Python parser script and parse the JSON output
    private static func runPythonParser(scriptPath: String, filePath: String) -> ParsedEmail {
        var email = ParsedEmail()
        
        // Find Python 3
        let pythonPaths = ["/usr/bin/python3", "/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
        var pythonPath: String?
        
        for path in pythonPaths {
            if FileManager.default.fileExists(atPath: path) {
                pythonPath = path
                break
            }
        }
        
        guard let python = pythonPath else {
            email.error = "Python 3 not found. Checked: \(pythonPaths.joined(separator: ", "))"
            return email
        }
        
        guard FileManager.default.fileExists(atPath: scriptPath) else {
            email.error = "Parser script not found at: \(scriptPath)"
            return email
        }
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = [scriptPath, filePath]
        
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        
        // Read output asynchronously to avoid deadlock
        var outputData = Data()
        var errorData = Data()
        
        let outputQueue = DispatchQueue(label: "output-reader")
        let errorQueue = DispatchQueue(label: "error-reader")
        
        let outputSem = DispatchSemaphore(value: 0)
        let errorSem = DispatchSemaphore(value: 0)
        
        outputQueue.async {
            outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
            outputSem.signal()
        }
        
        errorQueue.async {
            errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            errorSem.signal()
        }
        
        do {
            try process.run()
            process.waitUntilExit()
            
            // Wait for readers to complete
            outputSem.wait()
            errorSem.wait()
            
            if process.terminationStatus != 0 {
                // Try to parse JSON output first - the Python script may include error details in JSON
                if let jsonString = String(data: outputData, encoding: .utf8), !jsonString.isEmpty {
                    let parsedEmail = parseJSON(jsonString)
                    if parsedEmail.error != nil {
                        return parsedEmail
                    }
                }
                // Fall back to stderr if no JSON error
                let errorString = String(data: errorData, encoding: .utf8) ?? "Unknown error"
                email.error = "Parser failed (exit \(process.terminationStatus)): \(errorString)"
                return email
            }
            
            guard let jsonString = String(data: outputData, encoding: .utf8),
                  !jsonString.isEmpty else {
                let errorString = String(data: errorData, encoding: .utf8) ?? "No output"
                email.error = "Parser returned no output. Stderr: \(errorString)"
                return email
            }
            
            return parseJSON(jsonString)
            
        } catch {
            email.error = "Failed to run parser: \(error.localizedDescription)"
            return email
        }
    }
    
    /// Parse JSON output from Python parser
    private static func parseJSON(_ jsonString: String) -> ParsedEmail {
        var email = ParsedEmail()
        
        guard let data = jsonString.data(using: .utf8) else {
            email.error = "Invalid JSON encoding"
            return email
        }
        
        do {
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                email.error = "Invalid JSON structure"
                return email
            }
            
            // Check for error
            if let error = json["error"] as? String {
                email.error = error
                return email
            }
            
            email.from = json["from"] as? String ?? ""
            email.to = json["to"] as? String ?? ""
            email.cc = json["cc"] as? String ?? ""
            email.subject = json["subject"] as? String ?? ""
            email.dateString = json["date"] as? String ?? ""
            email.body = json["body"] as? String ?? ""
            email.htmlBody = json["htmlBody"] as? String ?? ""
            email.rawMessage = json["rawMessage"] as? String ?? ""
            
            // Parse date
            if let dateISO = json["dateISO"] as? String, !dateISO.isEmpty {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                email.date = formatter.date(from: dateISO)
                
                if email.date == nil {
                    formatter.formatOptions = [.withInternetDateTime]
                    email.date = formatter.date(from: dateISO)
                }
            }
            
            // Parse attachments
            if let attachmentsArray = json["attachments"] as? [[String: Any]] {
                for attachmentDict in attachmentsArray {
                    guard let filename = attachmentDict["filename"] as? String,
                          let mimeType = attachmentDict["mimeType"] as? String,
                          let dataString = attachmentDict["data"] as? String,
                          let data = Data(base64Encoded: dataString) else {
                        continue
                    }
                    
                    email.attachments.append(Attachment(
                        filename: filename,
                        mimeType: mimeType,
                        data: data
                    ))
                }
            }
            
            // If only HTML, create plain text
            if email.body.isEmpty && !email.htmlBody.isEmpty {
                email.body = stripHTML(email.htmlBody)
            }
            
            return email
            
        } catch {
            email.error = "JSON parse error: \(error.localizedDescription)"
            return email
        }
    }
    
    /// Strip HTML tags to create plain text
    private static func stripHTML(_ html: String) -> String {
        var text = html
        text = text.replacingOccurrences(of: "<style[^>]*>.*?</style>", with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<script[^>]*>.*?</script>", with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<br[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</p>", with: "\n\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "</div>", with: "\n", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        
        // Decode common HTML entities
        let entities: [String: String] = [
            "&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
            "&quot;": "\"", "&apos;": "'", "&#39;": "'",
            "&mdash;": "—", "&ndash;": "–", "&hellip;": "…"
        ]
        for (entity, char) in entities {
            text = text.replacingOccurrences(of: entity, with: char, options: .caseInsensitive)
        }
        
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
