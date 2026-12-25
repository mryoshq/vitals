import Cocoa
import Kit

class ApplicationSettings: NSStackView, NSTextFieldDelegate {
    private var temperatureUnitsValue: String {
        get { Store.shared.string(key: "temperature_units", defaultValue: "system") }
        set { Store.shared.set(key: "temperature_units", value: newValue) }
    }

    private var combinedModulesState: Bool {
        get { Store.shared.bool(key: "CombinedModules", defaultValue: false) }
        set { Store.shared.set(key: "CombinedModules", value: newValue) }
    }
    private var combinedModulesSpacing: String {
        get { Store.shared.string(key: "CombinedModules_spacing", defaultValue: "none") }
        set { Store.shared.set(key: "CombinedModules_spacing", value: newValue) }
    }
    private var combinedModulesSeparator: Bool {
        get { Store.shared.bool(key: "CombinedModules_separator", defaultValue: false) }
        set { Store.shared.set(key: "CombinedModules_separator", value: newValue) }
    }
    private var combinedModulesPopup: Bool {
        get { Store.shared.bool(key: "CombinedModules_popup", defaultValue: true) }
        set { Store.shared.set(key: "CombinedModules_popup", value: newValue) }
    }
    private var combinedModulesAlternateDetails: Bool {
        get { Store.shared.bool(key: "CombinedModules_alternateDetails", defaultValue: true) }
        set { Store.shared.set(key: "CombinedModules_alternateDetails", value: newValue) }
    }
    private var combinedModulesModifierKeys: [UInt16] {
        get { Store.shared.array(key: "CombinedModules_modifierKeys", defaultValue: [58]) as? [UInt16] ?? [58] }
        set { Store.shared.set(key: "CombinedModules_modifierKeys", value: newValue) }
    }

    private var keepMenuBarPosition: Bool {
        get { Store.shared.bool(key: "keep_menubar_positions", defaultValue: false) }
        set { Store.shared.set(key: "keep_menubar_positions", value: newValue) }
    }

    private var keepNotifications: Bool {
        get { Store.shared.bool(key: "keep_notifications", defaultValue: false) }
        set { Store.shared.set(key: "keep_notifications", value: newValue) }
    }

    private var startAtLoginBtn: NSSwitch?
    private var combinedModulesView: PreferencesSection?
    private var relaySection: PreferencesSection?
    private var relayEnabledSwitch: NSSwitch?
    private var relayHostField: NSTextField?
    private var relayURLField: NSTextField?
    private var relayTokenField: NSSecureTextField?
    private var relayRemoteSwitch: NSSwitch?
    private var fanBatteryQuietSwitch: NSSwitch?
    private var relayTestButton: NSButton?
    private var fanHelperView: PreferencesSection?
    private let moduleSelector: ModuleSelectorView = ModuleSelectorView()

    private var CPUeButton: NSButton?
    private var CPUpButton: NSButton?
    private var CPUsButton: NSButton?
    private var GPUButton: NSButton?

