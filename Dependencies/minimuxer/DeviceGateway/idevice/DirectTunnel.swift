//
//  DirectTunnel.swift
//  IdeviceGateway
//

import Foundation
import IDevice
import DeviceGatewayAPI
import MinimuxerCommon

public struct DirectError: LocalizedError, Sendable {
    public let reason: String
    public var errorDescription: String? { reason }
}

// Hangs up when stuck
private final class DialLimit: @unchecked Sendable {
    private let lock = NSLock()
    private var fds: [Int32] = []
    private var expired = false

    init(seconds: TimeInterval) {
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.expire()
        }
    }

    func add(_ fd: Int32) {
        lock.withLock {
            fds.append(fd)
            if expired { _ = shutdown(fd, SHUT_RDWR) }
        }
    }

    private func expire() {
        lock.withLock {
            expired = true
            fds.forEach { _ = shutdown($0, SHUT_RDWR) }
        }
    }

    deinit { fds.forEach { _ = close($0) } }
}

private final class Heartbeat: @unchecked Sendable {
    private static let lateCode: Int32 = 100
    private let lock = NSLock()
    private let client: OpaquePointer
    private var stopped = false

    init(client: OpaquePointer) {
        self.client = client
    }

    func start() {
        let thread = Thread { self.run() }
        thread.name = "minimuxer.direct.heartbeat"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    func stop() {
        lock.withLock { stopped = true }
    }

    private var isStopped: Bool { lock.withLock { stopped } }

    private func run() {
        defer { heartbeat_client_free(client) }
        var wait: UInt64 = 15
        while !isStopped {
            var interval: UInt64 = 0
            if let error = heartbeat_get_marco(client, wait, &interval) {
                let code = error.pointee.code
                idevice_error_free(error)
                if code == Self.lateCode { continue }
                return
            }
            if isStopped { return }
            if let error = heartbeat_send_polo(client) {
                idevice_error_free(error)
                return
            }
            wait = interval + 5
        }
    }
}

public enum DirectTunnel {
    private static let label = "SideStore"
    private static let proxyService = "com.apple.internal.devicecompute.CoreDeviceProxy"

    public static func open() throws -> DirectSession {
        guard DirectLink.isSupported else {
            throw DirectError(reason: "Connecting without a VPN needs iOS 17.4 or newer.")
        }
        let addresses = DirectLink.addresses()
        guard !addresses.isEmpty else {
            throw DirectError(reason: "No Wi-Fi or Personal Hotspot address on this iPhone.")
        }

        let record = DirectLink.record()
        var failures: [String] = []
        for ip in addresses {
            if let record {
                do { return try openPaired(ip, record: record) }
                catch { failures.append("\(ip) paired: \(error.localizedDescription)") }
            }
            do { return try openPlain(ip) }
            catch { failures.append("\(ip): \(error.localizedDescription)") }
        }
        failures.forEach { debugLog("[direct] \($0)") }
        throw DirectError(reason: failures.joined(separator: "\n"))
    }

    private static func check(_ error: UnsafeMutablePointer<IdeviceFfiError>?, _ step: String) throws {
        guard let error else { return }
        let message = error.pointee.message.map { String(cString: $0) } ?? "code \(error.pointee.code)"
        idevice_error_free(error)
        throw DirectError(reason: "\(step): \(message)")
    }

    private static func need(_ pointer: OpaquePointer?, _ step: String) throws -> OpaquePointer {
        guard let pointer else { throw DirectError(reason: "\(step): no handle") }
        return pointer
    }

    private static func device(_ ip: String, port: UInt16, limit: DialLimit) throws -> OpaquePointer {
        guard let fd = DirectLink.dial(ip, port: port) else {
            throw DirectError(reason: "no answer on port \(port)")
        }
        limit.add(fd)
        var device: OpaquePointer?
        try check(idevice_from_fd(fd, label, &device), "Use socket")
        return try need(device, "Use socket")
    }

    private static func openPlain(_ ip: String) throws -> DirectSession {
        let limit = DialLimit(seconds: 6)
        return try withExtendedLifetime(limit) {
            try finish(try device(ip, port: MinimuxerConstants.lockdowndPort, limit: limit))
        }
    }

    private static func openPaired(_ ip: String, record: Data) throws -> DirectSession {
        let limit = DialLimit(seconds: 8)
        return try withExtendedLifetime(limit) {
            var parsed: OpaquePointer?
            try record.withUnsafeBytes { bytes in
                try check(idevice_pairing_file_from_bytes(bytes.bindMemory(to: UInt8.self).baseAddress, UInt(record.count), &parsed),
                          "Read pairing file")
            }
            let pairing = try need(parsed, "Read pairing file")
            defer { idevice_pairing_file_free(pairing) }

            var client: OpaquePointer?
            try check(lockdownd_new(try device(ip, port: MinimuxerConstants.lockdowndPort, limit: limit), &client), "Open lockdown")
            let lockdown = try need(client, "Open lockdown")
            defer { lockdownd_client_free(lockdown) }
            try check(lockdownd_start_session(lockdown, pairing), "Start session")

            var port: UInt16 = 0
            var ssl = false
            try check(lockdownd_start_service(lockdown, proxyService, &port, &ssl), "Start CoreDevice proxy")
            let service = try device(ip, port: port, limit: limit)
            if ssl, let error = idevice_start_session(service, pairing, false) {
                idevice_free(service)
                try check(error, "Secure CoreDevice proxy")
            }
            return try finish(service)
        }
    }

    private static func finish(_ device: OpaquePointer) throws -> DirectSession {
        var opened: OpaquePointer?
        try check(core_device_proxy_new(device, &opened), "Open tunnel")
        let proxy = try need(opened, "Open tunnel")

        var port: UInt16 = 0
        if let error = core_device_proxy_get_server_rsd_port(proxy, &port) {
            core_device_proxy_free(proxy)
            try check(error, "Find RSD port")
        }
        var made: OpaquePointer?
        try check(core_device_proxy_create_tcp_adapter(proxy, &made), "Create adapter")
        let adapter = try need(made, "Create adapter")
        do {
            var stream: OpaquePointer?
            try check(adapter_connect(adapter, port, &stream), "Connect to RSD")
            var greeted: OpaquePointer?
            try check(rsd_handshake_new(stream, &greeted), "RSD handshake")
            let handshake = try need(greeted, "RSD handshake")
            let beat = startBeat(adapter, handshake)
            debugLog("[direct] tunnel is up without a VPN")
            return DirectSession(adapter: adapter, handshake: handshake) { beat?.stop() }
        } catch {
            adapter_free(adapter)
            throw error
        }
    }

    private static func startBeat(_ adapter: OpaquePointer, _ handshake: OpaquePointer) -> Heartbeat? {
        var client: OpaquePointer?
        if let error = heartbeat_connect_rsd(adapter, handshake, &client) {
            debugLog("[direct] heartbeat didn't start (code \(error.pointee.code))")
            idevice_error_free(error)
            return nil
        }
        guard let client else { return nil }
        let beat = Heartbeat(client: client)
        beat.start()
        return beat
    }
}
