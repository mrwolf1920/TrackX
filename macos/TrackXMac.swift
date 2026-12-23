import Cocoa
import CoreGraphics
import CryptoKit
import Darwin
import Foundation

// MARK: - Lightweight Diagnostic Logger
private func txLog(_ msg: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/TrackX.log")
    let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(msg)\n"
    if let data = line.data(using: .utf8) {
        if FileManager.default.fileExists(atPath: url.path),
           let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile()
            fh.write(data)
            fh.closeFile()
        } else {
            try? data.write(to: url)
        }
    }
}

// MARK: - Protocol Constants
private let DISCOVERY_PORT: UInt16 = 47651
private let UDP_CONTROL_PORT: UInt16 = 47652
private let TCP_PORT: UInt16 = 47653

// MARK: - Replay Window (64 packets)
final class ReplayWindow {
    private var maxSeq: UInt64 = 0
    private var seenBits: UInt64 = 0
    private var initialized = false

    func accept(_ seq: UInt64) -> Bool {
        if !initialized {
            initialized = true
            maxSeq = seq
            seenBits = 1
            return true
        }
        if seq > maxSeq {
            let shift = seq - maxSeq
            if shift >= 64 {
                seenBits = 1
            } else {
                seenBits = (seenBits << shift) | 1
            }
            maxSeq = seq
            return true
        }
        let diff = maxSeq - seq
        if diff >= 64 { return false }
        let mask: UInt64 = 1 << diff
        if (seenBits & mask) != 0 { return false }
        seenBits |= mask
        return true
    }
}

// MARK: - Encrypted Session State
final class EncryptedSession {
    let key: SymmetricKey
    let phoneName: String
    let mode: String
    let macCode: String
    let phoneCode: String
    private let udpReplay = ReplayWindow()
    private let tcpReplay = ReplayWindow()
    private var sendSeq: UInt64 = 0
    private let lock = NSLock()

    init(key: SymmetricKey, phoneName: String, mode: String, macCode: String, phoneCode: String) {
        self.key = key
        self.phoneName = phoneName
        self.mode = mode
        self.macCode = macCode
        self.phoneCode = phoneCode
    }

    static func makeNonce(prefix: String, seq: UInt64) -> AES.GCM.Nonce {
        var bytes = [UInt8](prefix.utf8) // 4 bytes: "P2M\0" or "M2P\0"
        var be = seq.bigEndian
        withUnsafeBytes(of: &be) { bytes.append(contentsOf: $0) }
        return try! AES.GCM.Nonce(data: bytes)
    }

    func decrypt(seq: UInt64, combinedCipherAndTag: Data, isUDP: Bool) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        let replay = isUDP ? udpReplay : tcpReplay
        guard replay.accept(seq), combinedCipherAndTag.count >= 16 else { return nil }
        let ctCount = combinedCipherAndTag.count - 16
        let ciphertext = combinedCipherAndTag.prefix(ctCount)
        let tag = combinedCipherAndTag.suffix(16)
        let nonce = Self.makeNonce(prefix: "P2M\0", seq: seq)
        guard let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag) else {
            return nil
        }
        return try? AES.GCM.open(box, using: key)
    }

    func encrypt(_ plaintext: Data) -> (seq: UInt64, payload: Data)? {
        lock.lock()
        sendSeq &+= 1
        let seq = sendSeq
        lock.unlock()
        let nonce = Self.makeNonce(prefix: "M2P\0", seq: seq)
        guard let sealed = try? AES.GCM.seal(plaintext, using: key, nonce: nonce) else {
            return nil
        }
        var out = Data()
        out.append(sealed.ciphertext)
        out.append(sealed.tag)
        return (seq, out)
    }
}

// MARK: - CoreGraphics Input Controller (120Hz Smooth Interpolator)
final class InputController {
    private var currentPos: CGPoint = .zero
    private var screenBounds: CGRect = .zero
    private var pendingX: Double = 0
    private var pendingY: Double = 0
    private var dragPending = false
    private let moveLock = NSLock()
    private var smoothTimer: DispatchSourceTimer?

