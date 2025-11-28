import SwiftUI
import WebKit
import QuickLook
import Quartz

struct EmailView: View {
    let email: ParsedEmail
    @State private var showHTML = true
    @State private var showRawMessage = false
    @StateObject private var quickLookState = QuickLookState()
    
    var body: some View {
        VStack(spacing: 0) {
            // Email Header (hide when showing raw)
            if !showRawMessage {
            EmailHeaderView(email: email)
            Divider()
            }
            
            // Body content
            if showRawMessage {
                RawMessageView(rawMessage: email.rawMessage)
            } else if email.hasHTML && showHTML {
                HTMLBodyView(html: email.htmlBody)
            } else {
                PlainTextBodyView(text: email.body)
            }
            
            // Attachments bar (hide when showing raw)
            if !email.attachments.isEmpty && !showRawMessage {
                Divider()
                AttachmentsBar(attachments: email.attachments, quickLookState: quickLookState)
            }
        }
        .frame(minWidth: 600, idealWidth: 900, minHeight: 500, idealHeight: 700)
        .background(Color(NSColor.textBackgroundColor))
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                // Show Raw toggle
                Button {
                    showRawMessage.toggle()
                } label: {
                    Image(systemName: showRawMessage ? "doc.text.fill" : "doc.text")
                }
                .help(showRawMessage ? "Hide Raw Message" : "Show Raw Message with Headers")
                
                // HTML/Plain toggle
                if email.hasHTML && !showRawMessage {
                    Picker("View", selection: $showHTML) {
                        Image(systemName: "doc.richtext").tag(true)
                        Image(systemName: "doc.plaintext").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .help(showHTML ? "Showing HTML" : "Showing Plain Text")
                }
            }
        }
    }
}

// MARK: - Quick Look Support

class QuickLookState: NSObject, ObservableObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    @Published var selectedAttachment: Attachment?
    @Published var allAttachments: [Attachment] = []
    private var tempURLs: [URL] = []
    
    /// Select an attachment without opening QuickLook
    func selectAttachment(_ attachment: Attachment, allAttachments: [Attachment]) {
        self.allAttachments = allAttachments
        self.selectedAttachment = attachment
    }
    
    /// Open QuickLook for the currently selected attachment
    func showQuickLook() {
        guard let attachment = selectedAttachment else { return }
        
        // Clean up old temp files
        cleanupTempFiles()
        
        // Create temp files for all attachments
        tempURLs = allAttachments.compactMap { att in
            createTempFile(for: att)
        }
        
        // Show Quick Look panel
        if let panel = QLPreviewPanel.shared() {
            panel.dataSource = self
            panel.delegate = self
            panel.currentPreviewItemIndex = allAttachments.firstIndex(where: { $0.id == attachment.id }) ?? 0
            
            if panel.isVisible {
                panel.reloadData()
            } else {
                panel.makeKeyAndOrderFront(nil)
            }
        }
    }
    
    func previewAttachment(_ attachment: Attachment, allAttachments: [Attachment]) {
        selectAttachment(attachment, allAttachments: allAttachments)
        showQuickLook()
    }
    
    private func createTempFile(for attachment: Attachment) -> URL? {
        let tempDir = FileManager.default.temporaryDirectory
        let fileURL = tempDir.appendingPathComponent(attachment.filename)
        
        do {
            try attachment.data.write(to: fileURL)
            return fileURL
        } catch {
            print("Failed to write temp file: \(error)")
            return nil
        }
    }
    
    private func cleanupTempFiles() {
        for url in tempURLs {
            try? FileManager.default.removeItem(at: url)
        }
        tempURLs = []
    }
    
    deinit {
        cleanupTempFiles()
    }
    
    // MARK: - QLPreviewPanelDataSource
    
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        return tempURLs.count
    }
    
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        guard index < tempURLs.count else { return nil }
        return tempURLs[index] as NSURL
    }
    
    // MARK: - QLPreviewPanelDelegate
    
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        return false
    }
}

// MARK: - Email Header

struct EmailHeaderView: View {
    let email: ParsedEmail
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Subject
            Text(email.subject.isEmpty ? "(No Subject)" : email.subject)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(.primary)
                .textSelection(.enabled)
            
