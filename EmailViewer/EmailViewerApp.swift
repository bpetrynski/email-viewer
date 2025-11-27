import SwiftUI

@main
struct EmailViewerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        // Welcome window
        WindowGroup(id: "welcome") {
            WelcomeView()
                .handlesExternalEvents(preferring: [], allowing: ["*"])
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 600, height: 500)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
        
        // Document viewer
        DocumentGroup(viewing: EmailDocument.self) { config in
            EmailDocumentView(document: config.document, fileURL: config.fileURL)
                .onAppear {
                    // Close welcome window when a document opens
                    AppDelegate.closeWelcomeWindow()
                }
        }
        .defaultSize(width: 900, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    static func closeWelcomeWindow() {
        DispatchQueue.main.async {
            for window in NSApp.windows {
                // Find welcome window by checking if it's a small window without a document
                if window.representedURL == nil,
                   !window.title.contains(".eml"),
                   !window.title.contains(".msg"),
                   window.frame.width <= 650 && window.frame.height <= 550 {
                    window.close()
                    break
                }
            }
        }
    }
}

struct EmailDocumentView: View {
    let document: EmailDocument
    let fileURL: URL?
    
    @StateObject private var controller = EmailDocumentController()
    
    var body: some View {
        Group {
            if controller.isLoading {
                LoadingView()
            } else if let error = controller.email.error {
                ErrorView(error: error)
            } else {
                EmailView(email: controller.email)
            }
        }
        .onAppear {
            if let url = fileURL {
                controller.loadEmail(from: url)
            }
        }
    }
}

struct LoadingView: View {
    var body: some View {
        VStack(spacing: 16) {
            ProgressView()
                .scaleEffect(1.5)
            Text("Loading email...")
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }
}

struct ErrorView: View {
    let error: String
    
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 48))
                .foregroundStyle(
                    LinearGradient(
                        colors: [.orange, .red],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            
            Text("Unable to load email")
                .font(.system(size: 18, weight: .semibold))
            
            Text(error)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
                .frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(NSColor.windowBackgroundColor))
    }
}
