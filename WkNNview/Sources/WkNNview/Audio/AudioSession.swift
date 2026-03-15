import Foundation
import AVFoundation
import CoreAudio

/// Full-featured audio session manager.
class AudioSession: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var isRecording = false
    @Published private(set) var volume: Float = 1.0
    @Published private(set) var isMuted = false
    @Published private(set) var currentDevice: AudioDevice?
    @Published private(set) var availableDevices: [AudioDevice] = []
    @Published private(set) var inputLevel: Float = 0.0
    @Published private(set) var outputLevel: Float = 0.0

    private var audioPlayer: AVAudioPlayer?
    private var audioRecorder: AVAudioRecorder?
    private var audioEngine: AVAudioEngine?
    private var timer: Timer?

    /// Shared instance.
    static let shared = AudioSession()

    private init() {
        setupSession()
        scanDevices()
    }

    deinit {
        stop()
        timer?.invalidate()
    }

    private func setupSession() {
        do {
            // Configure audio session
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [
                .allowBluetooth,
                .allowBluetoothA2DP,
                .defaultToSpeaker,
                .mixWithOthers
            ])
            try session.setActive(true)

            // Observe route changes
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleRouteChange),
                name: AVAudioSession.routeChangeNotification,
                object: nil
            )

            // Observe media interruption
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleInterruption),
                name: AVAudioSession.interruptionNotification,
                object: nil
            )
        } catch {
            print("Audio session setup failed: \(error)")
        }
    }

    /// Scan available audio devices.
    func scanDevices() {
        availableDevices = AudioDeviceManager.getAvailableDevices()
        currentDevice = AudioDeviceManager.getDefaultOutputDevice()
    }

    // MARK: - Playback

    /// Play audio from URL.
    func play(url: URL) throws {
        stop()

        audioPlayer = try AVAudioPlayer(contentsOf: url)
        audioPlayer?.delegate = self
        audioPlayer?.volume = volume
        audioPlayer?.prepareToPlay()
        audioPlayer?.play()

        isPlaying = true
        startLevelMetering()
    }

    /// Play audio from data.
    func play(data: Data) throws {
        stop()

        audioPlayer = try AVAudioPlayer(data: data)
        audioPlayer?.delegate = self
        audioPlayer?.volume = volume
        audioPlayer?.prepareToPlay()
        audioPlayer?.play()

        isPlaying = true
        startLevelMetering()
    }

    /// Pause playback.
    func pause() {
        audioPlayer?.pause()
        isPlaying = false
    }

    /// Resume playback.
    func resume() {
        audioPlayer?.play()
        isPlaying = true
    }

    /// Stop playback.
    func stop() {
        audioPlayer?.stop()
        audioPlayer = nil
        isPlaying = false
        stopLevelMetering()
    }

    /// Set volume (0.0 - 1.0).
    func setVolume(_ volume: Float) {
        self.volume = max(0, min(1, volume))
        audioPlayer?.volume = self.volume
    }

    /// Toggle mute.
    func toggleMute() {
        isMuted.toggle()
        audioPlayer?.volume = isMuted ? 0 : volume
    }

    // MARK: - Recording

    /// Start recording to URL.
    func startRecording(to url: URL) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 2,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        audioRecorder = try AVAudioRecorder(url: url, settings: settings)
        audioRecorder?.delegate = self
        audioRecorder?.isMeteringEnabled = true
        audioRecorder?.record()

        isRecording = true
        startLevelMetering()
    }

    /// Stop recording.
    func stopRecording() -> URL? {
        audioRecorder?.stop()
        let url = audioRecorder?.url
        audioRecorder = nil
        isRecording = false
        stopLevelMetering()
        return url
    }

    /// Pause recording.
    func pauseRecording() {
        audioRecorder?.pause()
    }

    /// Resume recording.
    func resumeRecording() {
        audioRecorder?.record()
    }

    // MARK: - Audio Engine (Advanced)

    /// Setup audio engine for real-time processing.
    func setupAudioEngine() throws {
        audioEngine = AVAudioEngine()

        let inputNode = audioEngine?.inputNode
        let outputNode = audioEngine?.outputNode

        // Install tap on input for monitoring
        let inputFormat = inputNode?.inputFormat(forBus: 0)
        inputNode?.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { _, _ in
            // Process input buffer
        }

        try audioEngine?.start()
    }

    /// Stop audio engine.
    func stopAudioEngine() {
        audioEngine?.stop()
        audioEngine = nil
    }

    // MARK: - Device Selection

    /// Set output device.
    func setOutputDevice(_ device: AudioDevice) throws {
        try AudioDeviceManager.setDefaultOutputDevice(device)
        currentDevice = device
    }

    // MARK: - Level Metering

    private func startLevelMetering() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.updateLevels()
        }
    }

    private func stopLevelMetering() {
        timer?.invalidate()
        timer = nil
        inputLevel = 0
        outputLevel = 0
    }

    private func updateLevels() {
        if let recorder = audioRecorder, recorder.isMeteringEnabled {
            recorder.updateMeters()
            inputLevel = max(0, recorder.averagePower(forChannel: 0) / 60 + 1)
        }

        if let player = audioPlayer, player.isMeteringEnabled {
            player.updateMeters()
            outputLevel = max(0, player.averagePower(forChannel: 0) / 60 + 1)
        }
    }

    // MARK: - Notifications

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            return
        }

        switch reason {
        case .newDeviceAvailable:
            scanDevices()
        case .oldDeviceUnavailable:
            scanDevices()
        case .categoryChange:
            scanDevices()
        default:
            break
        }
    }

    @objc private func handleInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        switch type {
        case .began:
            // Interruption began
            pause()
        case .ended:
            // Interruption ended
            if let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                if options.contains(.shouldResume) {
                    resume()
                }
            }
        @unknown default:
            break
        }
    }
}