    private var CPUeTest: CPUStressTest = CPUStressTest(type: .efficiency)
    private var CPUpTest: CPUStressTest = CPUStressTest(type: .performance)
    private var CPUsTest: CPUStressTest = CPUStressTest(type: .super)
    private var GPUTest: GPUStressTest? = GPUStressTest()

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: Constants.Settings.width, height: Constants.Settings.height))
        self.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = ScrollableStackView(orientation: .vertical)
        scrollView.stackView.edgeInsets = NSEdgeInsets(
            top: 0,
            left: Constants.Settings.margin,
            bottom: Constants.Settings.margin,
            right: Constants.Settings.margin
        )
        scrollView.stackView.spacing = Constants.Settings.margin

        scrollView.stackView.addArrangedSubview(self.informationView())

        self.startAtLoginBtn = self.switchView(
            action: #selector(self.toggleLaunchAtLogin),
            state: LaunchAtLogin.isEnabled
        )

        scrollView.stackView.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Temperature"), component: self.selectView(
                action: #selector(self.toggleTemperatureUnits),
                items: TemperatureUnits,
                selected: self.temperatureUnitsValue
            )),
            PreferencesRow(localizedString("Show icon in dock"), component: self.switchView(
                action: #selector(self.toggleDock),
                state: Store.shared.bool(key: "dockIcon", defaultValue: false)
            )),
            PreferencesRow(localizedString("Start at login"), component: self.startAtLoginBtn!),
            PreferencesRow(localizedString("Keep the menubar items position"), component: self.switchView(
                action: #selector(self.toggleMenuBarPosition),
                state: self.keepMenuBarPosition
            )),
            PreferencesRow(localizedString("Keep notifications after recovery"), component: self.switchView(
                action: #selector(self.toggleKeepNotifications),
                state: self.keepNotifications
            ))
        ]))

        self.combinedModulesView = PreferencesSection([
            PreferencesRow(localizedString("Combined modules"), component: self.switchView(
                action: #selector(self.toggleCombinedModules),
                state: self.combinedModulesState
            )),
            PreferencesRow(localizedString("Menu bar"), component: self.selectView(
                action: #selector(self.toggleCombinedModulesWidget),
                items: CombinedModulesWidget.all,
                selected: CombinedModulesWidget.current.rawValue
            )),
            PreferencesRow(component: self.moduleSelector),
            PreferencesRow(localizedString("Spacing"), component: self.selectView(
                action: #selector(self.toggleCombinedModulesSpacing),
                items: CombinedModulesSpacings,
                selected: self.combinedModulesSpacing
            )),
            PreferencesRow(localizedString("Separator"), component: self.switchView(
                action: #selector(self.toggleCombinedModulesSeparator),
                state: self.combinedModulesSeparator
            )),
            PreferencesRow(localizedString("Combined details"), component: self.switchView(
                action: #selector(self.toggleCombinedModulesPopup),
                state: self.combinedModulesPopup
            )),
            PreferencesRow(localizedString("Alternate details on click"), component: self.switchView(
                action: #selector(self.toggleCombinedModulesAlternateDetails),
                state: self.combinedModulesAlternateDetails
            )),
            PreferencesRow(localizedString("Keyboard shortcut"), localizedString("Hold Option or Shift, or both."), component: KeyboardShartcutView(
                callback: self.setCombinedModulesModifierKeys,
                value: self.combinedModulesModifierKeys,
                modifierKeys: [58, 60]
            ))
        ])
        scrollView.stackView.addArrangedSubview(self.combinedModulesView!)
        self.updateCombinedModulesSettings()

        let relayEnabledSwitch = self.switchView(
            action: #selector(self.toggleRelayEnabled(_:)),
            state: RelayBridge.shared.enabled
        )
        let relayHostField = self.makeRelayTextField(
            value: RelayBridge.shared.hostName,
            placeholder: "MacBook Pro (optional)",
            action: #selector(self.commitRelayFields)
        )
        let relayURLField = self.makeRelayTextField(
            value: RelayBridge.shared.relayURL,
            placeholder: "https://your-server.ts.net",
            action: #selector(self.commitRelayFields)
        )
        let relayTokenField = self.makeRelaySecureField(
            value: RelayBridge.shared.ingestToken,
            placeholder: "VITALS_INGEST_TOKEN",
            action: #selector(self.commitRelayFields)
        )
        let relayRemoteSwitch = self.switchView(
            action: #selector(self.toggleRelayRemoteControl(_:)),
            state: RelayBridge.shared.remoteControlEnabled
        )
        relayRemoteSwitch.toolTip = "Off by default. Requires Vitals fan helper on this Mac and VITALS_CONTROL_TOKEN on the relay server."
        let fanBatteryQuietSwitch = self.switchView(
            action: #selector(self.toggleFanBatteryQuiet(_:)),
            state: Store.shared.bool(key: "fan_quiet_on_battery", defaultValue: false)
        )
        fanBatteryQuietSwitch.toolTip = "Automatically switches active fan curves to quiet macOS Auto on battery, then restores Curve when plugged back in."
        let relayTestButton = self.buttonView(#selector(self.testRelayPush(_:)), text: "Test Push")

        self.relayEnabledSwitch = relayEnabledSwitch
        self.relayHostField = relayHostField
        self.relayURLField = relayURLField
        self.relayTokenField = relayTokenField
        self.relayRemoteSwitch = relayRemoteSwitch
        self.fanBatteryQuietSwitch = fanBatteryQuietSwitch
        self.relayTestButton = relayTestButton

        let relaySection = PreferencesSection(
            title: "Tailscale Relay & Fan Automation",
            subtitle: RelayBridge.shared.statusMessage,
            [
                PreferencesRow("Enable live relay", "Pushes stats + top processes every 3s on AC (10s on battery)", component: relayEnabledSwitch),
                PreferencesRow("Display name", component: relayHostField),
                PreferencesRow("Relay URL", component: relayURLField),
                PreferencesRow("Ingest token", component: relayTokenField),
                PreferencesRow("Allow remote fan control", "Auto / Curve / Turbo presets (off by default)", component: relayRemoteSwitch),
                PreferencesRow("Quiet fans on battery", "Switch Curve to Auto on battery and restore on AC power", component: fanBatteryQuietSwitch),
                PreferencesRow("Connection check", component: relayTestButton)
            ]
        )
        self.relaySection = relaySection
        scrollView.stackView.addArrangedSubview(relaySection)

        scrollView.stackView.addArrangedSubview(PreferencesSection(title: localizedString("Settings"), [
            PreferencesRow(
                localizedString("Export settings"),
                component: self.buttonView(#selector(self.exportSettings), text: localizedString("Save"))
            ),
            PreferencesRow(
                localizedString("Import settings"),
                component: self.buttonView(#selector(self.importSettings), text: localizedString("Choose file"))
            ),
            PreferencesRow(
                localizedString("Reset settings"),
                component: self.buttonView(#selector(self.resetSettings), text: localizedString("Reset"))
            )
        ]))

        self.fanHelperView = PreferencesSection([
            PreferencesRow(
                localizedString("Uninstall fan helper"),
                component: self.buttonView(#selector(self.uninstallHelper(_:)), text: localizedString("Uninstall"))
            )
        ])
        scrollView.stackView.addArrangedSubview(self.fanHelperView!)

        self.addArrangedSubview(scrollView)

        let CPUeButton = self.buttonView(#selector(self.toggleCPUeStressTest), text: localizedString("Run"))
        let CPUpButton = self.buttonView(#selector(self.toggleCPUpStressTest), text: localizedString("Run"))
        let CPUsButton = self.buttonView(#selector(self.toggleCPUsStressTest), text: localizedString("Run"))
        let GPUButton = self.buttonView(#selector(self.toggleGPUStressTest), text: localizedString("Run"))

        self.CPUeButton = CPUeButton
        self.CPUpButton = CPUpButton
        self.CPUsButton = CPUsButton
        self.GPUButton = GPUButton

        let cpu = SystemKit.shared.device.info.cpu
        var tests: [PreferencesRow] = []
        if (cpu?.eCores ?? 0) > 0 {
            tests.append(PreferencesRow(localizedString("Efficiency cores"), component: CPUeButton))
        }
        if (cpu?.pCores ?? 1) > 0 {
            tests.append(PreferencesRow(localizedString("Performance cores"), component: CPUpButton))
        }
        if (cpu?.sCores ?? 0) > 0 {
            tests.append(PreferencesRow(localizedString("Super cores"), component: CPUsButton))
        }
        if self.GPUTest != nil {
            tests.append(PreferencesRow(localizedString("GPU"), component: GPUButton))
        }

        #if arch(arm64)
        scrollView.stackView.addArrangedSubview(PreferencesSection(title: localizedString("Stress tests"), tests))
        #endif

        NotificationCenter.default.addObserver(self, selector: #selector(self.toggleUninstallHelperButton), name: .fanHelperState, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.handleRelayStatusChanged(_:)), name: .relayStatusChanged, object: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self, name: .fanHelperState, object: nil)
        NotificationCenter.default.removeObserver(self, name: .relayStatusChanged, object: nil)
    }

    internal func viewWillAppear() {
        self.startAtLoginBtn?.state = LaunchAtLogin.isEnabled ? .on : .off
        self.fanHelperView?.isHidden = !SMCHelper.shared.isInstalled
        self.relayEnabledSwitch?.state = RelayBridge.shared.enabled ? .on : .off
        self.relayHostField?.stringValue = RelayBridge.shared.hostName
        self.relayURLField?.stringValue = RelayBridge.shared.relayURL
        self.relayTokenField?.stringValue = RelayBridge.shared.ingestToken
        self.relayRemoteSwitch?.state = RelayBridge.shared.remoteControlEnabled ? .on : .off
        self.fanBatteryQuietSwitch?.state = Store.shared.bool(key: "fan_quiet_on_battery", defaultValue: false) ? .on : .off
        self.relaySection?.setSubtitle(RelayBridge.shared.statusMessage)
    }

    private func informationView() -> NSView {
        let view = NSStackView()
        view.heightAnchor.constraint(equalToConstant: 190).isActive = true
        view.orientation = .vertical
        view.distribution = .fill
        view.alignment = .centerY
        view.spacing = 0

        let container: NSGridView = NSGridView()
        container.heightAnchor.constraint(equalToConstant: 165).isActive = true
        container.rowSpacing = 2
        container.yPlacement = .center
        container.xPlacement = .center

        let appIcon = NSApp.applicationIconImage
            ?? NSImage(systemSymbolName: "waveform.path.ecg.rectangle.fill", accessibilityDescription: "Vitals")
            ?? NSImage()
        let iconView = NSImageView(image: appIcon)
        iconView.widthAnchor.constraint(equalToConstant: 84).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 84).isActive = true

        let appName: NSTextField = TextView(frame: NSRect(x: 0, y: 0, width: view.frame.width, height: 24))
        appName.alignment = .center
        appName.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
        appName.stringValue = "Vitals"
        appName.isSelectable = true

        let versionNumber = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
        let buildNumber = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "1"

        let appVersion: NSTextField = TextView(frame: NSRect(x: 0, y: 0, width: view.frame.width, height: 16))
        appVersion.alignment = .center
        appVersion.font = NSFont.systemFont(ofSize: 12, weight: .regular)
        appVersion.textColor = .secondaryLabelColor
        appVersion.stringValue = "\(localizedString("Version")) \(versionNumber)"
        appVersion.isSelectable = true
        appVersion.toolTip = "\(localizedString("Build number")) \(buildNumber)"

        let subtitle: NSTextField = TextView(frame: NSRect(x: 0, y: 0, width: view.frame.width, height: 16))
        subtitle.alignment = .center
        subtitle.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        subtitle.textColor = .tertiaryLabelColor
        subtitle.stringValue = "macOS Telemetry & Active Fan Control"

        container.addRow(with: [iconView])
        container.addRow(with: [appName])
        container.addRow(with: [appVersion])
        container.addRow(with: [subtitle])

        container.row(at: 1).height = 24
        container.row(at: 2).height = 18
        container.row(at: 3).height = 18

        view.addArrangedSubview(container)
        return view
    }

    // MARK: - Actions

    @objc private func toggleTemperatureUnits(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.temperatureUnitsValue = key
    }

    @objc private func toggleDock(_ sender: NSButton) {
        let state = sender.state
        Store.shared.set(key: "dockIcon", value: state == NSControl.StateValue.on)
        NSApp.updateWindows()
        if state == .off {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    @objc private func toggleLaunchAtLogin(_ sender: NSButton) {
        LaunchAtLogin.isEnabled = sender.state == NSControl.StateValue.on
    }

    @objc private func toggleCombinedModules(_ sender: NSButton) {
        self.combinedModulesState = sender.state == NSControl.StateValue.on
        self.updateCombinedModulesSettings()
        NotificationCenter.default.post(name: .toggleOneView, object: nil, userInfo: nil)
    }

    private func updateCombinedModulesSettings() {
        self.combinedModulesView?.setRowVisibility(1, newState: self.combinedModulesState)
        self.combinedModulesView?.setRowVisibility(2, newState: self.combinedModulesState && CombinedModulesWidget.current != .icon)
        for row in 3...6 {
            self.combinedModulesView?.setRowVisibility(row, newState: self.combinedModulesState && CombinedModulesWidget.current == .widgets)
        }
        self.combinedModulesView?.setRowVisibility(7, newState: self.combinedModulesState && CombinedModulesWidget.current == .widgets && self.combinedModulesAlternateDetails)
    }

    @objc private func toggleCombinedModulesWidget(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String, let widget = CombinedModulesWidget(rawValue: key) else { return }
        CombinedModulesWidget.current = widget
        self.updateCombinedModulesSettings()
        NotificationCenter.default.post(name: .moduleRearrange, object: nil, userInfo: nil)
    }

    @objc private func toggleCombinedModulesSpacing(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? String else { return }
        self.combinedModulesSpacing = key
        NotificationCenter.default.post(name: .moduleRearrange, object: nil, userInfo: nil)
    }

    @objc private func toggleCombinedModulesSeparator(_ sender: NSButton) {
        self.combinedModulesSeparator = sender.state == NSControl.StateValue.on
        NotificationCenter.default.post(name: .moduleRearrange, object: nil, userInfo: nil)
    }

    @objc private func toggleCombinedModulesPopup(_ sender: NSButton) {
        self.combinedModulesPopup = sender.state == NSControl.StateValue.on
        NotificationCenter.default.post(name: .combinedModulesPopup, object: nil, userInfo: nil)
    }

    @objc private func toggleCombinedModulesAlternateDetails(_ sender: NSButton) {
        self.combinedModulesAlternateDetails = sender.state == NSControl.StateValue.on
        self.updateCombinedModulesSettings()
    }

    private func setCombinedModulesModifierKeys(_ binding: [UInt16]) {
        self.combinedModulesModifierKeys = binding
    }

    @objc private func toggleMenuBarPosition(_ sender: NSButton) {
        self.keepMenuBarPosition = sender.state == NSControl.StateValue.on
    }

    @objc private func toggleKeepNotifications(_ sender: NSSwitch) {
        self.keepNotifications = sender.state == NSControl.StateValue.on
    }

    private func makeRelayTextField(value: String, placeholder: String, action: Selector) -> NSTextField {
        let field = NSTextField(string: value)
        field.placeholderString = placeholder
        field.font = NSFont.systemFont(ofSize: 12)
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingHead
        field.target = self
        field.action = action
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 230).isActive = true
        return field
    }

    private func makeRelaySecureField(value: String, placeholder: String, action: Selector) -> NSSecureTextField {
        let field = NSSecureTextField(string: value)
        field.placeholderString = placeholder
        field.font = NSFont.systemFont(ofSize: 12)
        field.usesSingleLineMode = true
        field.target = self
        field.action = action
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 230).isActive = true
        return field
    }

    @objc private func commitRelayFields() {
        if let host = self.relayHostField?.stringValue {
            RelayBridge.shared.hostName = host
        }
        if let url = self.relayURLField?.stringValue {
            RelayBridge.shared.relayURL = url
        }
        if let token = self.relayTokenField?.stringValue {
            RelayBridge.shared.ingestToken = token
        }
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        self.commitRelayFields()
    }

    @objc private func toggleRelayEnabled(_ sender: NSSwitch) {
        self.commitRelayFields()
        RelayBridge.shared.enabled = sender.state == .on
        self.relaySection?.setSubtitle(RelayBridge.shared.statusMessage)
    }

    @objc private func toggleRelayRemoteControl(_ sender: NSSwitch) {
        self.commitRelayFields()
        RelayBridge.shared.remoteControlEnabled = sender.state == .on
    }

    @objc private func toggleFanBatteryQuiet(_ sender: NSSwitch) {
        Store.shared.set(key: "fan_quiet_on_battery", value: sender.state == .on)
    }

    @objc private func testRelayPush(_ sender: NSButton) {
        self.commitRelayFields()
        sender.isEnabled = false
        sender.title = "Pushing…"
        self.relaySection?.setSubtitle("Connecting…")
        RelayBridge.shared.pushNow { [weak self] result in
            DispatchQueue.main.async {
                sender.isEnabled = true
                sender.title = "Test Push"
                switch result {
                case .success(let message):
                    self?.relaySection?.setSubtitle(message)
                case .failure(let error):
                    self?.relaySection?.setSubtitle(error.localizedDescription)
                }
            }
        }
    }

    @objc private func handleRelayStatusChanged(_ notification: Notification) {
        if let status = notification.userInfo?["status"] as? String {
            self.relaySection?.setSubtitle(status)
        }
    }

    @objc private func importSettings() {
        let panel = NSOpenPanel()
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.modalPanelWindow)))
        panel.begin { result in
            guard result.rawValue == NSApplication.ModalResponse.OK.rawValue else { return }
            if let url = panel.url {
                Store.shared.import(from: url)
            }
        }
    }

    @objc private func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Vitals.plist"
        panel.showsTagField = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.modalPanelWindow)))
        panel.begin { result in
            guard result.rawValue == NSApplication.ModalResponse.OK.rawValue else { return }
            if let url = panel.url {
                Store.shared.export(to: url)
            }
        }
    }

    @objc private func resetSettings() {
        let alert = NSAlert()
        alert.messageText = localizedString("Reset settings")
        alert.informativeText = localizedString("Reset settings text")
        alert.alertStyle = .warning
        alert.addButton(withTitle: localizedString("Yes"))
        alert.addButton(withTitle: localizedString("No"))

        if alert.runModal() == .alertFirstButtonReturn {
            Store.shared.reset()
            restartApp(self)
        }
    }

    @objc private func toggleUninstallHelperButton(_ notification: Notification) {
        guard let state = notification.userInfo?["state"] as? Bool, let v = self.fanHelperView else {
            return
        }
        v.isHidden = !state
    }

    @objc private func uninstallHelper(_ sender: NSButton) {
        sender.isEnabled = false
        sender.title = localizedString("Uninstalling…")
        var cancelled = false
        SMCHelper.shared.uninstall(confirmRemoval: {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = localizedString("Could not confirm automatic fan control")
            alert.informativeText = localizedString("Fans may still be in manual mode. Remove the fan helper anyway?")
            alert.addButton(withTitle: localizedString("Cancel"))
            alert.addButton(withTitle: localizedString("Uninstall"))
            cancelled = alert.runModal() != .alertSecondButtonReturn
            return !cancelled
        }, completion: { success in
            sender.title = localizedString("Uninstall")
            sender.isEnabled = true
            if !success && !cancelled {
                showAlert(localizedString("Could not uninstall fan helper"), nil, .warning)
            }
        })
    }

    @objc private func toggleCPUeStressTest() {
        if self.CPUeTest.isRunning {
            self.CPUeTest.stop()
            self.CPUeButton?.title = localizedString("Run")
        } else {
            self.CPUeTest.start()
            self.CPUeButton?.title = localizedString("Stop")
        }
    }

    @objc private func toggleCPUpStressTest() {
        if self.CPUpTest.isRunning {
            self.CPUpTest.stop()
            self.CPUpButton?.title = localizedString("Run")
        } else {
            self.CPUpTest.start()
            self.CPUpButton?.title = localizedString("Stop")
        }
    }

    @objc private func toggleCPUsStressTest() {
        if self.CPUsTest.isRunning {
            self.CPUsTest.stop()
            self.CPUsButton?.title = localizedString("Run")
        } else {
            self.CPUsTest.start()
            self.CPUsButton?.title = localizedString("Stop")
        }
    }

    @objc private func toggleGPUStressTest() {
        guard let test = self.GPUTest else { return }

        if test.isRunning {
            test.stop()
            self.GPUButton?.title = localizedString("Run")
        } else {
            test.start()
            self.GPUButton?.title = localizedString("Stop")
        }
    }
}

