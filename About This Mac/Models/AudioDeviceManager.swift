//
//  AudioDeviceManager.swift
//  About This Mac
//
//  Created by iTGemini on 08.12.2026.
//


import Foundation
import CoreAudio
import AVFoundation

final class AtomicLevelContainer: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Float = 0.0
    private var _isInputActive: Bool = false
    private var lastUpdateTime: CFAbsoluteTime = 0.0
    
    var value: Float {
        get {
            lock.lock(); defer { lock.unlock() }
            return _value
        }
        set {
            lock.lock(); defer { lock.unlock() }
            _value = newValue
        }
    }
    
    var isInputActive: Bool {
        get {
            lock.lock(); defer { lock.unlock() }
            return _isInputActive
        }
        set {
            lock.lock(); defer { lock.unlock() }
            _isInputActive = newValue
        }
    }
    
    func shouldThrottle() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let currentTime = CFAbsoluteTimeGetCurrent()
        if currentTime - lastUpdateTime >= 0.033 {
            lastUpdateTime = currentTime
            return false
        }
        return true
    }
}

// MARK: - Global Audio Callback (C-API)

private func audioDeviceIOCallback(
    inDevice: AudioObjectID,
    inNow: UnsafePointer<AudioTimeStamp>,
    inInputData: UnsafePointer<AudioBufferList>,
    inInputTime: UnsafePointer<AudioTimeStamp>,
    outOutputData: UnsafeMutablePointer<AudioBufferList>,
    outOutputTime: UnsafePointer<AudioTimeStamp>,
    inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let clientData = inClientData else { return noErr }
    
    let manager = Unmanaged<AudioDeviceManager>.fromOpaque(clientData).takeUnretainedValue()

    guard manager.sharedLevelContainer.isInputActive else { return noErr }
    
    let numBuffers = Int(inInputData.pointee.mNumberBuffers)
    guard numBuffers > 0 else { return noErr }
    
    var maxPeak: Float = 0.0
    
    var desc = AudioStreamBasicDescription()
    var descSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var descAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat, mScope: kAudioDevicePropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
    let hasDesc = AudioObjectGetPropertyData(inDevice, &descAddr, 0, nil, &descSize, &desc) == noErr
    let isFloat = hasDesc ? ((desc.mFormatFlags & kAudioFormatFlagIsFloat) != 0) : true
    let bits = hasDesc ? Int(desc.mBitsPerChannel) : 32
    let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
    for buf in list {
        guard let mData = buf.mData, buf.mDataByteSize > 0 else { continue }
        let bytes = Int(buf.mDataByteSize)
        if isFloat && bits == 32 {
            let s = mData.assumingMemoryBound(to: Float32.self)
            for j in 0..<min(bytes / 4, 512) { let v = abs(s[j]); if !v.isNaN && !v.isInfinite && v > maxPeak { maxPeak = v } }
        } else if !isFloat && bits == 16 {
            let s = mData.assumingMemoryBound(to: Int16.self)
            for j in 0..<min(bytes / 2, 512) { let v = Float(abs(Int32(s[j]))) / 32768.0; if v > maxPeak { maxPeak = v } }
        } else if !isFloat && bits == 24 {
            let b = mData.assumingMemoryBound(to: UInt8.self)
            for j in 0..<min(bytes / 3, 512) {
                let raw = (Int32(Int8(bitPattern: b[j*3+2])) << 16) | (Int32(b[j*3+1]) << 8) | Int32(b[j*3])
                let v = Float(abs(raw)) / 8388608.0; if v > maxPeak { maxPeak = v }
            }
        } else {
            let s = mData.assumingMemoryBound(to: Int32.self)
            for j in 0..<min(bytes / 4, 512) { let v = Float(abs(Int64(s[j]))) / 2147483648.0; if v > maxPeak { maxPeak = v } }
        }
    }
    
    manager.sharedLevelContainer.value = maxPeak
    
    if !manager.sharedLevelContainer.shouldThrottle() {
        DispatchQueue.main.async { [weak manager] in
            guard let manager = manager else { return }
            manager.inputLevel = maxPeak
        }
    }
    
    return noErr
}

// MARK: - Audio Device Model

struct AudioDevice: Identifiable, Hashable {
    let id: AudioObjectID
    let name: String
    let isInput: Bool
    let isOutput: Bool
    let transportType: String
}

// MARK: - Audio Device Manager

@MainActor
class AudioDeviceManager: ObservableObject {
    @Published var outputDevices: [AudioDevice] = []
    @Published var inputDevices: [AudioDevice] = []
    
