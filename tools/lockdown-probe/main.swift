// Run by build.sh together with Sources/Flipix/Lockdown.swift: tries to get out in every common way
// after the lockdown. Uses only this Mac's own address, nothing is sent to the internet.
import AppKit

var failures = 0
func check(_ name: String, _ ok: Bool) {
    if !ok { failures += 1 }
    print("\(ok ? "ok  " : "FAIL") \(name)")
}

let server = socket(AF_INET, SOCK_STREAM, 0)
var address = sockaddr_in()
address.sin_family = sa_family_t(AF_INET)
address.sin_addr.s_addr = inet_addr("127.0.0.1")
var length = socklen_t(MemoryLayout<sockaddr_in>.size)
func withAddress<T>(_ body: (UnsafeMutablePointer<sockaddr>) -> T) -> T {
    withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1, body) }
}
_ = withAddress { bind(server, $0, length) }
listen(server, 5)
_ = withAddress { getsockname(server, $0, &length) }
let port = UInt16(bigEndian: address.sin_port)

func tcp() -> Bool {
    let s = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(s) }
    return withAddress { connect(s, $0, length) } == 0
}
func udp() -> Bool {
    let s = socket(AF_INET, SOCK_DGRAM, 0)
    defer { close(s) }
    return withAddress { sendto(s, "x", 1, 0, $0, length) } == 1
}
func resolves() -> Bool {
    var out: UnsafeMutablePointer<addrinfo>?
    return getaddrinfo("\(ProcessInfo.processInfo.hostName)", nil, nil, &out) == 0
}
func http(_ config: URLSessionConfiguration) -> Bool {
    final class Delegate: NSObject, URLSessionDownloadDelegate {
        let done = DispatchSemaphore(value: 0)
        func urlSession(_: URLSession, downloadTask _: URLSessionDownloadTask, didFinishDownloadingTo _: URL) {}
        func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError _: Error?) { done.signal() }
    }
    // Success here means the server below got a connection.
    let delegate = Delegate()
    let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    session.downloadTask(with: URL(string: "http://127.0.0.1:\(port)/")!).resume()
    var waiting = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
    let connected = poll(&waiting, 1, 3000) > 0
    session.invalidateAndCancel()
    return connected
}
func run() -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/true")
    return (try? p.run()) != nil
}
func openLink() -> Bool {
    // A scheme no app handles: before the lockdown the error is "no application", after it "not permitted".
    let done = DispatchSemaphore(value: 0)
    var blocked = false
    let quiet = NSWorkspace.OpenConfiguration()
    quiet.promptsUserIfNeeded = false
    NSWorkspace.shared.open(URL(string: "flipix-probe-\(getpid()):x")!, configuration: quiet) { _, error in
        blocked = "\(error as Any)".contains("lsopen")
        done.signal()
    }
    return done.wait(timeout: .now() + 10) == .timedOut || !blocked
}

check("before: tcp works", tcp())
check("before: udp works", udp())
check("before: child process works", run())
while true {  // empty the queue of the check above
    var waiting = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
    guard poll(&waiting, 1, 200) > 0 else { break }
    close(accept(server, nil, nil))
}
let start = DispatchTime.now().uptimeNanoseconds
let closed = Lockdown.close()
check("lockdown confirmed by the kernel", closed)
print("     took \((DispatchTime.now().uptimeNanoseconds - start) / 1000) µs")
check("tcp blocked", !tcp())
check("udp blocked", !udp())
check("name lookup blocked", !resolves())
check("http blocked", !http(.ephemeral))
check("background http blocked", !http(.background(withIdentifier: "com.umid.flipix.probe")))
check("child process blocked", !run())
if closed { check("opening a link blocked", !openLink()) }  // otherwise it would pop up a window
check("writing a file blocked", !FileManager.default.createFile(atPath: "/private/tmp/flipix-probe-\(getpid())", contents: nil))
check("offline dictionary works", NSSpellChecker.shared.checkSpelling(
    of: "привет", startingAt: 0, language: "ru", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound)
exit(failures == 0 ? 0 : 1)