private class ModuleSelectorView: NSStackView {
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 0, height: Constants.Widget.height + (Constants.Settings.margin * 2)))

        self.translatesAutoresizingMaskIntoConstraints = false
        self.edgeInsets = NSEdgeInsets(
            top: Constants.Settings.margin,
            left: Constants.Settings.margin,
            bottom: Constants.Settings.margin,
            right: Constants.Settings.margin
        )
        self.spacing = Constants.Settings.margin

        let background: NSVisualEffectView = {
            let view = NSVisualEffectView(frame: NSRect.zero)
            view.blendingMode = .withinWindow
            view.material = .contentBackground
            view.state = .active
            view.wantsLayer = true
            view.layer?.cornerRadius = 5
            return view
        }()

        var w = self.spacing
        modules.filter({ $0.available }).sorted(by: { $0.combinedPosition < $1.combinedPosition }).forEach { (m: Module) in
            let v = ModulePreview(id: m.name, icon: m.config.icon)
            self.addArrangedSubview(v)
            w += v.frame.width + self.spacing
        }

        if w < 20 {
            w = 20
        }

        self.addSubview(background, positioned: .below, relativeTo: .none)

        self.setFrameSize(NSSize(width: w, height: self.frame.height))
        background.setFrameSize(NSSize(width: w, height: self.frame.height))

        self.widthAnchor.constraint(equalToConstant: w).isActive = true
        self.heightAnchor.constraint(equalToConstant: self.frame.height).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDown(with event: NSEvent) {
        let location = self.convert(event.locationInWindow, from: nil)
        guard let targetIdx = self.views.firstIndex(where: { $0.hitTest(location) != nil }),
              let window = self.window, self.views[targetIdx].identifier != nil else {
            super.mouseDragged(with: event)
            return
        }

        let view = self.views[targetIdx]
        let copy = ViewCopy(view)
        copy.zPosition = 2
        copy.transform = CATransform3DMakeScale(0.9, 0.9, 1)

        view.subviews.forEach({ $0.isHidden = true })
        self.layer?.addSublayer(copy)

        defer {
            copy.removeFromSuperlayer()
            view.subviews.forEach({ $0.isHidden = false })
        }

        var newIdx = -1
        let originCenter = view.frame.midX
        let originX = view.frame.origin.x
        let p0 = self.convert(event.locationInWindow, from: nil).x

        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: 1e6, mode: .eventTracking) { event, stop in
            guard let event = event else {
                stop.pointee = true
                return
            }

            if event.type == .leftMouseDragged {
                let p1 = self.convert(event.locationInWindow, from: nil).x
                let diff = p1 - p0

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                copy.frame.origin.x = originX + diff
                CATransaction.commit()

                let reordered = self.views.map {
                    (view: $0, x: $0 !== view ? $0.frame.midX : originCenter + diff)
                }.sorted { $0.x < $1.x }.map { $0.view }

                guard let nextIndex = reordered.firstIndex(of: view),
                      let prevIndex = self.views.firstIndex(of: view) else {
                    stop.pointee = true
                    return
                }

                if nextIndex != prevIndex {
                    newIdx = nextIndex
                    view.removeFromSuperviewWithoutNeedingDisplay()
                    self.insertArrangedSubview(view, at: newIdx)
                    self.layoutSubtreeIfNeeded()

                    for (i, v) in self.views(in: .leading).compactMap({ $0 as? ModulePreview }).enumerated() {
                        if let m = modules.first(where: { $0.name == v.identifier?.rawValue }) {
                            m.combinedPosition = i
                        }
                    }
                }
            } else {
                if newIdx != -1, let view = self.views[newIdx] as? ModulePreview, let id = view.identifier?.rawValue {
                    NotificationCenter.default.post(name: .moduleRearrange, object: nil, userInfo: ["id": id])
                }
                view.mouseUp(with: event)
                stop.pointee = true
            }
        }
    }
}