extension AudioSession: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        isPlaying = false
        stopLevelMetering()
    }

    func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        print("Audio decode error: \(error?.localizedDescription ?? "Unknown")")
    }
}

extension AudioSession: AVAudioRecorderDelegate {
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        isRecording = false
        stopLevelMetering()
    }

    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        print("Audio encode error: \(error?.localizedDescription ?? "Unknown")")
    }
}

// MARK: - Audio Device

/// Audio device representation.
struct AudioDevice: Identifiable, Hashable {
    let id: String
    let name: String
    let uid: String
    let isInput: Bool
    let isOutput: Bool
    let channelCount: Int

    static func == (lhs: AudioDevice, rhs: AudioDevice) -> Bool {
        return lhs.uid == rhs.uid
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(uid)
    }
}

// MARK: - Audio Device Manager

/// Core Audio device management.
enum AudioDeviceManager {
    /// Get all available audio devices.
    static func getAvailableDevices() -> [AudioDevice] {
        var devices: [AudioDevice] = []

        var propertySize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            0,
            nil,
            &propertySize
        )

        guard status == noErr else { return [] }

        let deviceCount = Int(propertySize) / MemoryLayout<AudioDeviceID>.size
        var audioDevices = [AudioDeviceID](repeating: 0, count: deviceCount)

        status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDevices,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            0,
            nil,
            &propertySize,
            &audioDevices
        )

        guard status == noErr else { return [] }

        for deviceId in audioDevices {
            if let device = createDevice(from: deviceId) {
                devices.append(device)
            }
        }

        return devices
    }

    /// Get default output device.
    static func getDefaultOutputDevice() -> AudioDevice? {
        var propertySize: UInt32 = MemoryLayout<AudioDeviceID>.size
        var deviceId: AudioDeviceID = 0

        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            0,
            nil,
            &propertySize,
            &deviceId
        )

        guard status == noErr else { return nil }

        return createDevice(from: deviceId)
    }

    /// Set default output device.
    static func setDefaultOutputDevice(_ device: AudioDevice) throws {
        var deviceId = device.id

        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            0,
            nil,
            MemoryLayout<AudioDeviceID>.size,
            &deviceId
        )

        guard status == noErr else {
            throw NSError(domain: "AudioDevice", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Failed to set output device"])
        }
    }

    private static func createDevice(from deviceId: AudioDeviceID) -> AudioDevice? {
        // Get device name
        var propertySize: UInt32 = 256
        var nameBuffer = [CChar](repeating: 0, count: 256)

        let nameStatus = AudioObjectGetPropertyData(
            deviceId,
            &AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceNameCFString,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            ),
            0,
            nil,
            &propertySize,
            &nameBuffer
        )

        guard nameStatus == noErr else { return nil }

        let name = String(cString: nameBuffer)

        // Get channel count
        var channelCount: UInt32 = 0
        propertySize = MemoryLayout<UInt32>.size

        let channelStatus = AudioObjectGetPropertyData(
            deviceId,
            &AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            ),
            0,
            nil,
            &propertySize,
            &channelCount
        )

        return AudioDevice(
            id: String(deviceId),
            name: name,
            uid: String(deviceId),
            isInput: true,
            isOutput: true,
            channelCount: Int(channelCount)
        )
    }
}