    init() {
        screenBounds = CGDisplayBounds(CGMainDisplayID())
        if let ev = CGEvent(source: nil) {
            currentPos = ev.location
        }
        // 240Hz (4ms) ultra-smooth glass-glide cursor interpolator
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .userInteractive))
        timer.schedule(deadline: .now(), repeating: .milliseconds(4), leeway: .microseconds(500))
        timer.setEventHandler { [weak self] in
            self?.flushSmoothMove()
        }
        timer.resume()
        smoothTimer = timer
    }

    private func flushSmoothMove() {
        moveLock.lock()
        let px = pendingX
        let py = pendingY
        let isDrag = dragPending
        if abs(px) < 0.01 && abs(py) < 0.01 {
            pendingX = 0
            pendingY = 0
            moveLock.unlock()
            return
        }
        // Silky sub-pixel exponential glide (eliminates micro-stepping on tiny movements)
        let stepX = px * 0.38
        let stepY = py * 0.38
        pendingX -= stepX
        pendingY -= stepY
        moveLock.unlock()

        screenBounds = CGDisplayBounds(CGMainDisplayID())
        if let ev = CGEvent(source: nil), hypot(ev.location.x - currentPos.x, ev.location.y - currentPos.y) > 80 {
            // Re-sync only if user moved physical MacBook trackpad
            currentPos = ev.location
        }
        let nx = min(max(currentPos.x + stepX, screenBounds.minX), screenBounds.maxX - 1)
        let ny = min(max(currentPos.y + stepY, screenBounds.minY), screenBounds.maxY - 1)
        currentPos = CGPoint(x: nx, y: ny)
        let mType: CGEventType = isDrag ? .leftMouseDragged : .mouseMoved
        if let move = CGEvent(mouseEventSource: nil, mouseType: mType, mouseCursorPosition: currentPos, mouseButton: .left) {
            move.flags = []
            move.post(tap: .cghidEventTap)
        }
    }

    private func postKey(_ keyCode: CGKeyCode, flags: CGEventFlags = []) {
        guard let src = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(35_000)
        up.post(tap: .cghidEventTap)
        // Explicitly clear modifiers so Control/Command/Fn can NEVER leak into subsequent mouse clicks!
        if !flags.isEmpty, let clear = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
            clear.flags = []
            clear.post(tap: .cghidEventTap)
        }
    }

    private func runOpen(_ appName: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-a", appName]
        try? p.run()
    }

    private var eventCount = 0

    func handleCommand(_ json: [String: Any]) {
        guard let t = json["t"] as? String else { return }
        eventCount += 1
        if eventCount == 1 || eventCount % 50 == 0 {
            txLog("cmd #\(eventCount) t=\(t) AXTrusted=\(AXIsProcessTrusted())")
        }
        switch t {
        case "m", "dr":
            let dx = (json["dx"] as? NSNumber)?.doubleValue ?? 0
            let dy = (json["dy"] as? NSNumber)?.doubleValue ?? 0
            moveLock.lock()
            pendingX += dx
            pendingY += dy
            dragPending = (t == "dr")
            moveLock.unlock()
        case "d":
            if let ev = CGEvent(source: nil) { currentPos = ev.location }
            if let d = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: currentPos, mouseButton: .left) {
                d.setIntegerValueField(.mouseEventClickState, value: 1)
                d.post(tap: .cghidEventTap)
            }
        case "u":
            if let ev = CGEvent(source: nil) { currentPos = ev.location }
            moveLock.lock()
            dragPending = false
            moveLock.unlock()
            if let u = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: currentPos, mouseButton: .left) {
                u.setIntegerValueField(.mouseEventClickState, value: 1)
                u.post(tap: .cghidEventTap)
            }
        case "c":
            let btn = (json["b"] as? String) ?? "left"
            if let ev = CGEvent(source: nil) {
                currentPos = ev.location
            }
            // Clear any leftover drag/move state before posting a crisp click
            moveLock.lock()
            dragPending = false
            pendingX = 0
            pendingY = 0
            moveLock.unlock()

            let downType: CGEventType = (btn == "right") ? .rightMouseDown : .leftMouseDown
            let upType: CGEventType = (btn == "right") ? .rightMouseUp : .leftMouseUp
            let mouseBtn: CGMouseButton = (btn == "right") ? .right : .left
            let btnNum: Int64 = (btn == "right") ? 1 : 0
            if let src = CGEventSource(stateID: .privateState),
               let d = CGEvent(mouseEventSource: src, mouseType: downType, mouseCursorPosition: currentPos, mouseButton: mouseBtn),
               let u = CGEvent(mouseEventSource: src, mouseType: upType, mouseCursorPosition: currentPos, mouseButton: mouseBtn) {
                d.flags = []
                u.flags = []
                d.setIntegerValueField(.mouseEventButtonNumber, value: btnNum)
                u.setIntegerValueField(.mouseEventButtonNumber, value: btnNum)
                d.setIntegerValueField(.mouseEventClickState, value: 1)
                u.setIntegerValueField(.mouseEventClickState, value: 1)
                d.post(tap: .cghidEventTap)
                usleep(20_000) // Ensures macOS activates unfocused windows reliably
                u.post(tap: .cghidEventTap)
            }
            txLog("CLICK btn=\(btn) at=(\(Int(currentPos.x)),\(Int(currentPos.y)))")
        case "dc":
            if let ev = CGEvent(source: nil) { currentPos = ev.location }
            if let src = CGEventSource(stateID: .privateState) {
                for clickCount: Int64 in [1, 2] {
                    if let d = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: currentPos, mouseButton: .left),
                       let u = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: currentPos, mouseButton: .left) {
                        d.flags = []
                        u.flags = []
                        d.setIntegerValueField(.mouseEventButtonNumber, value: 0)
                        u.setIntegerValueField(.mouseEventButtonNumber, value: 0)
                        d.setIntegerValueField(.mouseEventClickState, value: clickCount)
                        u.setIntegerValueField(.mouseEventClickState, value: clickCount)
                        d.post(tap: .cghidEventTap)
                        usleep(15_000)
                        u.post(tap: .cghidEventTap)
                    }
                }
            }
        case "s":
            let dx = Int32(((json["dx"] as? NSNumber)?.doubleValue ?? 0).rounded())
            let dy = Int32(((json["dy"] as? NSNumber)?.doubleValue ?? 0).rounded())
            if let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) {
                scroll.post(tap: .cghidEventTap)
            }
        case "g":
            guard let name = json["name"] as? String else { return }
            txLog("GESTURE name=\(name) AXTrusted=\(AXIsProcessTrusted())")
            switch name {
            case "zoom_in":         postKey(24, flags: .maskCommand) // Cmd + =
            case "zoom_out":        postKey(27, flags: .maskCommand) // Cmd + -
            case "mission_control": postKey(126, flags: [.maskControl, .maskSecondaryFn])
            case "app_expose":      postKey(125, flags: [.maskControl, .maskSecondaryFn])
            case "space_left":      postKey(123, flags: [.maskControl, .maskSecondaryFn])
            case "space_right":     postKey(124, flags: [.maskControl, .maskSecondaryFn])
            case "show_desktop":    postKey(103, flags: .maskSecondaryFn) // F11
            case "launchpad":
                if FileManager.default.fileExists(atPath: "/System/Applications/Apps.app") {
                    runOpen("Apps")
                } else {
                    runOpen("Launchpad")
                }
            default: break
            }
        default:
            break
        }
    }
}