    private var isUpdatingFromSystem = false
    
    @Published var inputLevel: Float = 0.0
    @Published var outputMuted = false
    @Published var inputMuted = false
    @Published var outputBalance: Float = 0.5
    @Published var hasBalanceControl = false
    @Published var availableSampleRates: [Double] = []
    @Published var currentSampleRate: Double = 0
    @Published var isLoopbackActive = false
    @Published var isInputTabActive: Bool = false {
        didSet {
            sharedLevelContainer.isInputActive = isInputTabActive
        }
    }
    
    private var captureTask: Task<Void, Never>?
    nonisolated let sharedLevelContainer = AtomicLevelContainer()
    
    private var activeIOProcID: AudioDeviceIOProcID?
    private var monitoredDeviceID: AudioObjectID = 0
    private var levelTimer: Timer?
    
    // MARK: - Selected Devices
    
    @Published var selectedOutputDeviceID: AudioObjectID = 0 {
        didSet {
            guard !isUpdatingFromSystem else { return }
            if selectedOutputDeviceID != 0 && selectedOutputDeviceID != getActiveDeviceID(isInput: false) {
                setActiveDevice(selectedOutputDeviceID, isInput: false)
            }
            updateVolumeFromSystem(isInput: false)
        refreshExtendedAudioControls()
        }
    }
    
    @Published var selectedInputDeviceID: AudioObjectID = 0 {
        didSet {
            guard !isUpdatingFromSystem else { return }
            if selectedInputDeviceID != 0 && selectedInputDeviceID != getActiveDeviceID(isInput: true) {
                setActiveDevice(selectedInputDeviceID, isInput: true)
            }
            updateVolumeFromSystem(isInput: true)
        refreshExtendedAudioControls()
            
            Task {
                startAudioCapture(for: selectedInputDeviceID)
            }
        }
    }
    
    // MARK: - Volumes
    
    @Published var outputVolume: Float = 0.0 {
        didSet {
            guard !isUpdatingFromSystem, selectedOutputDeviceID != 0 else { return }
            let currentSysVol = getVolume(for: selectedOutputDeviceID, isInput: false)
            if abs(outputVolume - currentSysVol) > 0.001 {
                setVolume(outputVolume, for: selectedOutputDeviceID, isInput: false)
            }
        }
    }
    
    @Published var inputVolume: Float = 0.0 {
        didSet {
            guard !isUpdatingFromSystem, selectedInputDeviceID != 0 else { return }
            let currentSysVol = getVolume(for: selectedInputDeviceID, isInput: true)
            if abs(inputVolume - currentSysVol) > 0.001 {
                setVolume(inputVolume, for: selectedInputDeviceID, isInput: true)
            }
        }
    }
    
    // MARK: - Initialization
    
    init() {
        sharedLevelContainer.value = 0.0
        sharedLevelContainer.isInputActive = false
        updateDevices()
        
        isUpdatingFromSystem = true
        let defaultOutputID = getActiveDeviceID(isInput: false) ?? 0
        selectedOutputDeviceID = defaultOutputID != 0 ? defaultOutputID : (outputDevices.first?.id ?? 0)
        
        let defaultInputID = getActiveDeviceID(isInput: true) ?? 0
        selectedInputDeviceID = defaultInputID != 0 ? defaultInputID : (inputDevices.first?.id ?? 0)
        isUpdatingFromSystem = false
        
        updateVolumeFromSystem(isInput: false)
        refreshExtendedAudioControls()
        updateVolumeFromSystem(isInput: true)
        refreshExtendedAudioControls()
        setupSystemListeners()
        
        if selectedInputDeviceID != 0 {
            startAudioCapture(for: selectedInputDeviceID)
        }
    }
    
    deinit {
        captureTask?.cancel()

        let procID = activeIOProcID
        let deviceID = monitoredDeviceID
        if let procID = procID, deviceID != 0 {
            AudioDeviceStop(deviceID, procID)
            AudioDeviceDestroyIOProcID(deviceID, procID)
        }
    }
    
    
    // MARK: - Audio Capture Control
    
