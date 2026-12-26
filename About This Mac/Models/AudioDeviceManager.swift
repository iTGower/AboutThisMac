import Foundation
import CoreAudio
import AudioToolbox
@preconcurrency import AVFoundation

final class AtomicLevelContainer: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Float = 0.0
    private var _isInputActive: Bool = false
    private var lastUpdateTime: CFAbsoluteTime = 0.0
    
    var value: Float {
        get { lock.lock(); defer { lock.unlock() }; return _value }
        set { lock.lock(); defer { lock.unlock() }; _value = newValue }
    }
    
    var isInputActive: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _isInputActive }
        set { lock.lock(); defer { lock.unlock() }; _isInputActive = newValue }
    }
    
    func shouldThrottle() -> Bool {
        lock.lock(); defer { lock.unlock() }
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastUpdateTime >= 0.033 { lastUpdateTime = now; return false }
        return true
    }
}

private func audioDeviceIOCallback(
    inDevice: AudioObjectID, inNow: UnsafePointer<AudioTimeStamp>,
    inInputData: UnsafePointer<AudioBufferList>, inInputTime: UnsafePointer<AudioTimeStamp>,
    outOutputData: UnsafeMutablePointer<AudioBufferList>, outOutputTime: UnsafePointer<AudioTimeStamp>,
    inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let clientData = inClientData else { return noErr }
    let manager = Unmanaged<AudioDeviceManager>.fromOpaque(clientData).takeUnretainedValue()
    guard manager.sharedLevelContainer.isInputActive else { return noErr }
    
    var desc = AudioStreamBasicDescription()
    var descSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    var descAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
    let hasDesc = AudioObjectGetPropertyData(inDevice, &descAddr, 0, nil, &descSize, &desc) == noErr
    let isFloat = hasDesc ? ((desc.mFormatFlags & kAudioFormatFlagIsFloat) != 0) : true
    let bits = hasDesc && desc.mBitsPerChannel > 0 ? Int(desc.mBitsPerChannel) : 32
    
    var maxPeak: Float = 0.0
    var totalBytes = 0
    for buf in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData)) {
        guard let mData = buf.mData, buf.mDataByteSize > 0 else { continue }
        let bytes = Int(buf.mDataByteSize)
        totalBytes += bytes
        if isFloat && bits == 32 {
            let s = mData.assumingMemoryBound(to: Float32.self)
            for j in 0..<min(bytes / 4, 1024) { let v = abs(s[j]); if !v.isNaN && !v.isInfinite && v <= 1.0 && v > maxPeak { maxPeak = v } }
        } else if !isFloat && bits == 16 {
            let s = mData.assumingMemoryBound(to: Int16.self)
            for j in 0..<min(bytes / 2, 1024) { let v = Float(abs(Int32(s[j]))) / 32768.0; if v > maxPeak { maxPeak = v } }
        } else if !isFloat && bits == 24 {
            let b = mData.assumingMemoryBound(to: UInt8.self)
            for j in 0..<min(bytes / 3, 1024) {
                let raw = (Int32(Int8(bitPattern: b[j*3+2])) << 16) | (Int32(b[j*3+1]) << 8) | Int32(b[j*3])
                let v = Float(abs(raw)) / 8388608.0; if v > maxPeak { maxPeak = v }
            }
        } else {
            let s = mData.assumingMemoryBound(to: Int32.self)
            for j in 0..<min(bytes / 4, 1024) { let v = Float(abs(Int64(s[j]))) / 2147483648.0; if v > maxPeak { maxPeak = v } }
        }
    }
    let db = maxPeak > 0.00001 ? 20.0 * log10f(maxPeak) : -120.0
    let norm = db > -46.0 ? powf(max(0.0, min(1.0, (db + 46.0) / 46.0)), 1.35) : 0.0
    manager.sharedLevelContainer.value = norm
    if !manager.sharedLevelContainer.shouldThrottle() {
    }
    return noErr
}