            HStack(alignment: .top, spacing: 12) {
                // Avatar
                ZStack {
                    Circle()
                        .fill(avatarColor)
                        .frame(width: 44, height: 44)
                    
                    Text(avatarInitials)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.white)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    // From
                    HStack(spacing: 4) {
                        Text(senderName)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.primary)
                        
                        if !senderEmail.isEmpty && senderEmail != senderName {
                            Text("<\(senderEmail)>")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                    }
                    .textSelection(.enabled)
                    
                    // To
                    if !email.to.isEmpty {
                        HStack(spacing: 4) {
                            Text("To:")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            Text(email.to)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                        .textSelection(.enabled)
                    }
                    
                    // CC
                    if !email.cc.isEmpty {
                        HStack(spacing: 4) {
                            Text("Cc:")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            Text(email.cc)
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                                .lineLimit(2)
                        }
                        .textSelection(.enabled)
                    }
                }
                
                Spacer()
                
                // Date
                VStack(alignment: .trailing, spacing: 2) {
                    if let date = email.date {
                        Text(date, style: .date)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Text(date, style: .time)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    } else if !email.dateString.isEmpty {
                        Text(email.dateString)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .padding(16)
        .background(Color(NSColor.controlBackgroundColor))
    }
    
    private var senderName: String {
        let from = email.from
        if let nameEnd = from.firstIndex(of: "<") {
            return String(from[..<nameEnd]).trimmingCharacters(in: .whitespaces)
        }
        if from.contains("@") {
            return from.components(separatedBy: "@").first ?? from
        }
        return from
    }
    
    private var senderEmail: String {
        let from = email.from
        if let start = from.firstIndex(of: "<"),
           let end = from.firstIndex(of: ">") {
            return String(from[from.index(after: start)..<end])
        }
        if from.contains("@") {
            return from
        }
        return ""
    }
    
    private var avatarInitials: String {
        let name = senderName.isEmpty ? senderEmail : senderName
        let words = name.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        if words.count >= 2 {
            return String(words[0].prefix(1) + words[1].prefix(1)).uppercased()
        }
        return String(name.prefix(2)).uppercased()
    }
    
    private var avatarColor: Color {
        let hash = abs(email.from.hashValue)
        let colors: [Color] = [
            .blue, .green, .orange, .pink, .purple, .red, .teal, .indigo
        ]
        return colors[hash % colors.count]
    }
}

// MARK: - Body Views

struct PlainTextBodyView: View {
    let text: String
    
    var body: some View {
        ScrollView {
            Text(attributedText)
                .font(.system(size: 14))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .environment(\.openURL, OpenURLAction { url in
                    NSWorkspace.shared.open(url)
                    return .handled
                })
        }
    }
    
    private var attributedText: AttributedString {
        var result = AttributedString(text)
        
        // URL regex pattern
        let urlPattern = #"https?://[^\s<>\[\](){}"'`]+[^\s<>\[\](){}"'`.,;:!?\-]"#
        
        guard let regex = try? NSRegularExpression(pattern: urlPattern, options: []) else {
            return result
        }
        
        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        
        for match in matches.reversed() {
            guard let range = Range(match.range, in: text),
                  let attributedRange = Range(match.range, in: result),
                  let url = URL(string: String(text[range])) else {
                continue
            }
            
            result[attributedRange].link = url
            result[attributedRange].foregroundColor = .accentColor
            result[attributedRange].underlineStyle = .single
        }
        
        return result
    }
}

struct RawMessageView: NSViewRepresentable {
    let rawMessage: String
    
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor
        
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = NSColor.labelColor
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.textContainerInset = NSSize(width: 16, height: 16)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        
        scrollView.documentView = textView
        
        return scrollView
    }
    
    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        
        // Only update if content changed
        if textView.string != cleanedRawMessage {
            textView.string = cleanedRawMessage
        }
    }
    
    /// Clean the raw message to remove large base64 blocks that slow down rendering
    private var cleanedRawMessage: String {
        var result = rawMessage
        
        // Pattern to match base64 encoded content (long lines of base64 characters)
        // This matches lines that are mostly base64 characters and are long
        let base64Pattern = #"(?m)^[A-Za-z0-9+/=]{76,}$"#
        
        if let regex = try? NSRegularExpression(pattern: base64Pattern, options: []) {
            let range = NSRange(result.startIndex..., in: result)
            let matches = regex.matches(in: result, options: [], range: range)
            
            // If we have many base64 lines, truncate them
            if matches.count > 10 {
                // Find the start of base64 content and replace with placeholder
                if let firstMatch = matches.first,
                   let firstRange = Range(firstMatch.range, in: result) {
                    let beforeBase64 = String(result[..<firstRange.lowerBound])
                    result = beforeBase64 + "\n[... Base64 encoded attachment data removed for display (" + 
                             ByteCountFormatter.string(fromByteCount: Int64(rawMessage.count - beforeBase64.count), 
                                                       countStyle: .file) + ") ...]\n"
                }
            }
        }
        
        // Also limit total size to prevent memory issues
        let maxLength = 500_000  // 500KB of text is plenty
        if result.count > maxLength {
            let index = result.index(result.startIndex, offsetBy: maxLength)
            result = String(result[..<index]) + "\n\n[... Content truncated for display ...]\n"
        }
        
        return result
    }
}