    private func startAudioCapture(for deviceID: AudioObjectID) {
        stopAudioCapture()
        guard deviceID != 0 else { return }
        captureTask = Task {
            let status = AVCaptureDevice.authorizationStatus(for: .audio)
            if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard granted else {
                    print("Microphone access denied by the user.")
                    return
                }
            } else if status == .denied || status == .restricted {
                print("Microphone access is denied in Mac System Settings.")
                return
            }

            
            monitoredDeviceID = deviceID
            sharedLevelContainer.value = 0.0
            
            let info = Unmanaged.passUnretained(self).toOpaque()
            var procID: AudioDeviceIOProcID?
            _ = AudioDeviceCreateIOProcID(deviceID, audioDeviceIOCallback, info, &procID)
            
            activeIOProcID = procID
            if let validProcID = procID, self.isInputTabActive {
                AudioDeviceStart(deviceID, validProcID)

                startUIUpdateTask()
            }
        }
    }
    
    /// Extracted into a separate method so that the UI update timer can be triggered both when the device changes and when the "Login" button is pressed.
    private func startUIUpdateTask() {
        captureTask?.cancel()
        
        captureTask = Task { @MainActor in
            while !Task.isCancelled {
                let rawValue = self.sharedLevelContainer.value
                if rawValue >= self.inputLevel {
                    self.inputLevel = rawValue
                } else {
                    self.inputLevel = self.inputLevel * 0.85 + rawValue * 0.15
                }
                
                if self.inputLevel < 0.01 {
                    self.inputLevel = 0.0
                }
                
                try? await Task.sleep(nanoseconds: 33_333_333)
            }
        }
    }
    
    private func stopAudioCapture() {
        captureTask?.cancel()
        captureTask = nil
        
        if let procID = activeIOProcID, monitoredDeviceID != 0 {
            AudioDeviceStop(monitoredDeviceID, procID)
            AudioDeviceDestroyIOProcID(monitoredDeviceID, procID)
        }
        
        activeIOProcID = nil
        monitoredDeviceID = 0
        inputLevel = 0.0
        sharedLevelContainer.value = 0.0
    }
    
    // MARK: - Interface Actions (Interface button controls)

    func activateInputTab() {
        guard !isInputTabActive else { return }
        isInputTabActive = true

        if let procID = activeIOProcID, monitoredDeviceID != 0 {
            AudioDeviceStart(monitoredDeviceID, procID)
            startUIUpdateTask()
        } else if selectedInputDeviceID != 0 {
            startAudioCapture(for: selectedInputDeviceID)
        }
    }
    
    /// Triggering an action in SwiftUI when navigating to the "Log Out" tab
    func deactivateInputTab() {
        stopMicLoopback()
        guard isInputTabActive else { return }
        isInputTabActive = false
        captureTask?.cancel()
        captureTask = nil
        inputLevel = 0.0
        sharedLevelContainer.value = 0.0

        if let procID = activeIOProcID, monitoredDeviceID != 0 {
            AudioDeviceStop(monitoredDeviceID, procID)
        }
    }
    
    // MARK: - Public Device Management
    
    func updateDevices() {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize)
        guard status == noErr && dataSize > 0 else { return }
        
        let deviceCount = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        var deviceIDs = [AudioObjectID](repeating: 0, count: deviceCount)
        
        status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize, &deviceIDs)
        guard status == noErr else { return }
        
        var outputs: [AudioDevice] = []
        var inputs: [AudioDevice] = []
        
        for id in deviceIDs {
            var testAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            var testSize: UInt32 = 0
            let testStatus = AudioObjectGetPropertyDataSize(id, &testAddress, 0, nil, &testSize)
            guard testStatus == noErr else { continue }
            
            let name = getDeviceName(id)
            let transport = getDeviceTransportType(id)
            
            let hasInputStreams = hasStreams(id, isInput: true)
            let hasOutputStreams = hasStreams(id, isInput: false)
            
            if hasOutputStreams {
                outputs.append(AudioDevice(id: id, name: name, isInput: false, isOutput: true, transportType: transport))
            }
            if hasInputStreams {
                inputs.append(AudioDevice(id: id, name: name, isInput: true, isOutput: false, transportType: transport))
            }
        }
        
        self.outputDevices = outputs
        self.inputDevices = inputs
    }
    
    func updateActiveDeviceFromSystem() {
        isUpdatingFromSystem = true
        if let currentActiveOutputID = getActiveDeviceID(isInput: false), self.selectedOutputDeviceID != currentActiveOutputID {
            self.selectedOutputDeviceID = currentActiveOutputID
        }
        if let currentActiveInputID = getActiveDeviceID(isInput: true), self.selectedInputDeviceID != currentActiveInputID {
            self.selectedInputDeviceID = currentActiveInputID
        }
        isUpdatingFromSystem = false
        
        updateVolumeFromSystem(isInput: false)
        refreshExtendedAudioControls()
        updateVolumeFromSystem(isInput: true)
        refreshExtendedAudioControls()
    }
    
    func updateVolumeFromSystem(isInput: Bool) {
        let deviceID = isInput ? selectedInputDeviceID : selectedOutputDeviceID
        guard deviceID != 0 else { return }
        
        let sysVolume = getVolume(for: deviceID, isInput: isInput)
        
        isUpdatingFromSystem = true
        if isInput {
            if abs(self.inputVolume - sysVolume) > 0.001 { self.inputVolume = sysVolume }
        } else {
            if abs(self.outputVolume - sysVolume) > 0.001 { self.outputVolume = sysVolume }
        }
        isUpdatingFromSystem = false
    }
    
    private func setupSystemListeners() {
        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("com.apple.audio.SystemAudioSettingsDidChangeNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            Task { @MainActor in
                self.updateDevices()
                self.updateActiveDeviceFromSystem()
            }
        }
    }
    
    
    
    private func getVolume(for deviceID: AudioObjectID, isInput: Bool) -> Float {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: isInput ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var volume: Float = 0.0
        var dataSize: UInt32 = 0
        
        let sizeStatus = AudioObjectGetPropertyDataSize(deviceID, &propertyAddress, 0, nil, &dataSize)
        guard sizeStatus == noErr && dataSize > 0 else { return 0.0 }
        
        var status = AudioObjectGetPropertyData(deviceID, &propertyAddress, 0, nil, &dataSize, &volume)
        if status == noErr { return volume }
        
        propertyAddress.mElement = 1
        status = AudioObjectGetPropertyData(deviceID, &propertyAddress, 0, nil, &dataSize, &volume)
        if status == noErr { return volume }
        
        return 0.0
    }
    
    private func setVolume(_ value: Float, for deviceID: AudioObjectID, isInput: Bool) {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: isInput ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var volume = value
        let dataSize = UInt32(MemoryLayout<Float>.size)
        
        var isWritable: DarwinBoolean = false
        let status = AudioObjectIsPropertySettable(deviceID, &propertyAddress, &isWritable)
        
        if status == noErr && isWritable.boolValue {
            _ = AudioObjectSetPropertyData(deviceID, &propertyAddress, 0, nil, dataSize, &volume)
        } else {
            propertyAddress.mElement = 1
            _ = AudioObjectSetPropertyData(deviceID, &propertyAddress, 0, nil, dataSize, &volume)
            propertyAddress.mElement = 2
            _ = AudioObjectSetPropertyData(deviceID, &propertyAddress, 0, nil, dataSize, &volume)
        }
    }
    
    private func getDeviceName(_ id: AudioObjectID) -> String {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var dataSize: UInt32 = 0
        let sizeStatus = AudioObjectGetPropertyDataSize(id, &propertyAddress, 0, nil, &dataSize)
        guard sizeStatus == noErr && dataSize > 0 else { return "Unknown Device" }
        
        var maxName: Unmanaged<CFString>?
        let status = AudioObjectGetPropertyData(id, &propertyAddress, 0, nil, &dataSize, &maxName)
        
        if status == noErr, let name = maxName?.takeRetainedValue() {
            return name as String
        }
        return "Unknown Device"
    }
    
    private func getDeviceTransportType(_ id: AudioObjectID) -> String {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = UInt32(MemoryLayout<UInt32>.size)
        var transportType: UInt32 = 0
        
        let status = AudioObjectGetPropertyData(id, &propertyAddress, 0, nil, &dataSize, &transportType)
        guard status == noErr else { return "USB" }
        
        switch transportType {
        case kAudioDeviceTransportTypeBuiltIn: return "Встроенный"
        case kAudioDeviceTransportTypeUSB: return "USB"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"
        case kAudioDeviceTransportTypeHDMI: return "HDMI"
        case kAudioDeviceTransportTypeAirPlay: return "AirPlay"
        default: return "USB"
        }
    }
    
    private func hasStreams(_ id: AudioObjectID, isInput: Bool) -> Bool {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var dataSize: UInt32 = 0
        let status = AudioObjectGetPropertyDataSize(id, &propertyAddress, 0, nil, &dataSize)
        guard status == noErr && dataSize > 0 else { return false }
        
        let streamCount = Int(dataSize) / MemoryLayout<AudioStreamID>.size
        return streamCount > 0
    }
    
    private func getActiveDeviceID(isInput: Bool) -> AudioObjectID? {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var deviceID = AudioObjectID()
        var dataSize = UInt32(MemoryLayout<AudioObjectID>.size)
        let sizeStatus = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize)
        guard sizeStatus == noErr && dataSize > 0 else { return nil }
        
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, &dataSize, &deviceID)
        return status == noErr ? deviceID : nil
    }
    
    private func setActiveDevice(_ id: AudioObjectID, isInput: Bool) {
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        
        var deviceID = id
        let dataSize = UInt32(MemoryLayout<AudioObjectID>.size)
        
        _ = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &propertyAddress, 0, nil, dataSize, &deviceID)
    }

    private var loopbackEngine: AVAudioEngine?

    func refreshExtendedAudioControls() {
        if selectedOutputDeviceID != 0 {
            outputMuted = getMute(selectedOutputDeviceID, isInput: false)
            let bal = getBalance(selectedOutputDeviceID)
            hasBalanceControl = (bal != nil); outputBalance = bal ?? 0.5
        }
        if selectedInputDeviceID != 0 { inputMuted = getMute(selectedInputDeviceID, isInput: true) }
        let id = selectedOutputDeviceID != 0 ? selectedOutputDeviceID : selectedInputDeviceID
        if id != 0 { currentSampleRate = getSampleRate(id); availableSampleRates = getAvailableSampleRates(id) }
    }

    func refreshSampleRates(isInput: Bool) {
        let id = isInput ? selectedInputDeviceID : selectedOutputDeviceID
        guard id != 0 else { return }
        currentSampleRate = getSampleRate(id); availableSampleRates = getAvailableSampleRates(id)
    }

    func toggleMute(isInput: Bool) {
        let id = isInput ? selectedInputDeviceID : selectedOutputDeviceID
        guard id != 0 else { return }
        let next = !(isInput ? inputMuted : outputMuted)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var val: UInt32 = next ? 1 : 0
        AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &val)
        if isInput { inputMuted = next } else { outputMuted = next }
    }

    func setOutputBalance(_ value: Float) {
        let c = min(max(value, 0.0), 1.0); outputBalance = c
        guard selectedOutputDeviceID != 0 else { return }
        var addr = AudioObjectPropertyAddress(mSelector: AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainBalance), mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var val = c
        AudioObjectSetPropertyData(selectedOutputDeviceID, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &val)
    }

    func setSampleRate(_ rate: Double, isInput: Bool) {
        let id = isInput ? selectedInputDeviceID : selectedOutputDeviceID
        guard id != 0 else { return }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var val = Float64(rate)
        if AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<Float64>.size), &val) == noErr { currentSampleRate = rate }
    }

    func toggleMicLoopback() { if isLoopbackActive { stopMicLoopback() } else { startMicLoopback() } }

    private func startMicLoopback() {
        stopMicLoopback()
        let eng = AVAudioEngine(); let inp = eng.inputNode; let fmt = inp.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { return }
        eng.connect(inp, to: eng.mainMixerNode, format: fmt); eng.mainMixerNode.outputVolume = 0.85
        if (try? eng.start()) != nil { loopbackEngine = eng; isLoopbackActive = true }
    }

    func stopMicLoopback() { loopbackEngine?.stop(); loopbackEngine = nil; isLoopbackActive = false }

    private func getMute(_ id: AudioObjectID, isInput: Bool) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var m: UInt32 = 0; var sz = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &sz, &m) == noErr ? (m != 0) : false
    }

    private func getBalance(_ id: AudioObjectID) -> Float? {
        var addr = AudioObjectPropertyAddress(mSelector: AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainBalance), mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(id, &addr) else { return nil }
        var b: Float32 = 0.5; var sz = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &sz, &b) == noErr ? b : nil
    }

    private func getSampleRate(_ id: AudioObjectID) -> Double {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var r: Float64 = 0; var sz = UInt32(MemoryLayout<Float64>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &sz, &r); return r
    }

    private func getAvailableSampleRates(_ id: AudioObjectID) -> [Double] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyAvailableNominalSampleRates, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var sz: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &sz) == noErr, sz > 0 else { return [] }
        var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(sz) / MemoryLayout<AudioValueRange>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &sz, &ranges) == noErr else { return [] }
        let std: [Double] = [44100, 48000, 88200, 96000, 176400, 192000]
        var res: Set<Double> = []
        for r in ranges {
            if r.mMinimum == r.mMaximum { res.insert(r.mMinimum) }
            else { for s in std where s >= r.mMinimum && s <= r.mMaximum { res.insert(s) } }
        }
        return res.sorted()
    }

}