// MARK: - Network Daemon (Headless Encrypted Server)
final class TrackXServer {
    let macID: String
    let macName: String
    let macCode: String
    private let input = InputController()
    private var session: EncryptedSession?
    private let sessionLock = NSLock()
    private var running = false
    private var beaconTimer: DispatchSourceTimer?
    private var tcpListenFD: Int32 = -1
    private var udpFD: Int32 = -1
    private var discoveryFD: Int32 = -1
    private let onStatusChange: (String) -> Void

    init(onStatusChange: @escaping (String) -> Void) {
        self.onStatusChange = onStatusChange
        let host = Host.current().localizedName ?? "MacBook"
        self.macName = host
        let rnd = Int.random(in: 1000...9999)
        self.macCode = String(rnd)
        self.macID = "MAC-\(String(UUID().uuidString.prefix(8)))"
    }

    func start() {
        guard !running else { return }
        running = true
        setupDiscoveryBeacon()
        setupUDPControl()
        setupTCPServer()
        onStatusChange("Listening • PING \(macCode) • AES-256-GCM")
    }

    func stop() {
        running = false
        beaconTimer?.cancel()
        beaconTimer = nil
        if tcpListenFD >= 0 { close(tcpListenFD); tcpListenFD = -1 }
        if udpFD >= 0 { close(udpFD); udpFD = -1 }
        if discoveryFD >= 0 { close(discoveryFD); discoveryFD = -1 }
    }

    private func getSession() -> EncryptedSession? {
        sessionLock.lock()
        defer { sessionLock.unlock() }
        return session
    }

    private func setSession(_ s: EncryptedSession?) {
        sessionLock.lock()
        session = s
        sessionLock.unlock()
        if let s = s {
            onStatusChange("Connected: \(s.phoneName) (\(s.mode.uppercased())) • AES-256-GCM")
        } else {
            onStatusChange("Listening • PING \(macCode) • AES-256-GCM")
        }
    }

