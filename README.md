<p align="center">
  <img src="EmailViewer/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" alt="Email Viewer Icon" width="128" height="128">
</p>

<h1 align="center">Email Viewer</h1>

<p align="center">
  <strong>A simple, standalone macOS app for viewing .eml and .msg email files</strong>
</p>

<p align="center">
  <a href="#features">Features</a> •
  <a href="#installation">Installation</a> •
  <a href="#usage">Usage</a> •
  <a href="#building">Building</a> •
  <a href="#license">License</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2013+-blue?style=flat-square" alt="Platform">
  <img src="https://img.shields.io/badge/swift-5.9+-orange?style=flat-square" alt="Swift">
  <img src="https://img.shields.io/badge/license-MIT-green?style=flat-square" alt="License">
</p>

---

## Overview

**Email Viewer** is a native macOS application that opens and displays `.eml` (RFC 822) and `.msg` (Outlook) email files with a clean, modern interface inspired by Apple Mail. No email client or account required — just double-click an email file to view it.

Perfect for:
- 📧 Viewing exported or archived emails
- 🔍 Forensic analysis of email files  
- 📎 Extracting attachments from email files
- 🖥️ Quick preview without a full email client

## Features

- **Native macOS App** — Built with SwiftUI for a fast, lightweight experience
- **Dual Format Support** — Opens both `.eml` and `.msg` (Outlook) files
- **Modern UI** — Clean email display with sender avatars, headers, and formatted body
- **HTML Email Support** — Full HTML rendering with dark mode compatibility
- **Plain Text Toggle** — Switch between HTML and plain text views
- **Raw Message View** — Inspect original email headers and source
- **Attachment Handling** — View, Quick Look preview, and save attachments
- **Drag & Drop** — Drop email files directly onto the app
- **RFC 2047 Decoding** — Properly handles encoded headers (UTF-8, Base64, Quoted-Printable)
- **Multipart Support** — Handles complex email structures with inline images

## Installation

### Download Release

1. Download the latest release from the [Releases](https://github.com/bpetrynski/email-viewer/releases) page
2. Drag `Email Viewer.app` to your Applications folder
3. Double-click to open (you may need to right-click → Open the first time)

### Build from Source

See [Building](#building) below for instructions.

## Usage

### Opening Files

- **Double-click** any `.eml` or `.msg` file to open it in Email Viewer
- **Drag & drop** files onto the app icon or welcome window
- Use **File → Open** (⌘O) to browse for files

### Viewing Options

| Action | Description |
|--------|-------------|
| Toggle HTML/Plain | Switch between HTML rendering and plain text |
| Show Raw Message | View original email headers and source |
| Quick Look | Press **Space** with an attachment selected |
| Save Attachment | Double-click an attachment or press **Return** |
| Save All | Click "Save All" to save all attachments to a folder |

### Setting as Default App

To set Email Viewer as the default app for `.eml` files:

1. Right-click any `.eml` file in Finder
2. Select **Get Info** (⌘I)
3. Under "Open with", select **Email Viewer**
4. Click **Change All...** to apply to all `.eml` files

## Requirements

- **macOS 13.0 (Ventura)** or later
- **Python 3** (comes pre-installed on macOS)
- For `.msg` files: `olefile` Python package (`pip3 install olefile`)

## Building

### Prerequisites

- Xcode 15.0 or later
- macOS 13.0 or later

### Build Steps

1. Clone the repository:
   ```bash
   git clone https://github.com/bpetrynski/email-viewer.git
   cd email-viewer
   ```

2. Open in Xcode:
   ```bash
   open EmailViewer.xcodeproj
   ```

3. Select your development team in **Signing & Capabilities** (or leave blank for local builds)

4. Build and run with **⌘R**

### Command Line Build

```bash
xcodebuild -project EmailViewer.xcodeproj \
           -scheme "Email Viewer" \
           -configuration Release \
           build
```

## Project Structure

```
email-viewer/
├── EmailViewer/
│   ├── EmailViewerApp.swift     # App entry point with DocumentGroup
│   ├── EmailDocument.swift      # FileDocument for email files
│   ├── EmailParser.swift        # Swift interface to Python parsers
│   ├── EmailView.swift          # Main UI components
│   ├── WelcomeView.swift        # Welcome/drop zone window
│   ├── email_parser.py          # EML file parser (RFC 822)
│   ├── msg_parser.py            # MSG file parser (Outlook/OLE)
│   ├── Info.plist               # Document type declarations
│   ├── EmailViewer.entitlements # Sandbox permissions
│   └── Assets.xcassets/         # App icons and colors
└── EmailViewer.xcodeproj/       # Xcode project
```

## How It Works

Email Viewer uses Python scripts bundled within the app to parse email files:

- **EML files** are parsed using Python's built-in `email` library, which fully supports RFC 822/2822/5322 email formats
- **MSG files** are parsed using the `olefile` library to read Outlook's OLE compound document format

The parsed email data is passed back to Swift as JSON, which then renders the email using native SwiftUI views.

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.

---

<p align="center">
  Made with ❤️ for the macOS community
</p>