private class ModulePreview: NSStackView {
    private let imageView: NSImageView

    fileprivate init(id: String, icon: NSImage?) {
        self.imageView = NSImageView(frame: NSRect(origin: .zero, size: NSSize(width: Constants.Widget.height, height: Constants.Widget.height)))

        let size: CGSize = CGSize(width: Constants.Widget.height + (Constants.Widget.spacing * 2), height: Constants.Widget.height)
        super.init(frame: NSRect(x: 0, y: 0, width: size.width, height: size.height))

        self.wantsLayer = true
        self.layer?.cornerRadius = 2
        self.layer?.borderColor = NSColor(red: 221/255, green: 221/255, blue: 221/255, alpha: 1).cgColor
        self.layer?.borderWidth = 1
        self.layer?.backgroundColor = NSColor.white.cgColor

        self.identifier = NSUserInterfaceItemIdentifier(rawValue: id)
        self.setAccessibilityElement(true)
        self.toolTip = id

        self.orientation = .vertical
        self.distribution = .fill
        self.alignment = .centerY
        self.spacing = 0

        self.imageView.image = icon
        self.imageView.contentTintColor = self.isDarkMode ? .textBackgroundColor : .textColor

        self.addArrangedSubview(self.imageView)

        self.addTrackingArea(NSTrackingArea(
            rect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
            options: [NSTrackingArea.Options.activeAlways, NSTrackingArea.Options.mouseEnteredAndExited, NSTrackingArea.Options.activeInActiveApp],
            owner: self,
            userInfo: nil
        ))

        NSLayoutConstraint.activate([
            self.widthAnchor.constraint(equalToConstant: size.width),
            self.heightAnchor.constraint(equalToConstant: size.height)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateLayer() {
        self.imageView.contentTintColor = self.isDarkMode ? .textBackgroundColor : .textColor
    }

    override func mouseEntered(with: NSEvent) {
        NSCursor.pointingHand.set()
    }

    override func mouseExited(with: NSEvent) {
        NSCursor.arrow.set()
    }
}