    private func broadcastTargets() -> [String] {
        var targets: Set<String> = ["255.255.255.255"]
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0, let first = ifaddr {
            var ptr: UnsafeMutablePointer<ifaddrs>? = first
            while let cur = ptr {
                let flags = Int32(cur.pointee.ifa_flags)
                if (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0,
                   let addr = cur.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                   let dst = cur.pointee.ifa_dstaddr, dst.pointee.sa_family == UInt8(AF_INET),
                   (flags & IFF_BROADCAST) != 0 {
                    var sin = dst.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                    var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    if inet_ntop(AF_INET, &sin.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                        targets.insert(String(cString: buf))
                    }
                }
                ptr = cur.pointee.ifa_next
            }
            freeifaddrs(first)
        }
        return Array(targets)
    }

    private func setupDiscoveryBeacon() {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        discoveryFD = fd

        let payload: [String: Any] = [
            "type": "PING_MAC",
            "app": "TrackX",
            "id": macID,
            "name": macName,
            "code": macCode,
            "tcpPort": Int(TCP_PORT),
            "udpPort": Int(UDP_CONTROL_PORT),
            "enc": "ECDH-P256+AES-256-GCM"
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }

        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now(), repeating: .milliseconds(650))
        timer.setEventHandler { [weak self] in
            guard let self = self, self.running, self.discoveryFD >= 0 else { return }
            for ip in self.broadcastTargets() {
                var sin = sockaddr_in()
                sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                sin.sin_family = sa_family_t(AF_INET)
                sin.sin_port = DISCOVERY_PORT.bigEndian
                inet_pton(AF_INET, ip, &sin.sin_addr)
                data.withUnsafeBytes { raw in
                    withUnsafePointer(to: &sin) { ptr in
                        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                            _ = sendto(self.discoveryFD, raw.baseAddress, raw.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                }
            }
        }
        timer.resume()
        beaconTimer = timer
    }

    private func setupUDPControl() {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var sin = sockaddr_in()
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = UDP_CONTROL_PORT.bigEndian
        sin.sin_addr = in_addr(s_addr: INADDR_ANY)
        let bound = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else { close(fd); return }
        udpFD = fd

        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            var buf = [UInt8](repeating: 0, count: 4096)
            while let self = self, self.running {
                let n = recv(fd, &buf, buf.count, 0)
                if n <= 24 { continue } // 8 seq + 16 tag minimum
                guard let s = self.getSession() else { continue }
                let seq = buf[0..<8].reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
                let body = Data(buf[8..<n])
                guard let plain = s.decrypt(seq: seq, combinedCipherAndTag: body, isUDP: true),
                      let obj = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any] else {
                    continue
                }
                self.input.handleCommand(obj)
            }
        }
    }

