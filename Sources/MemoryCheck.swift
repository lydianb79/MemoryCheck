import SwiftUI
import Darwin
import Metal

// MARK: - Memory sampling

struct MemorySnapshot {
    var total: UInt64 = 0
    var available: UInt64 = 0   // effective free: total - (app + wired + compressed)
    var app: UInt64 = 0
    var wired: UInt64 = 0
    var compressed: UInt64 = 0
    var cached: UInt64 = 0      // file-backed + purgeable, reclaimable
    var free: UInt64 = 0
    var swapUsed: UInt64 = 0
    var pressure: Int = 1       // 1 normal, 2 warning, 4 critical

    var availableFraction: Double { total == 0 ? 0 : Double(available) / Double(total) }

    static func sample() -> MemorySnapshot {
        var s = MemorySnapshot()
        s.total = ProcessInfo.processInfo.physicalMemory

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return s }

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let p = UInt64(pageSize)

        // Same accounting Activity Monitor uses for "Memory Used".
        let anon = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        s.app = (anon > purgeable ? anon - purgeable : 0) * p
        s.wired = UInt64(stats.wire_count) * p
        s.compressed = UInt64(stats.compressor_page_count) * p
        s.cached = (UInt64(stats.external_page_count) + purgeable) * p
        s.free = UInt64(stats.free_count) * p

        let used = s.app + s.wired + s.compressed
        s.available = s.total > used ? s.total - used : 0

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            s.swapUsed = swap.xsu_used
        }

        var level: Int32 = 1
        var levelSize = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &levelSize, nil, 0) == 0 {
            s.pressure = Int(level)
        }
        return s
    }
}

// MARK: - CPU sampling

struct CPUUsage {
    var user: Double = 0    // 0...1, across all cores
    var system: Double = 0
    var total: Double { user + system }
}

/// Measures total CPU load from the change in tick counters between calls.
final class CPUSampler {
    private var prev: [UInt64]?

    private static func ticks() -> [UInt64]? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks // (user, system, idle, nice)
        return [UInt64(t.0), UInt64(t.1), UInt64(t.2), UInt64(t.3)]
    }

    init() { prev = Self.ticks() }

    func sample() -> CPUUsage {
        guard let now = Self.ticks(), let old = prev else { return CPUUsage() }
        prev = now
        let d = zip(now, old).map { $0 &- $1 }
        let all = Double(d.reduce(0, +))
        guard all > 0 else { return CPUUsage() }
        return CPUUsage(user: Double(d[0] + d[3]) / all, system: Double(d[1]) / all)
    }
}

func pct(_ v: Double) -> String { String(format: "%.0f%%", v * 100) }

/// Left-pads with figure spaces (same width as a digit) so the menu bar item keeps a constant width.
func padded(_ s: String, to width: Int) -> String {
    String(repeating: "\u{2007}", count: max(0, width - s.count)) + s
}

func fmt(_ bytes: UInt64) -> String {
    String(format: "%.1f GB", Double(bytes) / 1_073_741_824)
}

// MARK: - GPU memory limit (iogpu.wired_limit_mb)

/// How much unified memory the GPU may use. Local AI models (Ollama, LM Studio, MLX)
/// run on the GPU, so this caps the model size. 0 means "macOS default".
enum GPULimit {
    static let key = "iogpu.wired_limit_mb"
    private static let savedKey = "originalGPULimitMB"

    /// Current sysctl value in MB (0 = default), or nil if unavailable (e.g. Intel Mac).
    static func currentMB() -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(key, &value, &size, nil, 0) == 0 else { return nil }
        return size == 4 ? Int(Int32(truncatingIfNeeded: value)) : Int(value)
    }

    /// The limit macOS applies when the sysctl is 0 (about 2/3 of RAM on 16-24 GB Macs).
    static let defaultBytes: UInt64 = MTLCreateSystemDefaultDevice()?.recommendedMaxWorkingSetSize ?? 0

    /// Raised limit: leave 3 GB for macOS itself (16 GB Mac -> 13312 MB, 24 GB -> 21504 MB).
    /// The default is already ~74% of RAM, so leaving more than this gains little.
    static var boostMB: Int {
        let totalMB = Int(ProcessInfo.processInfo.physicalMemory / 1_048_576)
        return max(totalMB - 3072, totalMB / 2)
    }

    /// The value to go back to when switching the boost off.
    static var originalMB: Int {
        get { UserDefaults.standard.integer(forKey: savedKey) }  // 0 if never saved
        set { UserDefaults.standard.set(newValue, forKey: savedKey) }
    }

    /// Runs sysctl as root via the standard macOS administrator password prompt.
    static func set(_ mb: Int) -> String? {
        let cmd = "/usr/sbin/sysctl \(key)=\(mb)"
        let source = "do shell script \"\(cmd)\" with administrator privileges"
        var err: NSDictionary?
        NSApp.activate(ignoringOtherApps: true)
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        guard let err else { return nil }
        if (err[NSAppleScript.errorNumber] as? Int) == -128 { return "Cancelled" }
        return err[NSAppleScript.errorMessage] as? String ?? "Could not change the limit"
    }
}

// MARK: - Model

