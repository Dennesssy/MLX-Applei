# WkNNview

Advanced AppKit browser with floating glass toolbars, passkey authentication, and AI-powered search.

## Features

- 🎨 **Floating Glass Toolbars** - NSVisualEffectView with blur materials
- 🔐 **Passkey Authentication** - Touch ID / Face ID via LocalAuthentication
- 🔍 **Gemini AI Search** - Google Gemini API integration
- 👁️ **Vision OCR** - Apple Vision framework text recognition
- 🤖 **MLX VLM Support** - Load vision-language models from ~/ml
- 🌐 **WKWebView Automation** - JavaScript bridge for web automation
- 📡 **Login Status API** - W3C federated identity support

## Requirements

- macOS 15.0+
- Swift 6.0+
- Xcode 16+

## Installation

### Swift Package Manager

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/your-org/WkNNview", from: "1.0.0")
]
```

## Usage

### Basic Window

```swift
import WkNNview

let view = WkNNview()
let window = view.makeWindow(title: "My App")
window.makeKeyAndOrderFront(nil)
```

### Passkey Authentication

```swift
let manager = PasskeyManager()

Task {
    do {
        let success = try await manager.authenticate()
        if success {
            // User authenticated
        }
    } catch {
        // Handle error
    }
}
```

### Gemini AI Search

```swift
let search = GeminiSearch()

Task {
    do {
        let result = try await search.search(query: "What's the weather?")
        print(result)
    } catch {
        // Handle error
    }
}
```

### Vision OCR

```swift
let ocr = VisionOCR()

Task {
    do {
        let text = try await ocr.recognizeText(from: imagePath)
        print(text)
    } catch {
        // Handle error
    }
}
```

### MLX Model Loading

```swift
let loader = MLXModelLoader()

Task {
    do {
        let models = try await loader.scanForModels()
        try await loader.loadModel(name: models.first!.name)
        let result = try await loader.generate(prompt: "Hello")
        print(result)
    } catch {
        // Handle error
    }
}
```

## Configuration

### Gemini API Key

Set the `GEMINI_API_KEY` environment variable:

```bash
export GEMINI_API_KEY="your-api-key"
```

Or create a `.env` file in your project root.

### ML Models

Place MLX/MLPackage models in `~/ml`:

```
~/ml/
├── qwen-vl-7b/
│   ├── config.json
│   ├── tokenizer.json
│   └── weights.mlx
└── gemma-3-4b/
    └── ...
```

## Project Structure

```
WkNNview/
├── Package.swift
├── Sources/
│   ├── WkNNview/
│   │   ├── WkNNview.swift              # Main window factory
│   │   ├── UI/
│   │   │   ├── FloatingGlassToolbar.swift
│   │   │   ├── NavigationPills.swift
│   │   │   ├── ArrowButtons.swift
│   │   │   ├── AppleIntelligenceButton.swift
│   │   │   └── WelcomeView.swift
│   │   ├── Auth/
│   │   │   ├── PasskeyManager.swift
│   │   │   └── LoginStatusAPI.swift
│   │   ├── AI/
│   │   │   ├── GeminiSearch.swift
│   │   │   ├── VisionOCR.swift
│   │   │   └── MLXModelLoader.swift
│   │   └── WebView/
│   │       ├── WkNNWebView.swift
│   │       └── JSBridge.swift
│   └── WkNNviewApp/
│       └── main.swift
└── Tests/
    └── WkNNviewTests/
```

## UI Layout

```
┌─────────────────────────────────────────────────────────┐
│  [Back Pill]                    [Up Arrow] [Forward]    │
│  ═══════════════════════════════════════════════════    │
│                                                         │
│                                                         │
│                      WKWebView                          │
│                                                         │
│                                                         │
│  [AI Sparkle]                          [Down Arrow]     │
└─────────────────────────────────────────────────────────┘
```

## License

MIT
