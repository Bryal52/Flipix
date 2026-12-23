import Darwin

// The macOS sandbox. Apple marks the call deprecated but keeps it working; without it Flipix does not start.
@_silgen_name("sandbox_init")
private func sandboxInit(_ profile: UnsafePointer<CChar>, _ flags: UInt64,
                         _ error: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?) -> Int32
@_silgen_name("sandbox_check")
private func sandboxCheck(_ pid: pid_t, _ operation: UnsafePointer<CChar>, _ type: Int32) -> Int32

/// Flipix gives up the network and writing files for good: the kernel enforces it, there is no way to undo it from inside
/// the process, and it costs nothing per key press.
enum Lockdown {
    /// Applied once, before anything else runs (macOS does not allow a second, stricter profile later).
    ///  - network*: TCP, UDP, local sockets, incoming and outgoing; DNS goes through a local socket too
    ///  - process-*: no helper program (curl, a shell) that could connect instead
    ///  - file-write*: no files at all except macOS's own temporary caches; settings go through a system service
    ///  - lsopen: no opening of links, so nothing can leave in a browser address
    ///  - mach-lookup: no system service that downloads, uploads or resolves names on request
    private static let profile = """
    (version 1)
    (allow default)
    (deny network*)
    (deny process-fork)
    (deny process-exec*)
    (deny lsopen)
    (deny file-write*)
    (allow file-write* (subpath "/dev") (subpath "/private/var/folders"))
    (deny mach-lookup (global-name-regex #"^com[.]apple[.](nsurlsessiond|nsurlstorage|networkd|dnssd|WebKit)"))
    """

    /// True only when the kernel confirms every ban.
    static func close() -> Bool {
        let banned = ["network-outbound", "network-inbound", "network-bind", "process-fork", "process-exec*", "lsopen"]
        return sandboxInit(profile, 0, nil) == 0 && banned.allSatisfy { sandboxCheck(getpid(), $0, 0) == 1 }
    }
}
