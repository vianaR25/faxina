import AppKit
import CScan
import Foundation
import IOKit
import IOKit.ps

public struct Leituras: Sendable {
    public init() {}
    public var cpu = 0.0, nucleos = ProcessInfo.processInfo.activeProcessorCount
    public var memUsada: Int64 = 0, memTotal = Int64(ProcessInfo.processInfo.physicalMemory)
    public var discoTotal: Int64 = 0, discoLivre: Int64 = 0
    public var baixando = 0.0, subindo = 0.0  // bytes/s
    public var bateria: Int?, carregando = false
    public var gpu: Int?
    public var calor = ProcessInfo.ThermalState.nominal
    public var mem: Double { Double(memUsada) / Double(max(1, memTotal)) }
    public var disco: Double { discoTotal == 0 ? 0 : Double(discoTotal - discoLivre) / Double(discoTotal) }
    public var calorNome: Frase {
        switch calor {
        case .nominal: Frase("Normal", "Normal")
        case .fair: Frase("Morno", "Warm")
        case .serious: Frase("Quente", "Hot")
        case .critical: Frase("Muito quente", "Very hot")
        @unknown default: "?"
        }
    }
    public var calorNivel: Int {
        switch calor {
        case .nominal: 1
        case .fair: 2
        case .serious: 3
        default: 4
        }
    }
}
public struct UsoDeApp: Identifiable, Sendable { public let id: Int32, nome: String, bytes: Int64 }

public final class Sensores {
    private var antesCPU: (Double, Double)?, antesRede: (Date, UInt64, UInt64)?
    public init() {}

    public func ler(detalhado: Bool) -> Leituras {
        var l = Leituras()
        l.cpu = cpu(); l.memUsada = memoria(); (l.discoTotal, l.discoLivre) = Volume.disco
        l.calor = ProcessInfo.processInfo.thermalState
        guard detalhado else { return l }
        (l.baixando, l.subindo) = rede(); (l.bateria, l.carregando) = Self.bateria(); l.gpu = gpu()
        return l
    }
    private func cpu() -> Double {
        var i = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / 4)
        let r = withUnsafeMutablePointer(to: &i) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let t = i.cpu_ticks, uso = Double(t.0) + Double(t.1) + Double(t.3), tot = uso + Double(t.2)
        defer { antesCPU = (uso, tot) }
        guard let a = antesCPU, tot > a.1 else { return 0 }
        return min(1, max(0, (uso - a.0) / (tot - a.1)))
    }
    /// Mesma conta do Monitor de Atividade: apps + presa + comprimida.
    private func memoria() -> Int64 {
        var i = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / 4)
        let r = withUnsafeMutablePointer(to: &i) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &n) }
        }
        guard r == KERN_SUCCESS else { return 0 }
        let apps = Int64(i.internal_page_count) - Int64(i.purgeable_count)
        return (max(0, apps) + Int64(i.wire_count) + Int64(i.compressor_page_count)) * Int64(getpagesize())
    }
    private func rede() -> (Double, Double) {
        var p: UnsafeMutablePointer<ifaddrs>?; guard getifaddrs(&p) == 0 else { return (0, 0) }
        defer { freeifaddrs(p) }
        var rx: UInt64 = 0, tx: UInt64 = 0, c = p
        while let x = c {
            if x.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), String(cString: x.pointee.ifa_name).hasPrefix("en"),
                let d = x.pointee.ifa_data?.assumingMemoryBound(to: if_data.self).pointee
            {
                rx += UInt64(d.ifi_ibytes); tx += UInt64(d.ifi_obytes)
            }
            c = x.pointee.ifa_next
        }
        let agora = Date(); defer { antesRede = (agora, rx, tx) }
        guard let a = antesRede, rx >= a.1, tx >= a.2 else { return (0, 0) }  // contador de 32 bits dá a volta
        let dt = max(0.5, agora.timeIntervalSince(a.0)); return (Double(rx - a.1) / dt, Double(tx - a.2) / dt)
    }
    public static func bateria() -> (Int?, Bool) {
        let s = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        for f in IOPSCopyPowerSourcesList(s).takeRetainedValue() as [CFTypeRef] {
            if let d = IOPSGetPowerSourceDescription(s, f)?.takeUnretainedValue() as? [String: Any],
                d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            {
                return (d[kIOPSCurrentCapacityKey] as? Int, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
            }
        }
        return (nil, true)
    }
    private func gpu() -> Int? {
        var it: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &it) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(it) }
        var maior: Int?
        while case let s = IOIteratorNext(it), s != 0 {
            if let d = IORegistryEntryCreateCFProperty(s, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
                as? [String: Any], let u = d["Device Utilization %"] as? Int
            {
                maior = max(maior ?? 0, u)
            }
            IOObjectRelease(s)
        }
        return maior
    }

    private typealias Responsavel = @convention(c) (pid_t) -> pid_t
    private static let responsavel: Responsavel? = dlsym(
        UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid"
    ).map { unsafeBitCast($0, to: Responsavel.self) }

    /// Soma a memória de cada app com a dos processos ajudantes dele.
    public static func appsPorMemoria(_ quantos: Int = 6) -> [UsoDeApp] {
        var soma: [pid_t: Int64] = [:]
        for p in Processos.pids() { let b = Int64(cs_proc_footprint(p)); if b > 0 { soma[responsavel?(p) ?? p, default: 0] += b } }
        return NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != getpid() && $0.bundleIdentifier != "com.apple.finder"
        }
        .map { UsoDeApp(id: $0.processIdentifier, nome: $0.localizedName ?? "?", bytes: soma[$0.processIdentifier] ?? 0) }
        .filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }.prefix(quantos).map { $0 }
    }
}
