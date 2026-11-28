import AppKit
import QuartzCore

/// Measures frame pacing during panel animations, only when launched with
/// `MINK_FRAME_PROBE=1`. It records the timestamps of the display link on the panel's
/// screen and prints the intervals, so dropped frames and the real refresh rate show up
/// without Instruments. Off by default: no display link runs in normal use.
@MainActor
final class FrameProbe: NSObject {
    static let enabled = ProcessInfo.processInfo.environment["MINK_FRAME_PROBE"] == "1"
    private var link: CADisplayLink?
    private var stamps: [CFTimeInterval] = []
    private var label = ""
    private var expected: CFTimeInterval = 1.0 / 60

    func begin(_ view: NSView?, label: String) {
        guard Self.enabled, let view else { return }
        end()
        self.label = label
        stamps = []
        let l = view.displayLink(target: self, selector: #selector(tick(_:)))
        l.add(to: .main, forMode: .common)
        link = l
    }

    @objc private func tick(_ l: CADisplayLink) {
        stamps.append(l.timestamp)
        expected = l.targetTimestamp - l.timestamp
    }

    func end() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        guard stamps.count > 2 else { return }
        let gaps = zip(stamps.dropFirst(), stamps).map { $0 - $1 }
        let mean = gaps.reduce(0, +) / Double(gaps.count)
        let worst = gaps.max() ?? 0
        let dropped = gaps.filter { $0 > expected * 1.5 }.count
        let line = String(format: "[frames] %@: %d frames over %.0f ms, mean %.2f ms (%.0f fps), worst %.2f ms, refresh %.0f Hz, late frames %d\n",
                          label, gaps.count, (stamps.last! - stamps.first!) * 1000, mean * 1000, 1 / mean, worst * 1000, 1 / expected, dropped)
        FileHandle.standardError.write(Data(line.utf8))
    }
}
