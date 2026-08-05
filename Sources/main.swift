import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?

    private let reader = TemperatureReader()
    /// The SMC is polled here so the first read, which enumerates every key, cannot stall the menu bar.
    private let queue = DispatchQueue(label: "cputemp.sensors")

    private let interval: TimeInterval = 3

    private let cpuMenuItem = NSMenuItem(title: "CPU: …", action: nil, keyEquivalent: "")
    private let gpuMenuItem = NSMenuItem(title: "GPU: …", action: nil, keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Запускать при входе", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory) // menu bar only, no Dock icon

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        statusItem.button?.title = "…"

        let menu = NSMenu()
        menu.addItem(cpuMenuItem)
        menu.addItem(gpuMenuItem)
        menu.addItem(.separator())
        loginItem.target = self
        loginItem.action = #selector(toggleLaunchAtLogin)
        menu.addItem(loginItem)
        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Выйти", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        menu.delegate = self
        statusItem.menu = menu

        syncLoginItem()
        refresh()
        let timer = Timer(timeInterval: interval, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
        timer.tolerance = interval / 4
        RunLoop.main.add(timer, forMode: .common) // keep ticking while the menu is open
        self.timer = timer
    }

    // MARK: - Launch at login

    @objc private func toggleLaunchAtLogin() {
        do {
            switch SMAppService.mainApp.status {
            case .enabled:
                try SMAppService.mainApp.unregister()
            case .requiresApproval:
                // Registered, but the user switched it off in System Settings; only they
                // can switch it back, so take them there.
                SMAppService.openSystemSettingsLoginItems()
            default:
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Не удалось изменить автозапуск"
            alert.informativeText = """
                \(error.localizedDescription)

                Обычно помогает перенести CPUTemp в папку «Программы» и открыть заново.
                """
            alert.alertStyle = .warning
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        syncLoginItem()
    }

    private func syncLoginItem() {
        let status = SMAppService.mainApp.status
        loginItem.state = status == .enabled ? .on : .off
        // Left as a plain unchecked box, "requires approval" looks like a broken button.
        loginItem.title = status == .requiresApproval
            ? "Запускать при входе — включить в Настройках"
            : "Запускать при входе"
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

extension AppDelegate: NSMenuDelegate {
    /// The user can flip the login item in System Settings behind our back.
    func menuWillOpen(_ menu: NSMenu) { syncLoginItem() }
}

// Terminal entry points, so the Makefile and the README can drive the app without
// anyone having to click through menus.
func describe(_ status: SMAppService.Status) -> String {
    switch status {
    case .enabled: return "включён"
    case .notRegistered: return "выключен"
    case .requiresApproval: return "ждёт разрешения в Системных настройках → Элементы входа"
    case .notFound: return "не найден (приложение перемещали?)"
    @unknown default: return "неизвестно (\(status.rawValue))"
    }
}

switch CommandLine.arguments.dropFirst().first {
case "--dump": // every sensor we found, to sanity-check the numbers
    let readings = TemperatureReader().dump().sorted { $0.name < $1.name }
    for (name, value) in readings {
        print(name.padding(toLength: 6, withPad: " ", startingAt: 0) + String(format: "%7.2f °C", value))
    }
    print("\n\(readings.count) sensors")
    exit(0)

case "--login-item": // same switch as the menu item, scriptable
    let action = CommandLine.arguments.dropFirst(2).first ?? "status"
    do {
        switch action {
        case "on": try SMAppService.mainApp.register()
        case "off": try SMAppService.mainApp.unregister()
        case "status": break
        default:
            print("использование: CPUTemp --login-item [status|on|off]")
            exit(2)
        }
    } catch {
        print("не удалось: \(error.localizedDescription)")
        exit(1)
    }
    print("Автозапуск: \(describe(SMAppService.mainApp.status))")
    exit(0)

default:
    break
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
