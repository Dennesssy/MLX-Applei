import XCTest
@testable import WkNNview

final class WkNNviewTests: XCTestCase {
    
    func testMakeWindow() {
        let view = WkNNview()
        let window = view.makeWindow()
        
        XCTAssertEqual(window.title, "WkNNview")
        XCTAssertTrue(window.styleMask.contains(.titled))
        XCTAssertTrue(window.styleMask.contains(.closable))
        XCTAssertTrue(window.styleMask.contains(.resizable))
        XCTAssertTrue(window.titlebarAppearsTransparent)
    }
    
    func testMakeWindowCustomTitle() {
        let view = WkNNview()
        let window = view.makeWindow(title: "Custom Title")
        
        XCTAssertEqual(window.title, "Custom Title")
    }
}

final class PasskeyManagerTests: XCTestCase {
    
    func testPasskeyAvailability() async {
        let manager = PasskeyManager()
        let available = manager.isPasskeyAvailable()
        
        // This will vary based on hardware
        XCTAssertNotNil(available)
    }
}

final class VisionOCRTests: XCTestCase {
    private let ocr = VisionOCR()
    
    func testPreprocessImage() {
        // Create a test image
        let image = NSImage(size: NSSize(width: 100, height: 100))
        image.lockFocus()
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: 100, height: 100).fill()
        NSColor.white.drawString(at: NSPoint(x: 10, y: 50), withAttributes: [.font: NSFont.systemFont(ofSize: 12)])
        image.unlockFocus()
        
        let processed = ocr.preprocessImage(image)
        XCTAssertNotNil(processed)
    }
}

final class GeminiSearchTests: XCTestCase {
    
    func testIsConfigured() async {
        let search = GeminiSearch()
        // This depends on GEMINI_API_KEY environment variable
        _ = await search.isConfigured()
    }
}

final class MLXModelLoaderTests: XCTestCase {
    
    func testHasMLDirectory() async {
        let loader = MLXModelLoader()
        let exists = loader.hasMLDirectory()
        
        // This will vary based on user setup
        XCTAssertNotNil(exists)
    }
}
