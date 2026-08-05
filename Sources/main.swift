import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    private let reader = TemperatureReader()
    /// The SMC is polled here so the first read, which enumerates every key, cannot stall the menu bar.
    private let queue = DispatchQueue(label: "cputemp.sensors")

    private let interval: TimeInterval = 3

    private let cpuMenuItem = NSMenuItem(title: "CPU: …", action: nil, keyEquivalent: "")
    private let gpuMenuItem = NSMenuItem(title: "GPU: …", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu bar only, no Dock icon

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        statusItem.button?.title = "…"

        let menu = NSMenu()
        menu.addItem(cpuMenuItem)
        menu.addItem(gpuMenuItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        statusItem.menu = menu

        refresh()
        let timer = Timer(timeInterval: interval, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common) // keep ticking while the menu is open
        self.timer = timer
    }

    @objc private func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            let readings = self.reader.read()
            DispatchQueue.main.async { self.apply(readings) }
        }
    }

    private func apply(_ readings: TemperatureReader.Readings) {
        let title = NSMutableAttributedString()
        title.append(reading("C", readings.cpu))
        title.append(NSAttributedString(string: "  "))
        title.append(reading("G", readings.gpu))
        statusItem.button?.attributedTitle = title

        cpuMenuItem.title = "CPU: " + format(readings.cpu)
        gpuMenuItem.title = "GPU: " + format(readings.gpu)
    }

    /// A dimmed, undersized letter followed by the temperature — enough to tell the two
    /// apart without the labels competing with the numbers.
    ///
    /// The colours are the semantic ones on purpose: the menu bar inverts them for us in
    /// dark mode and while the menu is open. Hardcoded colours would go unreadable there.
    private func reading(_ label: String, _ value: Double?) -> NSAttributedString {
        let text = NSMutableAttributedString(string: label + "\u{2009}", attributes: [
            .font: NSFont.systemFont(ofSize: 9, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        text.append(NSAttributedString(string: value.map { "\(Int($0.rounded()))°" } ?? "—", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ]))
        return text
    }

    private func format(_ value: Double?) -> String {
        value.map { String(format: "%.1f °C", $0) } ?? "n/a"
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

// `--dump` prints every sensor we found, to sanity-check the numbers from a terminal.
if CommandLine.arguments.contains("--dump") {
    let readings = TemperatureReader().dump().sorted { $0.name < $1.name }
    for (name, value) in readings {
        print(name.padding(toLength: 6, withPad: " ", startingAt: 0) + String(format: "%7.2f °C", value))
    }
    print("\n\(readings.count) sensors")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