struct AudioDevice: Identifiable, Hashable {
    var uid: String { "\(id)_\(dataSourceID ?? 0)" }
    let id: AudioObjectID
    let dataSourceID: UInt32?
    let name: String
    let isInput: Bool
    let isOutput: Bool
    let transportType: String
}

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
    @Published var isMicPermissionDenied = false
    @Published var isInputTabActive: Bool = false { didSet { sharedLevelContainer.isInputActive = isInputTabActive } }
    
    private var captureTask: Task<Void, Never>?
    nonisolated let sharedLevelContainer = AtomicLevelContainer()
    private var activeIOProcID: AudioDeviceIOProcID?
    private var monitoredDeviceID: AudioObjectID = 0
    private var captureSession: AVCaptureSession?
    private var captureDelegate: AudioSampleDelegate?
    private var loopbackEngine: AVAudioEngine?
    private var meterEngine: AVAudioEngine?
    
    private var observedOutputDeviceID: AudioObjectID = 0
    private var observedInputDeviceID: AudioObjectID = 0
    private var outputDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var inputDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var systemAudioListenerBlock: AudioObjectPropertyListenerBlock?

    @Published var selectedOutputDeviceID: AudioObjectID = 0 {
        didSet {
            if observedOutputDeviceID != selectedOutputDeviceID {
                installDevicePropertyListeners(for: selectedOutputDeviceID, isInput: false)
            }
            guard !isUpdatingFromSystem else { return }
            if selectedOutputDeviceID != 0 && selectedOutputDeviceID != getActiveDeviceID(isInput: false) { setActiveDevice(selectedOutputDeviceID, isInput: false) }
            updateVolumeFromSystem(isInput: false); refreshExtendedAudioControls()
        }
    }
    
    @Published var selectedInputDeviceID: AudioObjectID = 0 {
        didSet {
            if observedInputDeviceID != selectedInputDeviceID {
                installDevicePropertyListeners(for: selectedInputDeviceID, isInput: true)
            }
            guard !isUpdatingFromSystem else { return }
            if selectedInputDeviceID != 0 && selectedInputDeviceID != getActiveDeviceID(isInput: true) { setActiveDevice(selectedInputDeviceID, isInput: true) }
            updateVolumeFromSystem(isInput: true); refreshExtendedAudioControls()
            Task { startAudioCapture(for: selectedInputDeviceID) }
        }
    }
    
    @Published var outputVolume: Float = 0.0 {
        didSet {
            guard !isUpdatingFromSystem, selectedOutputDeviceID != 0 else { return }
            if abs(outputVolume - getVolume(for: selectedOutputDeviceID, isInput: false)) > 0.001 { setVolume(outputVolume, for: selectedOutputDeviceID, isInput: false) }
        }
    }
    
    @Published var inputVolume: Float = 0.0 {
        didSet {
            guard !isUpdatingFromSystem, selectedInputDeviceID != 0 else { return }
            if abs(inputVolume - getVolume(for: selectedInputDeviceID, isInput: true)) > 0.001 { setVolume(inputVolume, for: selectedInputDeviceID, isInput: true) }
        }
    }
    
    init() {
        updateDevices()
        isUpdatingFromSystem = true
        let defOut = getActiveDeviceID(isInput: false) ?? 0
        selectedOutputDeviceID = defOut != 0 ? defOut : (outputDevices.first?.id ?? 0)
        let defIn = getActiveDeviceID(isInput: true) ?? 0
        selectedInputDeviceID = defIn != 0 ? defIn : (inputDevices.first?.id ?? 0)
        isUpdatingFromSystem = false
        installDevicePropertyListeners(for: selectedOutputDeviceID, isInput: false)
        installDevicePropertyListeners(for: selectedInputDeviceID, isInput: true)
        installSystemAudioListeners()
        updateVolumeFromSystem(isInput: false); updateVolumeFromSystem(isInput: true); refreshExtendedAudioControls()
        NotificationCenter.default.addObserver(forName: NSNotification.Name("com.apple.audio.SystemAudioSettingsDidChangeNotification"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.updateDevices(); self?.updateActiveDeviceFromSystem() }
        }
    }

    private func installSystemAudioListeners() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.updateDevices()
                self.updateActiveDeviceFromSystem()
            }
        }
        systemAudioListenerBlock = block
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice,
            kAudioHardwarePropertyDevices
        ]
        for sel in selectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: sel,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, DispatchQueue.main, block)
        }
    }

    private func removeDevicePropertyListeners(for deviceID: AudioObjectID, isInput: Bool, block: AudioObjectPropertyListenerBlock?) {
        guard deviceID != 0, let block else { return }
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        let selectors: [AudioObjectPropertySelector] = [
            AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainVolume),
            kAudioDevicePropertyVolumeScalar,
            kAudioDevicePropertyMute,
            kAudioDevicePropertyDataSource
        ]
        let elements: [AudioObjectPropertyElement] = [kAudioObjectPropertyElementMain, 1, 2]
        for sel in selectors {
            for el in elements {
                var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: el)
                if AudioObjectHasProperty(deviceID, &addr) {
                    AudioObjectRemovePropertyListenerBlock(deviceID, &addr, DispatchQueue.main, block)
                }
            }
        }
    }

    private func installDevicePropertyListeners(for deviceID: AudioObjectID, isInput: Bool) {
        if isInput {
            removeDevicePropertyListeners(for: observedInputDeviceID, isInput: true, block: inputDeviceListenerBlock)
            observedInputDeviceID = deviceID
        } else {
            removeDevicePropertyListeners(for: observedOutputDeviceID, isInput: false, block: outputDeviceListenerBlock)
            observedOutputDeviceID = deviceID
        }
        guard deviceID != 0 else { return }

        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.updateVolumeFromSystem(isInput: isInput)
                self.refreshExtendedAudioControls()
            }
        }
        if isInput { inputDeviceListenerBlock = block } else { outputDeviceListenerBlock = block }

        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        let selectors: [AudioObjectPropertySelector] = [
            AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainVolume),
            kAudioDevicePropertyVolumeScalar,
            kAudioDevicePropertyMute,
            kAudioDevicePropertyDataSource
        ]
        let elements: [AudioObjectPropertyElement] = [kAudioObjectPropertyElementMain, 1, 2]
        for sel in selectors {
            for el in elements {
                var addr = AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: el)
                if AudioObjectHasProperty(deviceID, &addr) {
                    AudioObjectAddPropertyListenerBlock(deviceID, &addr, DispatchQueue.main, block)
                }
            }
        }
    }
    
    deinit {
        captureTask?.cancel()
        if let procID = activeIOProcID, monitoredDeviceID != 0 {
            AudioDeviceStop(monitoredDeviceID, procID); AudioDeviceDestroyIOProcID(monitoredDeviceID, procID)
        }
    }
    
    private func startAudioCapture(for deviceID: AudioObjectID) {
        stopAudioCapture()
        guard deviceID != 0 else { return }
        captureTask = Task {
            let st = AVCaptureDevice.authorizationStatus(for: .audio)
            if st == .notDetermined { _ = await AVCaptureDevice.requestAccess(for: .audio) }
            let finalSt = AVCaptureDevice.authorizationStatus(for: .audio)
            await MainActor.run { self.isMicPermissionDenied = (finalSt == .denied || finalSt == .restricted) }
            guard !Task.isCancelled, self.isInputTabActive else { return }
            monitoredDeviceID = deviceID; sharedLevelContainer.value = 0.0
            let info = Unmanaged.passUnretained(self).toOpaque()
            var procID: AudioDeviceIOProcID?
            _ = AudioDeviceCreateIOProcID(deviceID, audioDeviceIOCallback, info, &procID)
            activeIOProcID = procID
            if let validProcID = procID {
                AudioDeviceStart(deviceID, validProcID)
                startUIUpdateTask()
            }
        }
    }
    
    nonisolated private static func makeTapBlock(container: AtomicLevelContainer) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            guard container.isInputActive, let chData = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength)
            let chCount = Int(buffer.format.channelCount)
            var peak: Float = 0.0
            for ch in 0..<chCount {
                let ptr = chData[ch]
                for i in 0..<frames {
                    let v = abs(ptr[i])
                    if !v.isNaN && !v.isInfinite && v > peak { peak = v }
                }
            }
            if peak > 0.00001 {
                let db = 20.0 * log10f(peak)
                let norm = db > -46.0 ? powf(max(0.0, min(1.0, (db + 46.0) / 46.0)), 1.35) : 0.0
                if norm > 0.001 { container.value = norm }
            }
        }
    }
    
    private func startEngineMeter() {
        meterEngine?.inputNode.removeTap(onBus: 0)
        meterEngine?.stop()
        meterEngine = nil
        
        let eng = AVAudioEngine()
        let inp = eng.inputNode
        let fmt = inp.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
            return
        }
        inp.installTap(onBus: 0, bufferSize: 1024, format: fmt, block: Self.makeTapBlock(container: sharedLevelContainer))
        do {
            try eng.start()
            meterEngine = eng
        } catch {
            inp.removeTap(onBus: 0)
        }
    }
    
    private func startAVCaptureMeter(for deviceID: AudioObjectID) -> Bool {
        let avDevice = getDeviceUID(deviceID).flatMap { AVCaptureDevice(uniqueID: $0) } ?? AVCaptureDevice.default(for: .audio)
        guard let dev = avDevice, let input = try? AVCaptureDeviceInput(device: dev) else { return false }
        let session = AVCaptureSession()
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        let output = AVCaptureAudioDataOutput()
        let delegate = AudioSampleDelegate(container: sharedLevelContainer)
        output.setSampleBufferDelegate(delegate, queue: DispatchQueue(label: "com.aboutthismac.audiometer", qos: .userInteractive))
        guard session.canAddOutput(output) else { return false }
        session.addOutput(output)
        captureSession = session; captureDelegate = delegate
        session.startRunning()
        return true
    }
    
    private func startUIUpdateTask() {
        captureTask?.cancel()
        captureTask = Task { @MainActor in
            while !Task.isCancelled {
                let raw = self.sharedLevelContainer.value
                self.inputLevel = raw >= self.inputLevel ? raw : (self.inputLevel * 0.65 + raw * 0.35)
                if self.inputLevel < 0.01 { self.inputLevel = 0.0 }
                try? await Task.sleep(nanoseconds: 33_333_333)
            }
        }
    }
    
    private func stopAudioCapture() {
        captureTask?.cancel(); captureTask = nil
        meterEngine?.inputNode.removeTap(onBus: 0); meterEngine?.stop(); meterEngine = nil
        captureSession?.stopRunning(); captureSession = nil; captureDelegate = nil
        if let procID = activeIOProcID, monitoredDeviceID != 0 {
            AudioDeviceStop(monitoredDeviceID, procID); AudioDeviceDestroyIOProcID(monitoredDeviceID, procID)
        }
        activeIOProcID = nil; monitoredDeviceID = 0; inputLevel = 0.0; sharedLevelContainer.value = 0.0
    }
    
    func activateInputTab() { isInputTabActive = true; if selectedInputDeviceID != 0 { startAudioCapture(for: selectedInputDeviceID) } }
    func deactivateInputTab() { stopMicLoopback(); isInputTabActive = false; stopAudioCapture() }
    
    
    func selectDevice(_ device: AudioDevice) {
        if let dsID = device.dataSourceID {
            setDataSource(dsID, for: device.id, isInput: device.isInput)
        }
        if device.isInput {
            selectedInputDeviceID = device.id
            activateInputTab()
        } else {
            selectedOutputDeviceID = device.id
        }
    }
    
    func activeDataSourceID(for id: AudioObjectID, isInput: Bool) -> UInt32? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource, mScope: isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var ds: UInt32 = 0; var sz = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &sz, &ds) == noErr ? ds : nil
    }
    
    private func setDataSource(_ dsID: UInt32, for id: AudioObjectID, isInput: Bool) {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSource, mScope: isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var val = dsID
        AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &val)
    }
    
    private func getDataSources(_ id: AudioObjectID, isInput: Bool) -> [(id: UInt32, name: String)] {
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSources, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var sz: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &sz) == noErr, sz >= 4 else { return [] }
        var dsIDs = [UInt32](repeating: 0, count: Int(sz) / 4)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &sz, &dsIDs) == noErr else { return [] }
        var nameAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDataSourceNameForIDCFString, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        return dsIDs.compactMap { ds in
            var copy = ds; var cfName: Unmanaged<CFString>?
            let st = withUnsafeMutablePointer(to: &copy) { inP in
                withUnsafeMutablePointer(to: &cfName) { outP in
                    var tr = AudioValueTranslation(mInputData: inP, mInputDataSize: 4, mOutputData: outP, mOutputDataSize: UInt32(MemoryLayout<Unmanaged<CFString>?>.size))
                    var trSz = UInt32(MemoryLayout<AudioValueTranslation>.size)
                    return AudioObjectGetPropertyData(id, &nameAddr, 0, nil, &trSz, &tr)
                }
            }
            guard st == noErr, let str = cfName?.takeRetainedValue() as String? else { return nil }
            return (ds, str)
        }
    }
    
    func updateDevices() {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr, size > 0 else { return }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return }
        var outs: [AudioDevice] = []; var ins: [AudioDevice] = []
        for id in ids {
            let baseName = getDeviceName(id); let tr = getDeviceTransportType(id)
            if hasStreams(id, isInput: false) {
                let srcs = getDataSources(id, isInput: false)
                if srcs.count > 1 {
                    for s in srcs { outs.append(AudioDevice(id: id, dataSourceID: s.id, name: "\(baseName): \(s.name)", isInput: false, isOutput: true, transportType: tr)) }
                } else {
                    outs.append(AudioDevice(id: id, dataSourceID: srcs.first?.id, name: baseName, isInput: false, isOutput: true, transportType: tr))
                }
            }
            if hasStreams(id, isInput: true) {
                let srcs = getDataSources(id, isInput: true)
                if srcs.count > 1 {
                    for s in srcs { ins.append(AudioDevice(id: id, dataSourceID: s.id, name: "\(baseName): \(s.name)", isInput: true, isOutput: false, transportType: tr)) }
                } else {
                    ins.append(AudioDevice(id: id, dataSourceID: srcs.first?.id, name: baseName, isInput: true, isOutput: false, transportType: tr))
                }
            }
        }
        func disambiguate(_ list: [AudioDevice]) -> [AudioDevice] {
            var counts: [String: Int] = [:]
            for d in list { counts[d.name, default: 0] += 1 }
            var seen: [String: Int] = [:]
            return list.map { d in
                guard (counts[d.name] ?? 0) > 1 else { return d }
                let idx = (seen[d.name] ?? 0) + 1
                seen[d.name] = idx
                return AudioDevice(id: d.id, dataSourceID: d.dataSourceID, name: "\(d.name) #\(idx)", isInput: d.isInput, isOutput: d.isOutput, transportType: d.transportType)
            }
        }
        outputDevices = disambiguate(outs); inputDevices = disambiguate(ins)
    }
    
    func updateActiveDeviceFromSystem() {
        isUpdatingFromSystem = true
        if let outID = getActiveDeviceID(isInput: false), selectedOutputDeviceID != outID { selectedOutputDeviceID = outID }
        if let inID = getActiveDeviceID(isInput: true), selectedInputDeviceID != inID { selectedInputDeviceID = inID }
        isUpdatingFromSystem = false
        updateVolumeFromSystem(isInput: false); updateVolumeFromSystem(isInput: true); refreshExtendedAudioControls()
    }
    
    func updateVolumeFromSystem(isInput: Bool) {
        let id = isInput ? selectedInputDeviceID : selectedOutputDeviceID; guard id != 0 else { return }
        let v = getVolume(for: id, isInput: isInput); isUpdatingFromSystem = true
        if isInput { inputVolume = v } else { outputVolume = v }
        isUpdatingFromSystem = false
    }
    
    func refreshExtendedAudioControls() {
        if selectedOutputDeviceID != 0 {
            outputMuted = getMute(selectedOutputDeviceID, isInput: false)
            let b = getBalance(selectedOutputDeviceID); hasBalanceControl = (b != nil); outputBalance = b ?? 0.5
        }
        if selectedInputDeviceID != 0 { inputMuted = getMute(selectedInputDeviceID, isInput: true) }
        let id = selectedOutputDeviceID != 0 ? selectedOutputDeviceID : selectedInputDeviceID
        if id != 0 { currentSampleRate = getSampleRate(id); availableSampleRates = getAvailableSampleRates(id) }
    }
    
    func refreshSampleRates(isInput: Bool) {
        let id = isInput ? selectedInputDeviceID : selectedOutputDeviceID; guard id != 0 else { return }
        currentSampleRate = getSampleRate(id); availableSampleRates = getAvailableSampleRates(id)
    }
    
    func toggleMute(isInput: Bool) {
        let id = isInput ? selectedInputDeviceID : selectedOutputDeviceID; guard id != 0 else { return }
        let next = !(isInput ? inputMuted : outputMuted)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var val: UInt32 = next ? 1 : 0
        AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &val)
        if isInput { inputMuted = next } else { outputMuted = next }
    }
    
    func setOutputBalance(_ value: Float) {
        let c = min(max(value, 0.0), 1.0); outputBalance = c; guard selectedOutputDeviceID != 0 else { return }
        var addr = AudioObjectPropertyAddress(mSelector: AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainBalance), mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var val = c; AudioObjectSetPropertyData(selectedOutputDeviceID, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &val)
    }
    
    func setSampleRate(_ rate: Double, isInput: Bool) {
        let id = isInput ? selectedInputDeviceID : selectedOutputDeviceID; guard id != 0 else { return }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var val = Float64(rate)
        if AudioObjectSetPropertyData(id, &addr, 0, nil, UInt32(MemoryLayout<Float64>.size), &val) == noErr { currentSampleRate = rate }
    }
    
    func toggleMicLoopback() { if isLoopbackActive { stopMicLoopback() } else { startMicLoopback() } }
    private func startMicLoopback() {
        stopMicLoopback(); let eng = AVAudioEngine(); let inp = eng.inputNode; let fmt = inp.outputFormat(forBus: 0)
        guard fmt.sampleRate > 0, fmt.channelCount > 0 else { return }
        eng.connect(inp, to: eng.mainMixerNode, format: fmt); eng.mainMixerNode.outputVolume = 0.85
        if (try? eng.start()) != nil { loopbackEngine = eng; isLoopbackActive = true }
    }
    func stopMicLoopback() { loopbackEngine?.stop(); loopbackEngine = nil; isLoopbackActive = false }
    
    private func getDeviceUID(_ id: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?; var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        return AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &uid) == noErr ? (uid?.takeRetainedValue() as String?) : nil
    }
    
    private func getVolume(for id: AudioObjectID, isInput: Bool) -> Float {
        let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
        var vol: Float32 = 0.0
        var size = UInt32(MemoryLayout<Float32>.size)

        var virtualAddr = AudioObjectPropertyAddress(
mSelector: AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainVolume),
mScope: scope,
mElement: kAudioObjectPropertyElementMain
)
if AudioObjectHasProperty(id, &virtualAddr),
AudioObjectGetPropertyData(id, &virtualAddr, 0, nil, &size, &vol) == noErr {
return min(max(vol, 0.0), 1.0)
}
for element: AudioObjectPropertyElement in [kAudioObjectPropertyElementMain, 1, 2] {
var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: scope, mElement: element)
if AudioObjectHasProperty(id, &addr),
AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &vol) == noErr {
return min(max(vol, 0.0), 1.0)
}
}
return 0.0
}
private func setVolume(_ value: Float, for id: AudioObjectID, isInput: Bool) {
let scope = isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
var vol = Float32(min(max(value, 0.0), 1.0))
let size = UInt32(MemoryLayout<Float32>.size)
var virtualAddr = AudioObjectPropertyAddress(
mSelector: AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainVolume),
mScope: scope,
mElement: kAudioObjectPropertyElementMain
)
var writable: DarwinBoolean = false
if AudioObjectHasProperty(id, &virtualAddr),
AudioObjectIsPropertySettable(id, &virtualAddr, &writable) == noErr,
writable.boolValue {
AudioObjectSetPropertyData(id, &virtualAddr, 0, nil, size, &vol)
return
}
var mainAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: scope, mElement: kAudioObjectPropertyElementMain)
if AudioObjectIsPropertySettable(id, &mainAddr, &writable) == noErr && writable.boolValue {
AudioObjectSetPropertyData(id, &mainAddr, 0, nil, size, &vol)
} else {
for ch: AudioObjectPropertyElement in [1, 2] {
var chAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: scope, mElement: ch)
if AudioObjectIsPropertySettable(id, &chAddr, &writable) == noErr && writable.boolValue {
AudioObjectSetPropertyData(id, &chAddr, 0, nil, size, &vol)
}
}
}
}
    
    private func getDeviceName(_ id: AudioObjectID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceNameCFString, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?; var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let rawName = (AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name) == noErr ? name?.takeRetainedValue() as String? : nil) ?? "Unknown Device"

        if rawName.lowercased().contains("unknown usb audio") {
            var modelAddr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyModelUID, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var modelCF: Unmanaged<CFString>?
            var modelSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            let modelUID = (AudioObjectGetPropertyData(id, &modelAddr, 0, nil, &modelSize, &modelCF) == noErr ? modelCF?.takeRetainedValue() as String? : nil) ?? ""

            if modelUID.contains("VendorID_1133") || modelUID.lowercased().contains("046d") {
                if modelUID.contains("ProductID_2085") || modelUID.contains("0825") { return "Logitech Webcam C270" }
                if modelUID.contains("ProductID_2086") || modelUID.contains("0826") { return "Logitech HD Webcam C525" }
                if modelUID.contains("ProductID_2075") || modelUID.contains("081b") { return "Logitech Webcam C310" }
                if modelUID.contains("ProductID_2093") || modelUID.contains("ProductID_2194") || modelUID.contains("082d") || modelUID.contains("0892") {
                    return "Logitech HD Pro Webcam C920"
                }
                if modelUID.contains("ProductID_2140") || modelUID.contains("085c") { return "Logitech C922 Pro Stream Webcam" }
                if modelUID.contains("ProductID_2142") || modelUID.contains("085e") { return "Logitech BRIO 4K" }
                return "Logitech USB Webcam"
            }

            if let ioName = resolveConnectedUSBWebcamName() {
                return ioName
            }
        }
        let cleanedName = rawName.replacingOccurrences(
            of: "\\s*\\(0x[0-9a-fA-F]+\\)",
            with: "",
            options: .regularExpression
        ).trimmingCharacters(in: .whitespaces)
        return cleanedName.isEmpty ? rawName : cleanedName
    }

    private func resolveConnectedUSBWebcamName() -> String? {
        guard let matching = IOServiceMatching("IOUSBHostDevice") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }
            if let vidNum = IORegistryEntryCreateCFProperty(service, "idVendor" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber,
               let pidNum = IORegistryEntryCreateCFProperty(service, "idProduct" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                let vid = vidNum.intValue
                let pid = pidNum.intValue
                if vid == 0x046D && (pid & 0xFF00) == 0x0800 {
                    switch pid {
                    case 0x0825: return "Logitech Webcam C270"
                    case 0x0826: return "Logitech HD Webcam C525"
                    case 0x081B: return "Logitech Webcam C310"
                    case 0x082D, 0x0892: return "Logitech HD Pro Webcam C920"
                    case 0x085C: return "Logitech C922 Pro Stream Webcam"
                    case 0x085E: return "Logitech BRIO 4K"
                    default: return "Logitech Webcam (\(String(format: "%04X", pid)))"
                    }
                }
            }
        }
        return nil
    }
    
    private func getDeviceTransportType(_ id: AudioObjectID) -> String {
        let devNameLower = getDeviceName(id).lowercased()
        if devNameLower.contains("realtek") || devNameLower.contains("alc1") || devNameLower.contains("alc2") || devNameLower.contains("alc8") {
            return "Встроенный"
        }
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var tr: UInt32 = 0; var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &tr) == noErr else { return "USB" }
        switch tr { case kAudioDeviceTransportTypeBuiltIn: return "Встроенный"; case kAudioDeviceTransportTypeUSB: return "USB"; case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"; case kAudioDeviceTransportTypeHDMI: return "HDMI"; case kAudioDeviceTransportTypeAirPlay: return "AirPlay"; default: return "USB" }
    }
    
    private func hasStreams(_ id: AudioObjectID, isInput: Bool) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: isInput ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0; return AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr && size > 0
    }
    
    private func getActiveDeviceID(isInput: Bool) -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(); var size = UInt32(MemoryLayout<AudioObjectID>.size)
        return AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr ? id : nil
    }
    
    private func setActiveDevice(_ id: AudioObjectID, isInput: Bool) {
        var addr = AudioObjectPropertyAddress(mSelector: isInput ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var dev = id; AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &dev)
    }
    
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
        var sz: UInt32 = 0; guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &sz) == noErr, sz > 0 else { return [] }
        var ranges = [AudioValueRange](repeating: AudioValueRange(), count: Int(sz) / MemoryLayout<AudioValueRange>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &sz, &ranges) == noErr else { return [] }
        let std: [Double] = [44100, 48000, 88200, 96000, 176400, 192000]; var res: Set<Double> = []
        for r in ranges { if r.mMinimum == r.mMaximum { res.insert(r.mMinimum) } else { for s in std where s >= r.mMinimum && s <= r.mMaximum { res.insert(s) } } }
        return res.sorted()
    }
}

private final class AudioSampleDelegate: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    let container: AtomicLevelContainer
    init(container: AtomicLevelContainer) { self.container = container }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard container.isInputActive else { return }
        var maxLinear: Float = 0.0
        var bestDB: Float = -120.0
        for ch in connection.audioChannels {
            let db = ch.averagePowerLevel.isFinite ? ch.averagePowerLevel : ch.peakHoldLevel
            if db.isFinite && db > bestDB { bestDB = db }
        }
        if bestDB > -46.0 {
            let norm = max(0.0, min(1.0, (bestDB + 46.0) / 46.0))
            maxLinear = powf(norm, 1.35)
        }
        if maxLinear > 0.001 { container.value = maxLinear }
    }
}
