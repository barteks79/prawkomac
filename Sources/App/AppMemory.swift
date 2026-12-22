import Core
import Darwin

/// Pamięć aplikacji i procesów, które macOS uruchomił dla niej (WebKit). Liczby są te same co w Monitorze aktywności.
enum AppMemory {
    /// Nieudokumentowana, bo publicznego sposobu nie ma: rodzicem procesów WebKit jest system.
    /// Gdyby zniknęła, lista pokaże tylko samą aplikację.
    private static let owner = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }

    static func read() -> [MemoryRow] {
        let me = getpid()
        // Zapas na procesy, które ruszą między oboma wywołaniami.
        var pids = [pid_t](repeating: 0, count: Int(max(0, proc_listallpids(nil, 0))) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return MemoryRow.grouped(pids.prefix(Int(max(0, count))).filter { $0 == me || owner?($0) == me }.compactMap { pid in
            bytes(pid).map { (name(pid), $0) }
        })
    }

    private static func bytes(_ pid: pid_t) -> UInt64? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? usage.ri_phys_footprint : nil
    }

    private static func name(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buffer, UInt32(buffer.count))
        return String(cString: buffer)
    }
}
