import Cocoa

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var eventTap: EventTap!

    func applicationDidFinishLaunching(_ notification: Notification) {
        checkAccessibilityAndShow()
        setupMenuBar()
        eventTap = EventTap()
        eventTap.start()
    }

    private func checkAccessibilityAndShow() {
        // Temporarily become a regular app so alerts appear in front
        app.setActivationPolicy(.regular)

        if AXIsProcessTrusted() {
            let alert = NSAlert()
            alert.messageText = "Flingdows is ready!"
            alert.informativeText = """
            Drag any window and release it with speed — it will keep gliding with inertia, gradually slowing down. If it reaches a screen edge, it will overshoot slightly and elastically pull back into view.

            Look for the "FD" icon in your menu bar to adjust settings or quit.
            """
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Let's Go!")
            alert.runModal()
        } else {
            let alert = NSAlert()
            alert.messageText = "Flingdows needs Accessibility permission"
            alert.informativeText = """
            To move windows, Flingdows needs Accessibility access.

            1. Open System Settings > Privacy & Security > Accessibility
            2. Click + and add Flingdows.app
            3. Make sure the toggle is ON
            4. Quit and relaunch Flingdows

            IMPORTANT: Always launch Flingdows by double-clicking the app or using 'open Flingdows.app' from Terminal. Do NOT run the binary directly.
            """
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Continue Anyway")

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
        }

        app.setActivationPolicy(.accessory)
    }

    private var sliderItems: [String: SliderMenuItem] = [:]

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.title = "FD"
            button.font = NSFont.boldSystemFont(ofSize: 12)
        }

        let menu = NSMenu()
        menu.autoenablesItems = false

        let toggleItem = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled(_:)), keyEquivalent: "")
        toggleItem.target = self
        toggleItem.state = .on
        menu.addItem(toggleItem)

        // Grab Anywhere: which modifier lets you fling a window from any point on its body,
        // not just the title bar. Off keeps the default title-bar-only behavior.
        let grabItem = NSMenuItem(title: "Grab Anywhere", action: nil, keyEquivalent: "")
        let grabMenu = NSMenu()
        for mod in FlingModifier.allCases {
            let modItem = NSMenuItem(title: mod.label, action: #selector(setGrabModifier(_:)), keyEquivalent: "")
            modItem.target = self
            modItem.representedObject = mod.rawValue
            modItem.state = (Settings.shared.grabModifier == mod) ? .on : .off
            grabMenu.addItem(modItem)
        }
        grabItem.submenu = grabMenu
        menu.addItem(grabItem)

        menu.addItem(NSMenuItem.separator())

        // Settings header
        let header = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        // Add a slider for each tunable parameter
        for param in Settings.all {
            let item = SliderMenuItem(param: param)
            sliderItems[param.key] = item
            menu.addItem(item)
        }

        menu.addItem(NSMenuItem.separator())

        let resetItem = NSMenuItem(title: "Reset to Defaults", action: #selector(resetDefaults(_:)), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(NSMenuItem.separator())

        let aboutItem = NSMenuItem(title: "Made by ogbuilds", action: #selector(openOgbuilds(_:)), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let xItem = NSMenuItem(title: "@ogbuilds on X", action: #selector(openOgbuildsX(_:)), keyEquivalent: "")
        xItem.target = self
        menu.addItem(xItem)

        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit Flingdows", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        statusItem.menu = menu
    }

    @objc private func openOgbuilds(_ sender: NSMenuItem) {
        NSWorkspace.shared.open(URL(string: "https://ogbuilds.app")!)
    }

    @objc private func openOgbuildsX(_ sender: NSMenuItem) {
        NSWorkspace.shared.open(URL(string: "https://x.com/ogbuilds")!)
    }

    @objc private func toggleEnabled(_ sender: NSMenuItem) {
        let nowEnabled = sender.state != .on
        sender.state = nowEnabled ? .on : .off
        eventTap.isEnabled = nowEnabled
    }

    @objc private func setGrabModifier(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mod = FlingModifier(rawValue: raw) else { return }
        Settings.shared.grabModifier = mod
        for item in sender.menu?.items ?? [] {
            item.state = (item.representedObject as? String == raw) ? .on : .off
        }
    }

    @objc private func resetDefaults(_ sender: NSMenuItem) {
        Settings.shared.reset()
        for (_, item) in sliderItems {
            item.refresh()
        }
    }
}

// MARK: - Slider menu item

class SliderMenuItem: NSMenuItem {
    private let param: Settings.Param
    private let slider: NSSlider
    private let valueLabel: NSTextField

    init(param: Settings.Param) {
        self.param = param
        self.slider = NSSlider()
        self.valueLabel = NSTextField(labelWithString: "")
        super.init(title: "", action: nil, keyEquivalent: "")

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 44))

        let label = NSTextField(labelWithString: param.label)
        label.font = NSFont.systemFont(ofSize: 12)
        label.frame = NSRect(x: 16, y: 24, width: 140, height: 16)
        container.addSubview(label)

        valueLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        valueLabel.alignment = .right
        valueLabel.frame = NSRect(x: 170, y: 24, width: 56, height: 16)
        container.addSubview(valueLabel)

        slider.minValue = param.min
        slider.maxValue = param.max
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderChanged(_:))
        slider.frame = NSRect(x: 16, y: 4, width: 208, height: 20)
        container.addSubview(slider)

        self.view = container
        refresh()
    }

    required init(coder: NSCoder) { fatalError() }

    func refresh() {
        let val = Settings.shared.value(for: param)
        slider.doubleValue = val
        updateLabel(val)
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        let val = sender.doubleValue
        Settings.shared.set(val, for: param)
        updateLabel(val)
    }

    private func updateLabel(_ val: Double) {
        if param.max >= 10 {
            valueLabel.stringValue = String(format: "%.0f", val)
        } else {
            valueLabel.stringValue = String(format: "%.2f", val)
        }
    }
}

setbuf(stdout, nil)  // unbuffered so [Flingdows] logs flush live when redirected to a file
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