struct HTMLBodyView: NSViewRepresentable {
    let html: String
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.preferences.isTextInteractionEnabled = true
        
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        webView.allowsLinkPreview = true  // Enable link preview on hover/force touch
        
        return webView
    }
    
    func updateNSView(_ webView: WKWebView, context: Context) {
        let styledHTML = """
        <!DOCTYPE html>
        <html>
        <head>
            <meta charset="UTF-8">
            <meta name="viewport" content="width=device-width, initial-scale=1.0">
            <style>
                * { box-sizing: border-box; }
                body {
                    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Helvetica, Arial, sans-serif;
                    font-size: 14px;
                    line-height: 1.5;
                    color: #1d1d1f;
                    padding: 16px;
                    margin: 0;
                    word-wrap: break-word;
                    overflow-wrap: break-word;
                }
                @media (prefers-color-scheme: dark) {
                    body { color: #f5f5f7; background-color: transparent; }
                    a { color: #6eb5ff; }
                }
                img { max-width: 100%; height: auto; }
                pre, code { white-space: pre-wrap; word-wrap: break-word; }
                blockquote {
                    border-left: 3px solid #ccc;
                    margin-left: 0;
                    padding-left: 12px;
                    color: #666;
                }
                /* Outlook quoted content styles */
                div[style*="border:none;border-left:solid"],
                div[style*="border-left:solid blue"],
                div[style*="border-left:solid #1010FF"],
                div.gmail_quote,
                div.OutlookMessageHeader,
                div[id="divRplyFwdMsg"],
                div[id="appendonsend"],
                .MsoNormal[style*="margin-left"] {
                    border-left: 3px solid #ccc;
                    padding-left: 12px;
                    margin-left: 8px;
                    color: #555;
                }
                /* Nested quotes get more indentation */
                div[style*="border-left"] div[style*="border-left"],
                blockquote blockquote {
                    margin-left: 8px;
                }
                @media (prefers-color-scheme: dark) {
                    blockquote, div[style*="border-left"], div.gmail_quote {
                        border-left-color: #666;
                        color: #aaa;
                    }
                }
                table { border-collapse: collapse; max-width: 100%; }
                td, th { padding: 4px 8px; }
                a { cursor: pointer; }
                a:hover { text-decoration: underline; }
            </style>
        </head>
        <body>\(html)</body>
        </html>
        """
        
        webView.loadHTMLString(styledHTML, baseURL: nil)
    }
    
    class Coordinator: NSObject, WKNavigationDelegate {
        // Intercept link clicks and open in default browser
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // Allow initial HTML load
            if navigationAction.navigationType == .other {
                decisionHandler(.allow)
                return
            }
            
            // For link clicks, open in external browser
            if let url = navigationAction.request.url,
               navigationAction.navigationType == .linkActivated {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            
            decisionHandler(.allow)
        }
    }
}

// MARK: - Attachments

struct AttachmentsBar: View {
    let attachments: [Attachment]
    @ObservedObject var quickLookState: QuickLookState
    @State private var selectedIndex: Int?
    @StateObject private var thumbnailCache = ThumbnailCache()
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Image(systemName: "paperclip")
                    .foregroundColor(.secondary)
                Text("\(attachments.count) Attachment\(attachments.count == 1 ? "" : "s")")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                
                Spacer()
                
