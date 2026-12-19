import AppKit
import IOKit

final class TrackpadPinchMonitor {
    var onPinch: (() -> Void)?
    var onListeningChanged: ((Bool) -> Void)?
    private(set) var isListening = false { didSet { if isListening != oldValue { onListeningChanged?(isListening) } } }

    private struct Device {
        let reference: AnyObject, session: UUID
        var pointer: UnsafeRawPointer { UnsafeRawPointer(Unmanaged.passUnretained(reference).toOpaque()) }
    }

    private lazy var api = MultitouchAPI.load()
    private var devices: [UInt64: Device] = [:]
    private var refreshTimer: Timer?
    private var sleepObservers: [NSObjectProtocol] = []
    private var enabled = false, sleeping = false

    func configure(enabled: Bool) {
        guard enabled != self.enabled else { return }
        self.enabled = enabled
        guard enabled else {
            stopRefreshing()
            sleepObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
            sleepObservers.removeAll(); sleeping = false; return
        }
        guard api != nil else { return }
        let nc = NSWorkspace.shared.notificationCenter
        sleepObservers = [
            nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.sleeping = true; self?.stopRefreshing() },
            nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.sleeping = false; self?.startRefreshing() }
        ]
        startRefreshing()
    }

    private func startRefreshing() {
        guard enabled, !sleeping, refreshTimer == nil else { return }
        let t = Timer(timeInterval: 4, repeats: true) { [weak self] _ in self?.refreshDevices() }
        t.tolerance = 1; RunLoop.main.add(t, forMode: .common); refreshTimer = t; refreshDevices()
    }

    private func stopRefreshing() {
        refreshTimer?.invalidate(); refreshTimer = nil
        Array(devices.keys).forEach(stopDevice); isListening = false
    }

    private func refreshDevices() {
        guard enabled, !sleeping, let api else { return }
        var available: [UInt64: AnyObject] = [:]
        if let list = api.createDeviceList()?.takeRetainedValue() {
            for i in 0..<CFArrayGetCount(list) {
                guard let ptr = CFArrayGetValueAtIndex(list, i) else { continue }
                let svc = api.deviceService(ptr)
                var id: UInt64 = 0
                guard svc != IO_OBJECT_NULL, IORegistryEntryGetRegistryEntryID(svc, &id) == KERN_SUCCESS,
                      IORegistryEntryCreateCFProperty(svc, "TrackpadFourFingerGestures" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool == true else { continue }
                available[id] = Unmanaged<AnyObject>.fromOpaque(ptr).takeUnretainedValue()
            }
        }
        for (id, dev) in devices where available[id] == nil || !api.isRunning(dev.pointer) { stopDevice(id) }
        for (id, ref) in available where devices[id] == nil {
            let dev = Device(reference: ref, session: UUID())
            guard api.register(dev.pointer, contactFrameCallback) else { continue }
            guard api.start(dev.pointer, 0) == 0, api.isRunning(dev.pointer) else {
                _ = api.unregister(dev.pointer, contactFrameCallback); _ = api.stop(dev.pointer); continue
            }
            devices[id] = dev
            ContactFrameRouter.shared.add(dev.pointer, session: dev.session) { [weak self] s in
                if let self, self.devices[id]?.session == s, self.isListening { self.onPinch?() }
            }
        }
        isListening = !devices.isEmpty
    }

    private func stopDevice(_ id: UInt64) {
        guard let dev = devices.removeValue(forKey: id), let api else { return }
        ContactFrameRouter.shared.remove(dev.pointer)
        _ = api.unregister(dev.pointer, contactFrameCallback); _ = api.stop(dev.pointer)
    }
}

private typealias ContactFrameCallback = @convention(c) (UnsafeRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Void
private let contactFrameCallback: ContactFrameCallback = { dev, contacts, count, ts, _ in
    guard let dev, (0...32).contains(count), count == 0 || contacts != nil else { return }
    ContactFrameRouter.shared.receive(device: dev, buffer: contacts, count: Int(count), timestamp: ts)
}

private struct MultitouchAPI {
    typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    typealias Service = @convention(c) (UnsafeRawPointer) -> io_service_t
    typealias Check = @convention(c) (UnsafeRawPointer) -> Bool
    typealias Reg = @convention(c) (UnsafeRawPointer, ContactFrameCallback) -> Bool
    typealias Start = @convention(c) (UnsafeRawPointer, Int32) -> Int32
    typealias Stop = @convention(c) (UnsafeRawPointer) -> Int32
    let createDeviceList: CreateList, deviceService: Service, isRunning: Check, register: Reg, unregister: Reg, start: Start, stop: Stop

    static func load() -> Self? {
        guard let h = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW | RTLD_LOCAL) else { return nil }
        func sym<T>(_ name: String, _: T.Type) -> T? { dlsym(h, name).map { unsafeBitCast($0, to: T.self) } }
        guard let c = sym("MTDeviceCreateList", CreateList.self), let s = sym("MTDeviceGetService", Service.self),
              let r = sym("MTDeviceIsRunning", Check.self), let reg = sym("MTRegisterContactFrameCallback", Reg.self),
              let unreg = sym("MTUnregisterContactFrameCallback", Reg.self), let st = sym("MTDeviceStart", Start.self),
              let sp = sym("MTDeviceStop", Stop.self) else { dlclose(h); return nil }
        return Self(createDeviceList: c, deviceService: s, isRunning: r, register: reg, unregister: unreg, start: st, stop: sp)
    }
}

private final class ContactFrameRouter {
    static let shared = ContactFrameRouter()
    private struct Listener { var recognizer = TrackpadPinchRecognizer(); let session: UUID; let onPinch: (UUID) -> Void }
    private let lock = NSLock()
    private var listeners: [UnsafeRawPointer: Listener] = [:]

    func add(_ ptr: UnsafeRawPointer, session: UUID, onPinch: @escaping (UUID) -> Void) {
        lock.lock(); defer { lock.unlock() }; listeners[ptr] = Listener(session: session, onPinch: onPinch)
    }
    func remove(_ ptr: UnsafeRawPointer) { lock.lock(); defer { lock.unlock() }; listeners.removeValue(forKey: ptr) }

    func receive(device: UnsafeRawPointer, buffer: UnsafeRawPointer?, count: Int, timestamp: Double) {
        lock.lock(); defer { lock.unlock() }
        guard var listener = listeners[device] else { return }
        var contacts: [TrackpadPinchRecognizer.Contact] = []
        contacts.reserveCapacity(count)
        if let buffer {
            for i in 0..<count {
                let t = buffer.advanced(by: i * 96)
                let stage = t.loadUnaligned(fromByteOffset: 20, as: Int32.self)
                guard stage == 3 || stage == 4 else { continue }
                contacts.append(.init(id: t.loadUnaligned(fromByteOffset: 16, as: Int32.self),
                                      position: CGPoint(x: CGFloat(t.loadUnaligned(fromByteOffset: 32, as: Float.self)),
                                                        y: CGFloat(t.loadUnaligned(fromByteOffset: 36, as: Float.self)))))
            }
        }
        let matched = listener.recognizer.update(contacts: contacts, at: timestamp)
        listeners[device] = listener
        if matched { let s = listener.session, cb = listener.onPinch; DispatchQueue.main.async { cb(s) } }
    }
}
