import AppKit
import AudioToolbox
import CoreAudio
import IOBluetooth
import IOKit
import IOKit.ps

// MARK: - Sound

struct AudioDevice: Identifiable, Equatable {
    let id: AudioObjectID
    let name: String
    let hasOutput: Bool
    let hasInput: Bool
    let isBluetooth: Bool
}

final class SoundService {
    var onChange: (() -> Void)?
    private let system = AudioObjectID(kAudioObjectSystemObject)
    private var watchedDevice: AudioObjectID = 0
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        DispatchQueue.main.async {
            self?.watchDefaultDevice()
            self?.onChange?()
        }
    }

    private func address(_ selector: AudioObjectPropertySelector,
                         _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    func start() {
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice,
                         kAudioHardwarePropertyDevices] {
            var addr = address(selector)
            AudioObjectAddPropertyListenerBlock(system, &addr, .main, listener)
        }
        watchDefaultDevice()
    }

    private func watchDefaultDevice() {
        let device = defaultDevice(output: true)
        guard device != watchedDevice else { return }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var addr = address(selector, kAudioDevicePropertyScopeOutput)
            if watchedDevice != 0 { AudioObjectRemovePropertyListenerBlock(watchedDevice, &addr, .main, listener) }
            if device != 0 { AudioObjectAddPropertyListenerBlock(device, &addr, .main, listener) }
        }
        watchedDevice = device
    }

    var devices: [AudioDevice] {
        var addr = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.map { id in
            AudioDevice(id: id, name: name(of: id), hasOutput: streamCount(id, kAudioObjectPropertyScopeOutput) > 0,
                        hasInput: streamCount(id, kAudioObjectPropertyScopeInput) > 0,
                        isBluetooth: transport(id) == kAudioDeviceTransportTypeBluetooth
                            || transport(id) == kAudioDeviceTransportTypeBluetoothLE)
        }
    }

    private func name(of id: AudioObjectID) -> String {
        var addr = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = withUnsafeMutablePointer(to: &name) { AudioObjectGetPropertyData(id, &addr, 0, nil, &size, $0) }
        guard status == noErr, let value = name?.takeRetainedValue() else { return "Device \(id)" }
        return value as String
    }

    private func streamCount(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
        var addr = address(kAudioDevicePropertyStreams, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr else { return 0 }
        return Int(size) / MemoryLayout<AudioStreamID>.size
    }

    private func transport(_ id: AudioObjectID) -> UInt32 {
        var addr = address(kAudioDevicePropertyTransportType)
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &value)
        return value
    }

    func defaultDevice(output: Bool) -> AudioObjectID {
        var addr = address(output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice)
        var id: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &id)
        return id
    }

    func setDefaultDevice(_ id: AudioObjectID, output: Bool) {
        var addr = address(output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice)
        var value = id
        AudioObjectSetPropertyData(system, &addr, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value)
        if output {
            var sys = address(kAudioHardwarePropertyDefaultSystemOutputDevice)
            AudioObjectSetPropertyData(system, &sys, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &value)
        }
    }

    var volume: Float {
        get {
            var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            let status = AudioObjectGetPropertyData(defaultDevice(output: true), &addr, 0, nil, &size, &value)
            return status == noErr ? value : 0
        }
        set {
            var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
            var value = Float32(min(max(newValue, 0), 1))
            AudioObjectSetPropertyData(defaultDevice(output: true), &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        }
    }

    var isMuted: Bool {
        get {
            var addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(defaultDevice(output: true), &addr, 0, nil, &size, &value)
            return value != 0
        }
        set {
            var addr = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
            var value: UInt32 = newValue ? 1 : 0
            AudioObjectSetPropertyData(defaultDevice(output: true), &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
        }
    }
}

// MARK: - Battery

struct BatteryInfo: Equatable {
    var present = false
    var percent = 0
    var charging = false
    var pluggedIn = false
    var minutesRemaining: Int?
    var cycleCount: Int?
    var healthPercent: Int?
}

final class BatteryService {
    private(set) var info = BatteryInfo()
    private var timer: Timer?
    var onChange: (() -> Void)?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    func poll() {
        let fresh = Self.read()
        guard fresh != info else { return }
        info = fresh
        onChange?()
    }

    static func read() -> BatteryInfo {
        var info = BatteryInfo()
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return info }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  desc[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            info.present = true
            let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            info.percent = max > 0 ? Int((Double(current) / Double(max) * 100).rounded()) : current
            info.charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            info.pluggedIn = desc[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            if let minutes = desc[kIOPSTimeToEmptyKey] as? Int, minutes > 0, !info.pluggedIn { info.minutesRemaining = minutes }
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if service != 0 {
            defer { IOObjectRelease(service) }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                info.cycleCount = dict["CycleCount"] as? Int
                let design = dict["DesignCapacity"] as? Int ?? 0
                let rawMax = dict["AppleRawMaxCapacity"] as? Int ?? dict["NominalChargeCapacity"] as? Int ?? 0
                if design > 0, rawMax > 0 { info.healthPercent = min(100, Int(Double(rawMax) / Double(design) * 100)) }
            }
        }
        return info
    }
}

// MARK: - Devices

struct ConnectedDevice: Identifiable, Equatable {
    enum Kind { case bluetooth, accessory, volume }
    let id: String
    let name: String
    let kind: Kind
    var battery: String?
    var url: URL?
}

final class DevicesService {
    var onChange: (() -> Void)?
    private var tokens: [NSObjectProtocol] = []
    private var profilerBatteries: [String: String] = [:]
    private var profilerFetchedAt = Date.distantPast

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            tokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.onChange?()
            })
        }
    }

    var volumes: [ConnectedDevice] {
        let keys: [URLResourceKey] = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey,
                                      .volumeLocalizedNameKey, .volumeIsRootFileSystemKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys,
                                                         options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.volumeIsRootFileSystem != true,
                  url.path.hasPrefix("/Volumes/"),
                  v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false
            else { return nil }
            return ConnectedDevice(id: url.path, name: v.volumeLocalizedName ?? url.lastPathComponent,
                                   kind: .volume, url: url)
        }
    }

    var bluetooth: [ConnectedDevice] {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return paired.filter { $0.isConnected() }.map { d in
            let name = d.name ?? d.addressString ?? "Bluetooth device"
            return ConnectedDevice(id: d.addressString ?? name, name: name, kind: .bluetooth,
                                   battery: hidBatteries[name] ?? profilerBatteries[name])
        }
    }

    /// Keyboards, mice and trackpads that report charge, wired or wireless.
    var hidBatteries: [String: String] {
        var result: [String: String] = [:]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"),
                                           &iterator) == KERN_SUCCESS else { return result }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let product = IORegistryEntryCreateCFProperty(service, "Product" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            let percent = IORegistryEntryCreateCFProperty(service, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int
            if let product, let percent { result[product] = "\(percent)%" }
        }
        return result
    }

    /// Wired accessories reporting charge that are not Bluetooth-connected.
    var accessories: [ConnectedDevice] {
        let btNames = Set(bluetooth.map(\.name))
        return hidBatteries.filter { !btNames.contains($0.key) }.sorted { $0.key < $1.key }.map {
            ConnectedDevice(id: "hid:\($0.key)", name: $0.key, kind: .accessory, battery: $0.value)
        }
    }

    /// AirPods-style charge comes only from system_profiler; refreshed at most once a minute.
    func refreshProfilerBatteries() {
        guard Date().timeIntervalSince(profilerFetchedAt) > 60 else { return }
        profilerFetchedAt = Date()
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            let pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            p.arguments = ["SPBluetoothDataType", "-json"]
            p.standardOutput = pipe
            p.standardError = Pipe()
            guard (try? p.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let result = Self.parseProfiler(data)
            DispatchQueue.main.async {
                if result != self.profilerBatteries {
                    self.profilerBatteries = result
                    self.onChange?()
                }
            }
        }
    }

    static func parseProfiler(_ data: Data) -> [String: String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = json["SPBluetoothDataType"] as? [[String: Any]] else { return [:] }
        var result: [String: String] = [:]
        for section in sections {
            for entry in section["device_connected"] as? [[String: Any]] ?? [] {
                for (name, value) in entry {
                    guard let props = value as? [String: Any] else { continue }
                    let parts = [("L", "device_batteryLevelLeft"), ("R", "device_batteryLevelRight"),
                                 ("Case", "device_batteryLevelCase"), ("", "device_batteryLevelMain")]
                        .compactMap { label, key in
                            (props[key] as? String).map { label.isEmpty ? $0 : "\(label) \($0)" }
                        }
                    if !parts.isEmpty { result[name] = parts.joined(separator: "  ") }
                }
            }
        }
        return result
    }

    func eject(_ device: ConnectedDevice) {
        guard let url = device.url else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            } catch {
                DispatchQueue.main.async {
                    let alert = NSAlert(error: error)
                    alert.messageText = "Couldn't eject \(device.name)"
                    NSApp.activate()
                    alert.runModal()
                }
            }
        }
    }

    var count: Int { volumes.count + bluetooth.count }
}