                // Save All button
                if attachments.count > 1 {
                    Button(action: saveAllAttachments) {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.down.on.square")
                                .font(.system(size: 11))
                            Text("Save All")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Color.accentColor.opacity(0.1))
                        )
                        .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                }
                
                Text("Press Space to Quick Look")
                    .font(.system(size: 10))
                    .foregroundColor(Color(NSColor.tertiaryLabelColor))
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)
            
            // Attachment chips with keyboard handling
            AttachmentListView(
                attachments: attachments,
                selectedIndex: $selectedIndex,
                thumbnailCache: thumbnailCache,
                quickLookState: quickLookState,
                onSave: saveAttachment
            )
        }
        .background(Color(NSColor.controlBackgroundColor))
        .onAppear {
            // Pre-cache thumbnails in background
            thumbnailCache.cacheAttachments(attachments)
            
            // Set initial selection for keyboard navigation
            if !attachments.isEmpty && selectedIndex == nil {
                selectedIndex = 0
                quickLookState.selectAttachment(attachments[0], allAttachments: attachments)
            }
        }
    }
    
    private func saveAttachment(_ attachment: Attachment) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = attachment.filename
        panel.canCreateDirectories = true
        
        panel.begin { response in
            if response == .OK, let url = panel.url {
                do {
                    try attachment.data.write(to: url)
                } catch {
                    print("Failed to save attachment: \(error)")
                }
            }
        }
    }
    
    private func saveAllAttachments() {
        let panel = NSOpenPanel()
        panel.message = "Choose a folder to save all attachments"
        panel.prompt = "Save All"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        
        panel.begin { response in
            if response == .OK, let folderURL = panel.url {
                for attachment in attachments {
                    let fileURL = folderURL.appendingPathComponent(attachment.filename)
                    do {
                        // Handle duplicate filenames
                        var finalURL = fileURL
                        var counter = 1
                        while FileManager.default.fileExists(atPath: finalURL.path) {
                            let ext = fileURL.pathExtension
                            let name = fileURL.deletingPathExtension().lastPathComponent
                            let newName = "\(name) (\(counter)).\(ext)"
                            finalURL = folderURL.appendingPathComponent(newName)
                            counter += 1
                        }
                        try attachment.data.write(to: finalURL)
                    } catch {
                        print("Failed to save attachment \(attachment.filename): \(error)")
                    }
                }
            }
        }
    }
}

// Thumbnail cache to avoid recreating images on every render
class ThumbnailCache: ObservableObject {
    @Published private var cache: [UUID: NSImage] = [:]
    private let queue = DispatchQueue(label: "thumbnail.cache", qos: .userInitiated)
    
    func thumbnail(for attachment: Attachment) -> NSImage? {
        return cache[attachment.id]
    }
    
    func cacheAttachments(_ attachments: [Attachment]) {
        for attachment in attachments {
            if cache[attachment.id] == nil && isImageAttachment(attachment) {
                queue.async { [weak self] in
                    if let image = NSImage(data: attachment.data) {
                        // Create a smaller thumbnail
                        let thumbnail = self?.createThumbnail(from: image, maxSize: 72)
                        DispatchQueue.main.async {
                            self?.cache[attachment.id] = thumbnail
                        }
                    }
                }
            }
        }
    }
    
    private func createThumbnail(from image: NSImage, maxSize: CGFloat) -> NSImage {
        let size = image.size
        let scale = min(maxSize / size.width, maxSize / size.height, 1.0)
        let newSize = NSSize(width: size.width * scale, height: size.height * scale)
        
        let thumbnail = NSImage(size: newSize)
        thumbnail.lockFocus()
        image.draw(in: NSRect(origin: .zero, size: newSize))
        thumbnail.unlockFocus()
        
        return thumbnail
    }
    
    private func isImageAttachment(_ attachment: Attachment) -> Bool {
        let ext = (attachment.filename as NSString).pathExtension.lowercased()
        return ["jpg", "jpeg", "png", "gif", "webp", "heic", "bmp", "tiff"].contains(ext)
    }
}

// NSView-based attachment list for proper keyboard handling
struct AttachmentListView: NSViewRepresentable {
    let attachments: [Attachment]
    @Binding var selectedIndex: Int?
    let thumbnailCache: ThumbnailCache
    let quickLookState: QuickLookState
    let onSave: (Attachment) -> Void
    
    func makeNSView(context: Context) -> AttachmentListNSView {
        let view = AttachmentListNSView()
        view.delegate = context.coordinator
        return view
    }
    
    func updateNSView(_ nsView: AttachmentListNSView, context: Context) {
        context.coordinator.attachments = attachments
        context.coordinator.selectedIndex = selectedIndex
        context.coordinator.thumbnailCache = thumbnailCache
        context.coordinator.quickLookState = quickLookState
        context.coordinator.onSave = onSave
        context.coordinator.onSelectionChange = { index in
            selectedIndex = index
        }
        nsView.coordinator = context.coordinator
        nsView.reloadData()
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }
    
