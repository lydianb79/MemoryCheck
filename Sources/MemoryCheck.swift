import SwiftUI
import Darwin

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

// MARK: - Model

@MainActor
final class MemoryModel: ObservableObject {
    @Published var snap = MemorySnapshot.sample()
    @Published var cpu = CPUUsage()
    private let cpuSampler = CPUSampler()
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.snap = MemorySnapshot.sample()
                self.cpu = self.cpuSampler.sample()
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
