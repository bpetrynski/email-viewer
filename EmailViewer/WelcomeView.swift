import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct WelcomeView: View {
    @State private var isDragOver = false
    @State private var pulseAnimation = false
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            
            // Drop zone
            VStack(spacing: 20) {
                // Icon
                ZStack {
                    // Glow effect
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.accentColor.opacity(0.3), Color.clear],
                                center: .center,
                                startRadius: 30,
                                endRadius: 70
                            )
                        )
                        .frame(width: 140, height: 140)
                        .scaleEffect(pulseAnimation ? 1.1 : 1.0)
                        .opacity(isDragOver ? 1 : 0.5)
                    
                    // Mail icon
                    Image(systemName: "envelope.open")
                        .font(.system(size: 56, weight: .light))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.accentColor, Color.accentColor.opacity(0.7)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .scaleEffect(isDragOver ? 1.15 : 1.0)
                }
                .animation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true), value: pulseAnimation)
                
                // Text
                VStack(spacing: 6) {
                    Text("Drop Email File Here")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                    
                    Text("or click the button below to browse")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                
                // Open button
                Button(action: openFilePicker) {
                    HStack(spacing: 8) {
                        Image(systemName: "folder")
                            .font(.system(size: 14, weight: .medium))
                        Text("Open Email File...")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.accentColor)
                    )
                    .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
                
                // Supported formats
                HStack(spacing: 16) {
                    FormatBadge(format: ".eml", description: "Email")
                    FormatBadge(format: ".msg", description: "Outlook")
                }
                .padding(.top, 8)
            }
            .frame(maxWidth: 320)
            .padding(.horizontal, 32)
            .padding(.vertical, 36)
            .background(
                RoundedRectangle(cornerRadius: 20)
                    .fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 20)
                            .strokeBorder(
                                isDragOver ? Color.accentColor : Color(NSColor.separatorColor),
                                style: StrokeStyle(lineWidth: isDragOver ? 3 : 1, dash: [10, 5])
                            )
                    )
            )
            .scaleEffect(isDragOver ? 1.02 : 1.0)
            .animation(.spring(response: 0.3), value: isDragOver)
            .padding(.horizontal, 40)
            
            Spacer()
            
            // Footer
            HStack(spacing: 4) {
                Text("Email Viewer")
                    .font(.system(size: 12, weight: .medium))
                Text("•")
                Text("View EML & MSG files")
                    .font(.system(size: 12))
            }
            .foregroundColor(.secondary)
            .padding(.bottom, 20)
        }
        .frame(minWidth: 500, minHeight: 400)
        .background(backgroundGradient)
        .onAppear {
            pulseAnimation = true
        }
        .onDrop(of: [.fileURL], isTargeted: $isDragOver) { providers in
            handleDrop(providers: providers)
        }
    }
    
    private var backgroundGradient: some View {
        ZStack {
            Color(NSColor.windowBackgroundColor)
            
            // Subtle gradient overlay
            LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.03),
                    Color.clear,
                    Color.accentColor.opacity(0.02)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
    
    private func openFilePicker() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.eml, .msg]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Select an email file to open"
        panel.prompt = "Open"
        
        if panel.runModal() == .OK, let url = panel.url {
            openEmailDocument(at: url)
        }
    }
    
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
            guard error == nil,
                  let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else {
                return
            }
            
            let ext = url.pathExtension.lowercased()
            guard ext == "eml" || ext == "msg" else { return }
            
            DispatchQueue.main.async {
                openEmailDocument(at: url)
            }
        }
        
        return true
    }
    
    private func openEmailDocument(at url: URL) {
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, alreadyOpen, error in
            if error == nil {
                // Close the welcome window after successfully opening a document
                closeWelcomeWindow()
            }
        }
    }
    
    private func closeWelcomeWindow() {
        // Find and close the welcome window
        for window in NSApp.windows {
            if window.contentView?.subviews.first is NSHostingView<WelcomeView> ||
               window.identifier?.rawValue == "welcome" ||
               (window.title.isEmpty && window.styleMask.contains(.fullSizeContentView)) {
                // Check if this is likely the welcome window by its size
                if window.frame.width < 700 && window.frame.height < 600 {
                    window.close()
                    break
                }
            }
        }
    }
}

struct FormatBadge: View {
    let format: String
    let description: String
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: format == ".eml" ? "envelope" : "building.2")
                .font(.system(size: 12))
                .foregroundColor(.accentColor)
            
            VStack(alignment: .leading, spacing: 0) {
                Text(format)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                Text(description)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(NSColor.controlBackgroundColor))
        )
    }
}

#Preview {
    WelcomeView()
}