    class Coordinator: NSObject {
        var attachments: [Attachment] = []
        var selectedIndex: Int?
        var thumbnailCache: ThumbnailCache?
        var quickLookState: QuickLookState?
        var onSave: ((Attachment) -> Void)?
        var onSelectionChange: ((Int?) -> Void)?
    }
}

class AttachmentListNSView: NSView {
    weak var delegate: AttachmentListView.Coordinator?
    var coordinator: AttachmentListView.Coordinator?
    private var scrollView: NSScrollView!
    private var stackView: NSStackView!
    private var chipViews: [AttachmentChipNSView] = []
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupUI()
    }
    
    private func setupUI() {
        scrollView = NSScrollView()
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        
        stackView = NSStackView()
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 8
        stackView.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        
        scrollView.documentView = stackView
        addSubview(scrollView)
        
        // Fixed height for the row - chips are ~52px, add 8px for 4px padding top/bottom
        let rowHeight: CGFloat = 60
        
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: rowHeight),
            
            // Force stackView to fill scroll view height for proper centering
            stackView.heightAnchor.constraint(equalToConstant: rowHeight)
        ])
    }
    
    override var acceptsFirstResponder: Bool { true }
    
    override func becomeFirstResponder() -> Bool {
        reloadData() // Update visual state
        return true
    }
    
    override func resignFirstResponder() -> Bool {
        reloadData() // Update visual state
        return true
    }
    
    func reloadData() {
        // Remove old chips
        chipViews.forEach { $0.removeFromSuperview() }
        chipViews.removeAll()
        
        guard let coordinator = coordinator else { return }
        
        for (index, attachment) in coordinator.attachments.enumerated() {
            let chipView = AttachmentChipNSView(
                attachment: attachment,
                isSelected: coordinator.selectedIndex == index,
                thumbnail: coordinator.thumbnailCache?.thumbnail(for: attachment)
            )
            chipView.onTap = { [weak self] in
                self?.selectAttachment(at: index)
            }
            chipView.onDoubleTap = { [weak self] in
                self?.coordinator?.onSave?(attachment)
            }
            stackView.addArrangedSubview(chipView)
            chipViews.append(chipView)
        }
    }
    
    private func selectAttachment(at index: Int) {
        guard let coordinator = coordinator, index < coordinator.attachments.count else { return }
        
        coordinator.onSelectionChange?(index)
        coordinator.quickLookState?.selectAttachment(
            coordinator.attachments[index],
            allAttachments: coordinator.attachments
        )
        
        // Make sure we're first responder for keyboard events
        window?.makeFirstResponder(self)
        reloadData()
    }
    
    override func keyDown(with event: NSEvent) {
        guard let coordinator = coordinator else {
            super.keyDown(with: event)
            return
        }
        
        switch event.keyCode {
        case 49: // Space bar - Quick Look
            if let index = coordinator.selectedIndex, index < coordinator.attachments.count {
                coordinator.quickLookState?.previewAttachment(
                    coordinator.attachments[index],
                    allAttachments: coordinator.attachments
                )
            }
        case 123: // Left arrow
            if let current = coordinator.selectedIndex, current > 0 {
                selectAttachment(at: current - 1)
            }
        case 124: // Right arrow
            if let current = coordinator.selectedIndex, current < coordinator.attachments.count - 1 {
                selectAttachment(at: current + 1)
            }
        case 36: // Return - save
            if let index = coordinator.selectedIndex, index < coordinator.attachments.count {
                coordinator.onSave?(coordinator.attachments[index])
            }
        default:
            super.keyDown(with: event)
        }
    }
    
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        return true
    }
    
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = coordinator?.quickLookState
        panel.delegate = coordinator?.quickLookState
    }
    
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {}
}

class AttachmentChipNSView: NSView {
    let attachment: Attachment
    let isSelected: Bool
    let thumbnail: NSImage?
    var onTap: (() -> Void)?
    var onDoubleTap: (() -> Void)?
    
    private var isHovered = false
    private var trackingArea: NSTrackingArea?
    