@MainActor
final class MemoryModel: ObservableObject {
    @Published var snap = MemorySnapshot.sample()
    @Published var cpu = CPUUsage()
    @Published var gpuLimitMB = GPULimit.currentMB()
    @Published var gpuError: String?
    private let cpuSampler = CPUSampler()

    var gpuBoosted: Bool {
        guard let mb = gpuLimitMB else { return false }
        return mb != GPULimit.originalMB
    }

    /// Effective GPU limit in bytes, whether default or raised.
    var gpuLimitBytes: UInt64 {
        guard let mb = gpuLimitMB, mb > 0 else { return GPULimit.defaultBytes }
        return UInt64(mb) * 1_048_576
    }

    func setGPUBoost(_ on: Bool) {
        gpuError = nil
        if on {
            // Remember what it was (usually 0 = default) so we can switch back exactly.
            if !gpuBoosted { GPULimit.originalMB = gpuLimitMB ?? 0 }
            gpuError = GPULimit.set(GPULimit.boostMB)
        } else {
            gpuError = GPULimit.set(GPULimit.originalMB)
        }
        gpuLimitMB = GPULimit.currentMB()
    }
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.snap = MemorySnapshot.sample()
                self.cpu = self.cpuSampler.sample()
                self.gpuLimitMB = GPULimit.currentMB()  // picks up changes made elsewhere / after reboot
            }
        }
    }

    var pressureColor: Color {
        switch snap.pressure {
        case 4: return .red
        case 2: return .yellow
        default: return .green
        }
    }

    var pressureLabel: String {
        switch snap.pressure {
        case 4: return "Critical"
        case 2: return "Warning"
        default: return "Normal"
        }
    }
}

// MARK: - UI

struct DetailView: View {
    @ObservedObject var model: MemoryModel

    var body: some View {
        let s = model.snap
        VStack(alignment: .leading, spacing: 10) {
            Text("Effective free memory").font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(fmt(s.available)).font(.system(size: 30, weight: .semibold, design: .rounded))
                Text("of \(fmt(s.total))").foregroundStyle(.secondary)
            }
            ProgressView(value: 1 - s.availableFraction)
                .tint(model.pressureColor)

            Divider()
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                row("App memory", s.app)
                row("Wired", s.wired)
                row("Compressed", s.compressed)
                row("Cached files", s.cached)
                row("Truly free", s.free)
                row("Swap used", s.swapUsed)
                GridRow {
                    Text("Pressure").foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Circle().fill(model.pressureColor).frame(width: 8, height: 8)
                        Text(model.pressureLabel)
                    }
                }
            }
            .font(.callout)

            Divider()
            Text("Total CPU").font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text(pct(model.cpu.total)).font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("user \(pct(model.cpu.user)) · system \(pct(model.cpu.system))")
                    .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value: min(model.cpu.total, 1))
                .tint(model.cpu.total > 0.8 ? .red : model.cpu.total > 0.5 ? .yellow : .blue)

            if model.gpuLimitMB != nil {
                Divider()
                Text("GPU memory for AI models").font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Text(fmt(model.gpuLimitBytes)).font(.system(size: 22, weight: .semibold, design: .rounded))
                    Text(model.gpuBoosted ? "raised" : "macOS default").foregroundStyle(.secondary)
                }
                Toggle(isOn: Binding(get: { model.gpuBoosted }, set: { model.setGPUBoost($0) })) {
                    Text("Raise to \(fmt(UInt64(GPULimit.boostMB) * 1_048_576))")
                }
                .toggleStyle(.switch)
                Text(model.gpuBoosted
                     ? "Reload your model to use the extra room. Switch off to restore the previous limit."
                     : "Asks for your password. Resets on restart.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let err = model.gpuError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }

            Divider()
            Button("Quit MemoryCheck") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(14)
        .frame(width: 260)
    }

    private func row(_ label: String, _ v: UInt64) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(fmt(v)).monospacedDigit()
        }
    }
}

/// The menu bar strips font features from text labels, so draw the label into a
/// template image with tabular digits: the width then never changes.
@MainActor
func menuBarImage(_ model: MemoryModel) -> NSImage {
    let text = "\(padded(fmt(model.snap.available), to: 7)) · CPU \(padded(pct(model.cpu.total), to: 4))"
    let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    let attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.black])
    let cfg = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize, weight: .regular)
    let symbol = NSImage(systemSymbolName: "memorychip", accessibilityDescription: nil)?
        .withSymbolConfiguration(cfg)

    let textSize = attr.size()
    let symSize = symbol?.size ?? .zero
    let gap: CGFloat = 4
    let h: CGFloat = 18
    let size = NSSize(width: ceil(symSize.width + gap + textSize.width), height: h)

    let img = NSImage(size: size, flipped: false) { _ in
        symbol?.draw(in: NSRect(x: 0, y: (h - symSize.height) / 2, width: symSize.width, height: symSize.height))
        attr.draw(at: NSPoint(x: symSize.width + gap, y: (h - textSize.height) / 2))
        return true
    }
    img.isTemplate = true
    img.accessibilityDescription = text
    return img
}

@main
struct MemoryCheckApp: App {
    @StateObject private var model = MemoryModel()

    var body: some Scene {
        MenuBarExtra {
            DetailView(model: model)
        } label: {
            Image(nsImage: menuBarImage(model))
        }
        .menuBarExtraStyle(.window)
    }
}
