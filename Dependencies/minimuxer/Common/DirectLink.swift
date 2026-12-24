//
//  DirectLink.swift
//  MinimuxerCommon
//

import Foundation

public struct DirectSession {
    public let adapter: OpaquePointer
    public let handshake: OpaquePointer
    public let stop: () -> Void

    public init(adapter: OpaquePointer, handshake: OpaquePointer, stop: @escaping () -> Void) {
        self.adapter = adapter
        self.handshake = handshake
        self.stop = stop
    }
}

public enum DirectLink {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var recordLoader: (@Sendable () -> Data?)?

    public static var isSupported: Bool {
        #if os(iOS) && !targetEnvironment(simulator)
        if #available(iOS 17.4, *) { return true }
        #endif
        return false
    }

    public static func setRecord(_ loader: @escaping @Sendable () -> Data?) {
        lock.withLock { recordLoader = loader }
    }

    public static func record() -> Data? {
        lock.withLock { recordLoader }?()
    }

    public static func addresses() -> [String] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }

        var found: [(name: String, ip: String)] = []
        var next = first
        while let item = next {
            defer { next = item.pointee.ifa_next }
            let flags = Int32(item.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & (IFF_LOOPBACK | IFF_POINTOPOINT) == 0,
                  let address = item.pointee.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            found.append((String(cString: item.pointee.ifa_name), String(cString: host)))
        }
        return rank(found)
    }

    public static func rank(_ list: [(name: String, ip: String)]) -> [String] {
        func order(_ name: String) -> Int? {
            if name == "en0" { return 0 }
            if name.hasPrefix("en") { return 1 }
            if name.hasPrefix("bridge") { return 2 }
            return nil
        }
        return list
            .filter { !$0.ip.hasPrefix("127.") && !$0.ip.hasPrefix("169.254.") }
            .compactMap { item in order(item.name).map { (rank: $0, ip: item.ip) } }
            .enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map { $0.element.ip }
    }

    // Skips the VPN
    public static func dial(_ ip: String, port: UInt16, timeoutMs: Int32 = 2500) -> Int32? {
        let fd = socket(AF_INET6, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var connected = false
        defer { if !connected { close(fd) } }

        let size = socklen_t(MemoryLayout<Int32>.size)
        var on: Int32 = 1
        var off: Int32 = 0
        var loopback = if_nametoindex("lo0")
        guard loopback != 0,
              setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, size) == 0,
              setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &off, size) == 0,
              setsockopt(fd, IPPROTO_IPV6, IPV6_BOUND_IF, &loopback, size) == 0 else {
            debugLog("[direct] socket setup failed (errno=\(errno))")
            return nil
        }

        var target = sockaddr_in6()
        target.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        target.sin6_family = sa_family_t(AF_INET6)
        target.sin6_port = port.bigEndian
        guard inet_pton(AF_INET6, "::ffff:\(ip)", &target.sin6_addr) == 1 else { return nil }

        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        let result = withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        if result != 0 {
            guard errno == EINPROGRESS else {
                debugLog("[direct] \(ip):\(port) refused (errno=\(errno))")
                return nil
            }
            var waiter = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
            guard poll(&waiter, 1, timeoutMs) > 0 else {
                debugLog("[direct] \(ip):\(port) timed out")
                return nil
            }
            var failure: Int32 = 0
            var length = size
            guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &failure, &length) == 0, failure == 0 else {
                debugLog("[direct] \(ip):\(port) failed (errno=\(failure))")
                return nil
            }
        }
        _ = fcntl(fd, F_SETFL, flags)
        connected = true
        return fd
    }

    public static func probe() -> String? {
        guard isSupported else { return nil }
        return addresses().first { ip in
            guard let fd = dial(ip, port: MinimuxerConstants.lockdowndPort, timeoutMs: 700) else { return false }
            close(fd)
            return true
        }
    }
}