    private func setupTCPServer() {
        let fd = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &yes, socklen_t(MemoryLayout<Int32>.size))
        var sin = sockaddr_in()
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = TCP_PORT.bigEndian
        sin.sin_addr = in_addr(s_addr: INADDR_ANY)
        let bound = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(fd, 8) == 0 else { close(fd); return }
        tcpListenFD = fd

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            while let self = self, self.running {
                let client = accept(fd, nil, nil)
                if client < 0 { continue }
                var nodelay: Int32 = 1
                setsockopt(client, IPPROTO_TCP, TCP_NODELAY, &nodelay, socklen_t(MemoryLayout<Int32>.size))
                DispatchQueue.global(qos: .userInteractive).async {
                    self.handleTCPClient(client)
                }
            }
        }
    }

    private func readExact(_ fd: Int32, count: Int) -> Data? {
        var out = Data(count: count)
        var offset = 0
        let ok = out.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return false }
            while offset < count {
                let n = recv(fd, base.advanced(by: offset), count - offset, 0)
                if n <= 0 { return false }
                offset += n
            }
            return true
        }
        return ok ? out : nil
    }

    private func readLine(_ fd: Int32, maxBytes: Int = 8192) -> Data? {
        var data = Data()
        var ch: UInt8 = 0
        while data.count < maxBytes {
            let n = recv(fd, &ch, 1, 0)
            if n <= 0 { return nil }
            if ch == 0x0A { break }
            data.append(ch)
        }
        return data
    }

    private func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        return data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return false }
            var offset = 0
            while offset < raw.count {
                let n = send(fd, base.advanced(by: offset), raw.count - offset, 0)
                if n <= 0 { return false }
                offset += n
            }
            return true
        }
    }

    private func handleTCPClient(_ fd: Int32) {
        defer {
            close(fd)
        }
        // 1. Plaintext ECDH P-256 HELLO
        guard let line = readLine(fd),
              let hello = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              (hello["type"] as? String) == "HELLO",
              let pubB64 = hello["pub"] as? String,
              let phonePubBytes = Data(base64Encoded: pubB64),
              let phonePub = try? P256.KeyAgreement.PublicKey(x963Representation: phonePubBytes) else {
            return
        }

        let phoneName = (hello["name"] as? String) ?? "Android Phone"
        let phoneCode = (hello["code"] as? String) ?? "0000"
        let mode = (hello["mode"] as? String) ?? "wireless"

        // 2. Derive AES-256 key via ECDH P-256 + SHA-256(secret || macCode || phoneCode)
        let macPriv = P256.KeyAgreement.PrivateKey()
        guard let shared = try? macPriv.sharedSecretFromKeyAgreement(with: phonePub) else { return }
        var hasher = SHA256()
        shared.withUnsafeBytes { hasher.update(bufferPointer: $0) }
        hasher.update(data: Data(macCode.utf8))
        hasher.update(data: Data(phoneCode.utf8))
        let digest = hasher.finalize()
        let symKey = SymmetricKey(data: Data(digest))

        let ack: [String: Any] = [
            "type": "HELLO_ACK",
            "id": macID,
            "name": macName,
            "code": macCode,
            "udpPort": Int(UDP_CONTROL_PORT),
            "enc": "AES-256-GCM",
            "pub": macPriv.publicKey.x963Representation.base64EncodedString()
        ]
        guard var ackData = try? JSONSerialization.data(withJSONObject: ack) else { return }
        ackData.append(0x0A)
        guard writeAll(fd, ackData) else { return }

        let newSession = EncryptedSession(key: symKey, phoneName: phoneName, mode: mode, macCode: macCode, phoneCode: phoneCode)
        setSession(newSession)
        txLog("HELLO_ACK sent phone=\(phoneName) mode=\(mode) AXTrusted=\(AXIsProcessTrusted())")

        // 3. Encrypted length-prefixed frames: [4-byte len][8-byte seq][ciphertext + 16-byte tag]
        while running {
            guard let lenData = readExact(fd, count: 4) else { break }
            let frameLen = lenData.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            if frameLen < 24 || frameLen > 65536 { break }
            guard let frame = readExact(fd, count: Int(frameLen)) else { break }
            let seq = frame.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
            let body = frame.dropFirst(8)
            guard let plain = newSession.decrypt(seq: seq, combinedCipherAndTag: Data(body), isUDP: false),
                  let obj = (try? JSONSerialization.jsonObject(with: plain)) as? [String: Any] else {
                continue
            }

            if (obj["t"] as? String) == "ping" {
                let pong: [String: Any] = ["t": "pong", "ts": obj["ts"] ?? 0]
                if let pData = try? JSONSerialization.data(withJSONObject: pong),
                   let enc = newSession.encrypt(pData) {
                    var pkt = Data()
                    let totalLen = UInt32(8 + enc.payload.count).bigEndian
                    withUnsafeBytes(of: totalLen) { pkt.append(contentsOf: $0) }
                    let seqBE = enc.seq.bigEndian
                    withUnsafeBytes(of: seqBE) { pkt.append(contentsOf: $0) }
                    pkt.append(enc.payload)
                    _ = writeAll(fd, pkt)
                }
            } else {
                input.handleCommand(obj)
            }
        }

        if getSession() === newSession {
            setSession(nil)
        }
    }
}

// MARK: - Headless Menu Bar App Delegate
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenuItem: NSMenuItem!
    private var server: TrackXServer!

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "cursorarrow.click.2", accessibilityDescription: "TrackX")
            btn.toolTip = "TrackX Background Daemon (Encrypted)"
        }

        let menu = NSMenu()
        statusMenuItem = NSMenuItem(title: "Starting TrackX…", action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)
        menu.addItem(.separator())

        let axItem = NSMenuItem(
            title: AXIsProcessTrusted() ? "Accessibility: Granted" : "Grant Accessibility Permission…",
            action: #selector(requestAccessibility),
            keyEquivalent: ""
        )
        menu.addItem(axItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit TrackX", action: #selector(quitApp), keyEquivalent: "q"))
        statusItem.menu = menu

        server = TrackXServer { [weak self] text in
            DispatchQueue.main.async {
                self?.statusMenuItem.title = text
            }
        }
        txLog("TrackX launched AXTrusted=\(AXIsProcessTrusted()) bundle=\(Bundle.main.bundlePath)")
        if !AXIsProcessTrusted() {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            AXIsProcessTrustedWithOptions(opts)
        }
        server.start()
    }

    @objc private func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(opts)
    }

    @objc private func quitApp() {
        server.stop()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