    init(attachment: Attachment, isSelected: Bool, thumbnail: NSImage?) {
        self.attachment = attachment
        self.isSelected = isSelected
        self.thumbnail = thumbnail
        super.init(frame: .zero)
        
        wantsLayer = true
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) not implemented")
    }
    
    private func setupUI() {
        translatesAutoresizingMaskIntoConstraints = false
        
        // Container stack
        let hStack = NSStackView()
        hStack.orientation = .horizontal
        hStack.spacing = 8
        hStack.translatesAutoresizingMaskIntoConstraints = false
        hStack.edgeInsets = NSEdgeInsets(top: 8, left: 10, bottom: 8, right: 10)
        
        // Thumbnail/icon
        let iconView = createIconView()
        hStack.addArrangedSubview(iconView)
        
        // Text stack
        let textStack = NSStackView()
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        
        let nameLabel = NSTextField(labelWithString: attachment.filename)
        nameLabel.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.maximumNumberOfLines = 1
        
        let sizeLabel = NSTextField(labelWithString: formatSize(attachment.data.count))
        sizeLabel.font = NSFont.systemFont(ofSize: 10)
        sizeLabel.textColor = .secondaryLabelColor
        
        textStack.addArrangedSubview(nameLabel)
        textStack.addArrangedSubview(sizeLabel)
        hStack.addArrangedSubview(textStack)
        
        addSubview(hStack)
        
        NSLayoutConstraint.activate([
            hStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            hStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            hStack.topAnchor.constraint(equalTo: topAnchor),
            hStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            widthAnchor.constraint(lessThanOrEqualToConstant: 200)
        ])
        
        updateAppearance()
    }
    
    private func createIconView() -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 4
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.translatesAutoresizingMaskIntoConstraints = false
        
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 36),
            container.heightAnchor.constraint(equalToConstant: 36)
        ])
        
        if let thumb = thumbnail {
            let imageView = NSImageView(image: thumb)
            imageView.imageScaling = .scaleProportionallyUpOrDown
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.wantsLayer = true
            imageView.layer?.cornerRadius = 4
            imageView.layer?.masksToBounds = true
            container.addSubview(imageView)
            
            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                imageView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                imageView.topAnchor.constraint(equalTo: container.topAnchor),
                imageView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
            ])
        } else {
            let icon = NSImageView(image: NSImage(systemSymbolName: iconName, accessibilityDescription: nil)!)
            icon.contentTintColor = .controlAccentColor
            icon.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(icon)
            
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: container.centerXAnchor),
                icon.centerYAnchor.constraint(equalTo: container.centerYAnchor)
            ])
        }
        
        return container
    }
    
    private var iconName: String {
        let ext = (attachment.filename as NSString).pathExtension.lowercased()
        switch ext {
        case "pdf": return "doc.fill"
        case "doc", "docx": return "doc.text.fill"
        case "xls", "xlsx": return "tablecells.fill"
        case "ppt", "pptx": return "play.rectangle.fill"
        case "zip", "rar", "7z", "gz", "tar": return "doc.zipper"
        case "jpg", "jpeg", "png", "gif", "webp", "heic", "bmp", "tiff": return "photo.fill"
        case "mp3", "wav", "m4a", "aac", "flac": return "waveform"
        case "mp4", "mov", "avi", "mkv", "webm": return "film.fill"
        case "txt", "rtf": return "doc.text"
        case "html", "htm": return "globe"
        case "json", "xml": return "curlybraces"
        case "swift", "py", "js", "ts", "java", "cpp", "c", "h": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }
    
    private func formatSize(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
    
    private func updateAppearance() {
        layer?.cornerRadius = 8
        
        if isSelected {
            layer?.backgroundColor = NSColor.white.cgColor
            layer?.borderWidth = 2
            layer?.borderColor = NSColor.controlAccentColor.cgColor
        } else if isHovered {
            layer?.backgroundColor = NSColor.white.cgColor
            layer?.borderWidth = 1
            layer?.borderColor = NSColor.separatorColor.cgColor
        } else {
            layer?.backgroundColor = NSColor.white.cgColor
            layer?.borderWidth = 0.5
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
    
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingArea {
            removeTrackingArea(area)
        }
        trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeInKeyWindow],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea!)
    }
    
    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }
    
    override func mouseExited(with event: NSEvent) {
        isHovered = false
        updateAppearance()
    }
    
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleTap?()
        } else {
            onTap?()
        }
    }
}


#Preview {
    var email = ParsedEmail()
    email.from = "John Doe <john@example.com>"
    email.to = "jane@example.com"
    email.subject = "Test Email"
    email.body = "This is a test email body."
    return EmailView(email: email)
}
