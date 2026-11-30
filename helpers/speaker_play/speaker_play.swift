// speaker_play — play a file on the built-in MacBook speakers, whatever the default output is.
//   speaker_play --probe                       exit 0 if the speakers device exists
//   speaker_play <file> <gain 0-1> <devvol 0-1> pin device volume, play, restore on exit/TERM
import AVFoundation
import CoreAudio

func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func str(_ id: AudioDeviceID, _ sel: AudioObjectPropertySelector) -> String {
    var a = addr(sel)
    var s: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &s) == noErr, let v = s else { return "" }
    return v.takeRetainedValue() as String
}

func speakers() -> AudioDeviceID? {
    var a = addr(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    let sys = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr else { return nil }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return nil }
    return ids.first {
        str($0, kAudioDevicePropertyDeviceUID) == "BuiltInSpeakerDevice" || str($0, kAudioObjectPropertyName) == "MacBook Pro Speakers"
    }
}

func get<T>(_ dev: AudioDeviceID, _ sel: AudioObjectPropertySelector, _ initial: T) -> T? {
    var a = addr(sel, kAudioDevicePropertyScopeOutput)
    var v = initial
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr ? v : nil
}

func set<T>(_ dev: AudioDeviceID, _ sel: AudioObjectPropertySelector, _ value: T) {
    var a = addr(sel, kAudioDevicePropertyScopeOutput)
    var v = value
    AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<T>.size), &v)
}

let args = CommandLine.arguments
guard let dev = speakers() else { exit(1) }
if args.count == 2, args[1] == "--probe" { exit(0) }
guard args.count == 4, let gain = Float(args[2]), let devVol = Float32(args[3]) else {
    FileHandle.standardError.write("usage: speaker_play <file> <gain 0-1> <devvol 0-1> | --probe\n".data(using: .utf8)!)
    exit(2)
}

let volSel = kAudioHardwareServiceDeviceProperty_VirtualMainVolume
let savedVol: Float32? = get(dev, volSel, Float32(0))
let savedMute: UInt32? = get(dev, kAudioDevicePropertyMute, UInt32(0))

func restore() {
    if let v = savedVol { set(dev, volSel, v) }
    if let m = savedMute { set(dev, kAudioDevicePropertyMute, m) }
}

// SIGTERM/SIGINT (alarm-stop, silence) must restore the device before exiting.
var sources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { restore(); exit(0) }
    src.resume()
    sources.append(src)
}

do {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: args[1]))
    let engine = AVAudioEngine()
    let player = AVAudioPlayerNode()
    engine.attach(player)
    var d = dev
    guard AudioUnitSetProperty(engine.outputNode.audioUnit!, kAudioOutputUnitProperty_CurrentDevice,
                               kAudioUnitScope_Global, 0, &d, UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr else { exit(1) }
    engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
    engine.mainMixerNode.outputVolume = gain
    set(dev, volSel, devVol)
    set(dev, kAudioDevicePropertyMute, UInt32(0))
    try engine.start()
    player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { _ in
        DispatchQueue.main.async { restore(); exit(0) }
    }
    player.play()
    dispatchMain()
} catch {
    restore()
    exit(1)
}
