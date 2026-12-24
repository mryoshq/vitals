//
//  popup.swift
//  Sensors
//
//  Created by Serhiy Mytrovtsiy on 22/06/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa
import Kit

internal class Popup: PopupWrapper {
    private var list: [String: NSView] = [:]
    private var chartHistory: [String: LineChartData] = [:]
    private var fanViews: [String: FanView] = [:]
    
    private var unknownSensorsState: Bool { Store.shared.bool(key: "Sensors_unknown", defaultValue: false) }
    private var fanValueState: FanValue = .percentage
    
    private var sensors: [Sensor_p] = []
    private let settingsView: NSStackView = NSStackView()
    private var settingsLoaded: Bool = false
    private let sensorsCache = PopupCache<[Sensor_p]>()
    
    private var fanControlState: Bool {
        get { Store.shared.bool(key: "Sensors_fanControl", defaultValue: true) }
        set { Store.shared.set(key: "Sensors_fanControl", value: newValue) }
    }
    
    public init() {
        super.init(ModuleType.sensors, frame: NSRect( x: 0, y: 0, width: Constants.Popup.width, height: 0))
        
        self.fanValueState = FanValue(rawValue: Store.shared.string(key: "Sensors_popup_fanValue", defaultValue: self.fanValueState.rawValue)) ?? .percentage
        
        self.orientation = .vertical
        self.spacing = 0
        self.translatesAutoresizingMaskIntoConstraints = false
        self.widthAnchor.constraint(equalToConstant: Constants.Popup.width).isActive = true
        
        self.settingsView.orientation = .vertical
        self.settingsView.spacing = Constants.Settings.margin
        
        self.settingsView.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Keyboard shortcut"), component: KeyboardShartcutView(
                callback: self.setKeyboardShortcut,
                value: self.keyboardShortcut
            ))
        ]))
        
        self.settingsView.addArrangedSubview(PreferencesSection([
            PreferencesRow(localizedString("Fan value"), component: self.selectView(
                action: #selector(self.toggleFanValue),
                items: FanValues,
                selected: self.fanValueState.rawValue
            ))
        ]))
        #if arch(arm64)
        NotificationCenter.default.addObserver(self, selector: #selector(self.checkFanModesAndResetFtst), name: .checkFanModes, object: nil)
        #endif
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    #if arch(arm64)
    @objc private func checkFanModesAndResetFtst() {
        let fanViews = Array(self.fanViews.values)
        guard !fanViews.isEmpty else { return }
        guard fanViews.allSatisfy({ $0.fan.mode.isAutomatic }) else { return }
        SMCHelper.shared.resetFanControl()
    }
    #endif
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public override func loadContent() {
        self.setup(reload: true)
    }
    
    public override func unloadContent() {
        self.fanViews.values.forEach { $0.unloadContent() }
        self.list.removeAll()
    }
    
    internal func setup(_ values: [Sensor_p]? = nil, reload: Bool = false) {
        guard let values = reload ? self.sensors : values else { return }
        let fans = values.filter({ $0.type == .fan && $0.popupState })
        if !reload {
            self.sensors = values
            let keys = Set(values.map { $0.key })
            self.chartHistory = self.chartHistory.filter { keys.contains($0.key) }
            if self.settingsLoaded { self.loadSettings() }
        }
        let tempSensorChoices: [(key: String, name: String)] = {
            let temps = values.filter { $0.type == .temperature && $0.group != .unknown }
            let priority = ["Average CPU", "Hottest CPU", "Average GPU", "Hottest GPU"]
            let prioritized = priority.compactMap { key in temps.first(where: { $0.key == key }).map { ($0.key, $0.name) } }
            let rest = temps.filter { !priority.contains($0.key) }.map { ($0.key, $0.name) }
            return prioritized + rest
        }()
        let keys = Set(fans.filter({ !$0.isComputed }).map { $0.key })
        self.fanViews = self.fanViews.filter { keys.contains($0.key) }
        fans.compactMap { $0 as? Fan }.filter { !$0.isComputed }.forEach { fan in
            if let view = self.fanViews[fan.key] {
                if !reload { view.fan = fan }
                view.updateTemperatureSensors(tempSensorChoices)
            } else {
                self.fanViews[fan.key] = FanView(fan, width: Constants.Popup.width, temperatureSensors: tempSensorChoices) {}
            }
        }
        guard self.contentLoaded else { return }
        self.list.removeAll()
        var sensors = values
        if !self.unknownSensorsState {
            sensors = sensors.filter({ $0.group != .unknown })
        }
        
        self.subviews.forEach({ $0.removeFromSuperview() })
        
        if !fans.isEmpty {
            let separator = SeparatorView(
                label: localizedString("Fans"),
                button: PopupButton(toolTip: localizedString("Control"), state: self.fanControlState) { [weak self] in
                    self?.toggleFanControl()
                }
            )
            separator.widthAnchor.constraint(equalToConstant: Constants.Popup.width).isActive = true
            self.addArrangedSubview(separator)
            
            let container = NSStackView()
            container.orientation = .vertical
            container.spacing = Constants.Popup.spacing
            
            fans.forEach { (f: Sensor_p) in
                if let fan = f as? Fan {
                    if f.isComputed {
                        let sensor = FanSpeedView(fan, width: Constants.Popup.width, format: self.fanValueState)
                        self.list[fan.key] = sensor
                        container.addArrangedSubview(sensor)
                    } else {
                        guard let view = self.fanViews[fan.key] else { return }
                        view.sizeCallback = { [weak self] in
                            self?.resizeToFitContent()
                        }
                        view.loadContent()
                        self.list[fan.key] = view
                        container.addArrangedSubview(view)
                    }
                }
            }
            
            self.addArrangedSubview(container)
        }
        
        var types: [SensorType] = []
        sensors.forEach { (s: Sensor_p) in
            if !types.contains(s.type) {
                types.append(s.type)
            }
        }
        
        types.forEach { (typ: SensorType) in
            var filtered = sensors.filter{ $0.type == typ }
            var groups: [SensorGroup] = []
            filtered.forEach { (s: Sensor_p) in
                if !groups.contains(s.group) {
                    groups.append(s.group)
                }
            }
            
            if typ == .fan { return }
            filtered = filtered.filter{ $0.popupState }
            if filtered.isEmpty { return }
            
            self.addArrangedSubview(separatorView(localizedString(typ.rawValue), width: Constants.Popup.width))
            groups.forEach { (group: SensorGroup) in
                filtered.filter{ $0.group == group }.forEach { (s: Sensor_p) in
                    let history = self.chartHistory[s.key] ?? LineChartData(capacity: 120)
                    self.chartHistory[s.key] = history
                    let sensor = SensorView(s, width: Constants.Popup.width, history: history) { [weak self] in
                        self?.resizeToFitContent()
                    }
                    self.addArrangedSubview(sensor)
                    self.list[s.key] = sensor
                }
            }
        }
        
        self.resizeToFitContent()
    }
    
    internal func usageCallback(_ values: [Sensor_p]) {
        let date = Date()
        DispatchQueue.main.async(execute: {
            values.filter({ $0 is Sensor }).forEach { (s: Sensor_p) in
                let sample = DoubleValue(s.localValue/100, at: date)
                let history = self.chartHistory[s.key] ?? LineChartData(capacity: 120)
                self.chartHistory[s.key] = history
                history.append(sample)
                if let sensor = self.list[s.key] as? SensorView {
                    sensor.historyUpdated(s)
                }
            }
            
            self.sensorsCache.value = values
            guard self.contentLoaded else { return }
            self.sensorsCache.apply(values, visible: self.window?.isVisible ?? false, render: self.renderSensors)
        })
    }
    
    private func renderSensors(_ values: [Sensor_p]) {
        values.forEach { (s: Sensor_p) in
            switch self.list[s.key] {
            case let fan as FanView:
                if let f = s as? Fan {
                    fan.update(f)
                }
            case let row as FanSpeedView:
                if let fan = s as? Fan {
                    row.update(fan, format: self.fanValueState)
                }
            case let sensor as SensorView:
                sensor.update(s)
            case .none, .some:
                break
            }
        }
    }
    
    public override func appear() {
        self.replay(self.sensorsCache, render: self.renderSensors)
    }
    
    // MARK: - Settings
    
    public override func settings() -> NSView? {
        if !self.settingsLoaded {
            self.loadSettings()
            self.settingsLoaded = true
        }
        return self.settingsView
    }
    
    private func loadSettings() {
        self.settingsView.subviews.filter({ $0.identifier == NSUserInterfaceItemIdentifier("sensor") }).forEach { v in
            v.removeFromSuperview()
        }
        
        let sensors = self.sensors.filter({ self.unknownSensorsState || $0.group != .unknown })
        var types: [SensorType] = []
        sensors.forEach { (s: Sensor_p) in
            if !types.contains(s.type) {
                types.append(s.type)
            }
        }
        
        types.forEach { (typ: SensorType) in
            let filtered = sensors.filter{ $0.type == typ }
            var groups: [SensorGroup] = []
            filtered.forEach { (s: Sensor_p) in
                if !groups.contains(s.group) {
                    groups.append(s.group)
                }
            }
            
            let section = PreferencesSection(title: localizedString(typ.rawValue))
            section.identifier = NSUserInterfaceItemIdentifier("sensor")
            groups.forEach { (group: SensorGroup) in
                filtered.filter{ $0.group == group }.forEach { (s: Sensor_p) in
                    let btn = self.switchView(
                        action: #selector(self.toggleSensor),
                        state: s.popupState
                    )
                    btn.identifier = NSUserInterfaceItemIdentifier(rawValue: s.key)
                    section.add(PreferencesRow(localizedString(s.name), component: btn))
                }
            }
            self.settingsView.addArrangedSubview(section)
        }
    }
    
    @objc private func toggleFanValue(_ sender: NSMenuItem) {
        if let key = sender.representedObject as? String, let value = FanValue(rawValue: key) {
            self.fanValueState = value
            Store.shared.set(key: "Sensors_popup_fanValue", value: self.fanValueState.rawValue)
        }
    }
    
    // MARK: helpers
    
    @objc private func toggleSensor(_ sender: NSControl) {
        guard let id = sender.identifier else { return }
        Store.shared.set(key: "sensor_\(id.rawValue)_popup", value: controlState(sender))
        self.setup(reload: true)
    }
    
    @objc private func toggleFanControl() {
        self.fanControlState = !self.fanControlState
        NotificationCenter.default.post(name: .toggleFanControl, object: nil, userInfo: ["state": self.fanControlState])
    }
}

// MARK: - Sensor view

internal class SensorView: NSStackView {
    public var sizeCallback: (() -> Void)
    
    private var valueView: ValueSensorView!
    private var chartView: ChartSensorView? = nil
    private var chartSuffix: String
    private let history: LineChartData
    
    private var openned: Bool = false
    
    private var fanValueState: FanValue {
        FanValue(rawValue: Store.shared.string(key: "Sensors_popup_fanValue", defaultValue: FanValue.percentage.rawValue)) ?? .percentage
    }
    
    public init(_ sensor: Sensor_p, width: CGFloat, toggleable: Bool = true, history: LineChartData = LineChartData(capacity: 120), callback: @escaping (() -> Void)) {
        self.history = history
        self.sizeCallback = callback
        self.chartSuffix = sensor.unit
        
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 22))
        
        self.orientation = .vertical
        self.distribution = .fillProportionally
        self.spacing = 0
        
        self.valueView = ValueSensorView(sensor, width: width, toggleable: toggleable, callback: { [weak self] in
            self?.open()
        })
        
        self.addArrangedSubview(self.valueView)
        
        NSLayoutConstraint.activate([
            self.valueView.widthAnchor.constraint(equalTo: self.widthAnchor),
            self.widthAnchor.constraint(equalToConstant: self.bounds.width)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public func update(_ sensor: Sensor_p) {
        var value = sensor.formattedPopupValue
        if let fan = sensor as? Fan {
            value = self.fanValueState == .percentage ? "\(fan.percentage)%" : fan.formattedValue
        }
        self.valueView.update(value)
    }
    
    public func historyUpdated(_ sensor: Sensor_p) {
        self.chartSuffix = sensor.unit
        self.chartView?.update(sensor.unit)
    }
    
    private func open() {
        if self.openned {
            self.chartView?.removeFromSuperview()
        } else {
            let chart = self.chartView ?? ChartSensorView(width: self.frame.width, suffix: self.chartSuffix, history: self.history)
            self.chartView = chart
            self.addArrangedSubview(chart)
        }
        self.openned = !self.openned
        
        let h = self.arrangedSubviews.map({ $0.bounds.height }).reduce(0, +)
        self.setFrameSize(NSSize(width: self.frame.width, height: h))
        self.sizeCallback()
    }
}

internal class ValueSensorView: NSStackView {
    public var callback: (() -> Void)
    
    private var labelView: LabelField = {
        let view = LabelField(frame: NSRect.zero)
        view.cell?.truncatesLastVisibleLine = true
        return view
    }()
    private var valueView: ValueField = ValueField(frame: NSRect.zero)
    
    private let isToggleable: Bool
    
    public init(_ sensor: Sensor_p, width: CGFloat, toggleable: Bool = true, callback: @escaping (() -> Void)) {
        self.callback = callback
        self.isToggleable = toggleable
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 22))
        
        self.wantsLayer = true
        self.orientation = .horizontal
        self.distribution = .fillProportionally
        self.spacing = 0
        self.layer?.cornerRadius = 3
        
        self.labelView.stringValue = sensor.name
        self.labelView.toolTip = sensor.key
        self.valueView.stringValue = sensor.formattedValue
        
        self.addArrangedSubview(self.labelView)
        self.addArrangedSubview(self.valueView)
        
        if self.isToggleable {
            self.addTrackingArea(NSTrackingArea(
                rect: NSRect(x: 0, y: 0, width: self.frame.width, height: 22),
                options: [NSTrackingArea.Options.activeAlways, NSTrackingArea.Options.mouseEnteredAndExited, NSTrackingArea.Options.activeInActiveApp],
                owner: self,
                userInfo: nil
            ))
        }
        
        NSLayoutConstraint.activate([
            self.labelView.heightAnchor.constraint(equalToConstant: 16),
            self.heightAnchor.constraint(equalToConstant: self.bounds.height)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    public func update(_ value: String) {
        self.valueView.stringValue = value
    }
    
    override func mouseDown(with theEvent: NSEvent) {
        guard self.isToggleable else { return }
        self.callback()
    }
    
    public override func mouseEntered(with: NSEvent) {
        guard self.isToggleable else { return }
        self.layer?.backgroundColor = .init(gray: 0.01, alpha: 0.05)
    }
    
    public override func mouseExited(with: NSEvent) {
        guard self.isToggleable else { return }
        self.layer?.backgroundColor = .none
    }
}

internal class ChartSensorView: NSStackView {
    private var chart: LineChartView? = nil
    private var currentSuffix: String
    
    public init(width: CGFloat, suffix: String, history: LineChartData) {
        self.currentSuffix = suffix
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 60))
        
        self.wantsLayer = true
        self.layer?.backgroundColor = NSColor.lightGray.withAlphaComponent(0.1).cgColor
        self.orientation = .horizontal
        self.distribution = .fillProportionally
        self.spacing = 0
        self.layer?.cornerRadius = 3
        
        self.chart = LineChartView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: self.frame.height), scale: .linear, history: history)
        self.chart?.setSuffix(suffix)
        
        if let view = self.chart {
            self.addArrangedSubview(view)
        }
        
        NSLayoutConstraint.activate([
            self.widthAnchor.constraint(equalToConstant: self.bounds.width),
            self.heightAnchor.constraint(equalToConstant: self.bounds.height)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func updateLayer() {
        self.chart?.display()
    }
    
    public func update(_ suffix: String) {
        guard let chart = self.chart else { return }
        if self.currentSuffix != suffix {
            self.currentSuffix = suffix
            chart.setSuffix(suffix)
        }
        chart.historyUpdated()
    }
}

// MARK: - Fan view

private class FanSpeedView: NSStackView {
    static let verticalInset: CGFloat = 4
    private let valueField = TextView()
    private let barView = BarChartView(size: 6, horizontal: true)
    
    init(_ fan: Fan, width: CGFloat, format: FanValue) {
        let inset = fan.isComputed ? FanSpeedView.verticalInset : 0
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 16 + 2*inset))
        self.widthAnchor.constraint(equalToConstant: self.frame.width).isActive = true
        self.heightAnchor.constraint(equalToConstant: self.frame.height).isActive = true
        self.orientation = .horizontal
        self.alignment = .centerY
        self.edgeInsets = NSEdgeInsets(top: inset, left: 0, bottom: inset, right: 0)
        self.distribution = .fillEqually
        self.spacing = 0
        
        let nameField: NSTextField = TextView()
        nameField.stringValue = fan.name
        nameField.toolTip = fan.key
        nameField.cell?.truncatesLastVisibleLine = true
        
        self.valueField.font = NSFont.systemFont(ofSize: 13, weight: .regular)
        self.valueField.alignment = .trailing
        self.barView.widthAnchor.constraint(equalToConstant: 110).isActive = true
        
        self.addArrangedSubview(nameField)
        self.addArrangedSubview(self.barView)
        self.addArrangedSubview(self.valueField)
        self.update(fan, format: format)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func update(_ fan: Fan, format: FanValue) {
        if format == .percentage, let percentage = fan.speedPercentage {
            self.valueField.stringValue = "\(percentage)%"
        } else if fan.value == 1 {
            self.valueField.stringValue = ""
        } else {
            self.valueField.stringValue = fan.formattedValue
        }
        self.valueField.toolTip = fan.formattedValue
        self.barView.setValue(ColorValue(Double(max(0, fan.percentage)) / 100))
    }
}

internal class FanView: NSStackView {
    public var sizeCallback: (() -> Void)
    
    internal var fan: Fan
    private var ready: Bool = false
    
    private var helperView: NSView? = nil
    private var controlView: NSView? = nil
    private var curveView: NSView? = nil
    private var buttonsView: NSView? = nil

    private var curveConfig: FanCurveConfig
    private var temperatureSensors: [(key: String, name: String)]
    private var curveSensorPopup: NSPopUpButton? = nil
    private var curveStartLabel: NSTextField? = nil
    private var curveMaxLabel: NSTextField? = nil
    private var curveTargetLabel: NSTextField? = nil
    private var curveStartStepper: NSStepper? = nil
    private var curveMaxStepper: NSStepper? = nil
    
    private var speedView: FanSpeedView? = nil
    private var sliderValueField: NSTextField? = nil
    
    private var slider: NSSlider? = nil
    private var modeButtons: ModeButtons? = nil
    private var debouncer: DispatchWorkItem? = nil
    
    private var minBtn: NSButton? = nil
    private var maxBtn: NSButton? = nil
    
    private var speedState: Bool { Store.shared.bool(key: "Sensors_speed", defaultValue: false) }
    private var syncState: Bool { Store.shared.bool(key: "Sensors_fansSync", defaultValue: false) }
    private var speed: Double {
        get {
            if let v = self.fan.customSpeed, self.speedState {
                return Double(v)
            }
            return self.fan.value
        }
    }
    private var resetModeAfterSleep: Bool = false
    private var controlState: Bool
    private var helperInstalled: Bool = false
    private var helperButton: NSButton? = nil
    private var approvalPollTimer: Timer? = nil
    private var fanValue: FanValue {
        FanValue(rawValue: Store.shared.string(key: "Sensors_popup_fanValue", defaultValue: FanValue.percentage.rawValue)) ?? .percentage
    }
    
    private var horizontalMargin: CGFloat {
        self.edgeInsets.top + self.edgeInsets.bottom + (self.spacing*CGFloat(self.arrangedSubviews.count))
    }
    
    private var willSleepMode: FanMode? = nil // fan mode before sleep
    private var willSleepSpeed: Int? = nil // fan speed before sleep
    
    public init(_ fan: Fan, width: CGFloat, temperatureSensors: [(key: String, name: String)] = [], callback: @escaping (() -> Void)) {
        self.fan = fan
        self.sizeCallback = callback
        self.controlState = Store.shared.bool(key: "Sensors_fanControl", defaultValue: true)
        self.curveConfig = FanCurveConfig.load(fanId: fan.id)
        self.temperatureSensors = temperatureSensors
        
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 0))
        
        self.orientation = .vertical
        self.alignment = .centerX
        self.distribution = .fillProportionally
        self.spacing = 1
        self.edgeInsets = NSEdgeInsets(top: FanSpeedView.verticalInset, left: 0, bottom: FanSpeedView.verticalInset, right: 0)
        self.wantsLayer = true
        self.layer?.cornerRadius = Constants.Popup.radius
        
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(self.wakeListener), name: NSWorkspace.didWakeNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(self.sleepListener), name: NSWorkspace.willSleepNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.syncFanSpeed), name: .syncFansControl, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.changeHelperState), name: .fanHelperState, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.controlCallback), name: .toggleFanControl, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.handleRemoteFanStateDidChange(_:)), name: .remoteFanStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(self.recheckHelperState), name: NSApplication.didBecomeActiveNotification, object: nil)
        
        if let fanMode = self.fan.customMode, self.speedState && fanMode != FanMode.automatic {
            SMCHelper.shared.setFanMode(fan.id, mode: fanMode.rawValue)
            self.fan.mode = fanMode
            self.modeButtons?.setMode(FanMode(rawValue: fanMode.rawValue) ?? .automatic)
            
            self.setSpeed(value: Int(self.speed), then: { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    self?.sliderValueField?.textColor = .systemBlue
                }
            })
        }
    }
    
    public func updateTemperatureSensors(_ sensors: [(key: String, name: String)]) {
        self.temperatureSensors = sensors
        self.populateCurveSensorPopup()
    }

    public func loadContent() {
        guard self.speedView == nil else { return }
        self.curveConfig = FanCurveConfig.load(fanId: self.fan.id)
        self.helperView = self.noHelper()
        self.controlView = self.control()
        self.curveView = self.curveControl()
        self.buttonsView = self.mode()
        let speedView = FanSpeedView(self.fan, width: self.frame.width, format: self.fanValue)
        self.speedView = speedView
        self.addArrangedSubview(speedView)
        self.setupControls()
    }
    
    public func unloadContent() {
        self.arrangedSubviews.forEach { self.removeArrangedSubview($0) }
        self.subviews.forEach { $0.removeFromSuperview() }
        self.helperView = nil
        self.controlView = nil
        self.curveView = nil
        self.buttonsView = nil
        self.curveSensorPopup = nil
        self.curveStartLabel = nil
        self.curveMaxLabel = nil
        self.curveTargetLabel = nil
        self.curveStartStepper = nil
        self.curveMaxStepper = nil
        self.speedView = nil
        self.sliderValueField = nil
        self.slider = nil
        self.modeButtons = nil
        self.minBtn = nil
        self.maxBtn = nil
        self.helperButton = nil
        self.ready = false
        self.sizeCallback = {}
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        self.approvalPollTimer?.invalidate()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        NotificationCenter.default.removeObserver(self, name: .syncFansControl, object: nil)
        NotificationCenter.default.removeObserver(self, name: .fanHelperState, object: nil)
        NotificationCenter.default.removeObserver(self, name: .toggleFanControl, object: nil)
        NotificationCenter.default.removeObserver(self, name: .remoteFanStateDidChange, object: nil)
        NotificationCenter.default.removeObserver(self, name: NSApplication.didBecomeActiveNotification, object: nil)
    }
    
    private func noHelper() -> NSView {
        let view: NSView = NSView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 30))
        view.heightAnchor.constraint(equalToConstant: view.bounds.height).isActive = true
        
        let container = NSStackView(frame: NSRect(x: 0, y: 4, width: view.frame.width, height: view.frame.height - 8))
        container.wantsLayer = true
        container.layer?.cornerRadius = Constants.Popup.radius
        container.orientation = .horizontal
        container.alignment = .centerY
        container.distribution = .fillProportionally
        container.spacing = 0
        container.wantsLayer = true
        container.layer?.backgroundColor = (self.isDarkMode ? NSColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 0.25) : NSColor(red: 225/255, green: 225/255, blue: 225/255, alpha: 1)).cgColor
        
        let button: NSButton = NSButton()
        button.isBordered = false
        button.target = self
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.clear.cgColor
        button.attributedTitle = NSAttributedString(string: localizedString("Install fan helper"), attributes: [
            .foregroundColor: NSColor.secondaryLabelColor,
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
        ])
        button.action = #selector(self.installHelper)
        self.helperButton = button
        
        container.addArrangedSubview(button)
        view.addSubview(container)
        
        return view
    }
    
    private func mode() -> NSView {
        let view: NSView = NSView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 44))
        view.heightAnchor.constraint(equalToConstant: view.bounds.height).isActive = true
        
        let buttons = ModeButtons(frame: NSRect(
            x: 0,
            y: 4,
            width: view.frame.width,
            height: view.frame.height - 8
        ), mode: self.fan.mode, curveEnabled: self.curveConfig.enabled)
        buttons.callback = { [weak self] (mode: FanMode) in
            guard let self else { return }
            self.setCurveEnabled(false)
            if mode == .automatic || self.fan.mode != mode {
                self.fan.mode = mode
                self.fan.customMode = mode
                SMCHelper.shared.setFanMode(self.fan.id, mode: mode.rawValue)
            }
            self.toggleCurveView(false)
            self.toggleControlView(mode == .forced)
        }
        buttons.curveCallback = { [weak self] in
            guard let self else { return }
            self.setCurveEnabled(true)
            self.fan.mode = .forced
            self.fan.customMode = .forced
            SMCHelper.shared.setFanMode(self.fan.id, mode: FanMode.forced.rawValue)
            self.toggleControlView(false)
            self.toggleCurveView(true)
        }
        buttons.off = { [weak self] in
            guard let self else { return }
            self.setCurveEnabled(false)
            if self.fan.mode != .forced {
                self.fan.mode = .forced
                SMCHelper.shared.setFanMode(self.fan.id, mode: FanMode.forced.rawValue)
            }
            self.fan.customMode = .forced
            SMCHelper.shared.setFanSpeed(self.fan.id, speed: 0)
            self.fan.customSpeed = 0
            self.toggleCurveView(false)
            self.toggleControlView(false)
        }
        buttons.turbo = { [weak self] in
            guard let self else { return }
            self.setCurveEnabled(false)
            if self.fan.mode != .forced {
                self.fan.mode = .forced
                SMCHelper.shared.setFanMode(self.fan.id, mode: FanMode.forced.rawValue)
            }
            self.fan.customMode = .forced
            SMCHelper.shared.setFanSpeed(self.fan.id, speed: Int(self.fan.maxSpeed))
            self.fan.customSpeed = Int(self.fan.maxSpeed)
            self.toggleCurveView(false)
            self.toggleControlView(false)
        }
        
        view.addSubview(buttons)
        self.modeButtons = buttons
        
        return view
    }
    
    private func control() -> NSView {
        let view: NSStackView = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 40))
        view.heightAnchor.constraint(equalToConstant: view.bounds.height).isActive = true
        view.widthAnchor.constraint(equalToConstant: self.frame.width).isActive = true
        view.identifier = NSUserInterfaceItemIdentifier(rawValue: "control")
        
        view.orientation = .vertical
        view.distribution = .fill
        view.edgeInsets = NSEdgeInsets(top: 0, left: Constants.Popup.margins/2, bottom: Constants.Popup.margins/2, right: Constants.Popup.margins/2)
        
        let slider: NSSlider = NSSlider()
        slider.minValue = self.fan.minSpeed
        slider.maxValue = self.fan.maxSpeed
        slider.doubleValue = self.speed
        slider.isContinuous = true
        slider.action = #selector(self.sliderCallback)
        slider.target = self
        
        let levels: NSStackView = NSStackView()
        levels.heightAnchor.constraint(equalToConstant: 16).isActive = true
        levels.orientation = .horizontal
        levels.distribution = .fill
        
        let minBtn: NSButtonWithPadding = NSButtonWithPadding()
        minBtn.horizontalPadding = 4
        minBtn.title = "\(Int(self.fan.minSpeed))"
        minBtn.toolTip = localizedString("Min")
        minBtn.setButtonType(.toggle)
        minBtn.isBordered = false
        minBtn.target = self
        minBtn.state = .off
        minBtn.action = #selector(self.setMin)
        minBtn.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        minBtn.wantsLayer = true
        minBtn.layer?.cornerRadius = Constants.Popup.radius
        minBtn.layer?.borderWidth = 1
        minBtn.layer?.borderColor = NSColor.lightGray.cgColor
        
        let valueField: NSTextField = TextView()
        valueField.font = NSFont.systemFont(ofSize: 11, weight: .light)
        valueField.textColor = .secondaryLabelColor
        valueField.alignment = .center
        valueField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        valueField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let speed = self.fan.customSpeed {
            valueField.stringValue = "\(Int(speed))"
        }
        
        let maxBtn: NSButtonWithPadding = NSButtonWithPadding()
        maxBtn.horizontalPadding = 4
        maxBtn.title = "\(Int(self.fan.maxSpeed))"
        maxBtn.toolTip = localizedString("Max")
        maxBtn.setButtonType(.toggle)
        maxBtn.isBordered = false
        maxBtn.target = self
        maxBtn.state = .off
        maxBtn.wantsLayer = true
        maxBtn.action = #selector(self.setMax)
        maxBtn.layer?.cornerRadius = Constants.Popup.radius
        maxBtn.layer?.borderWidth = 1
        maxBtn.layer?.borderColor = NSColor.lightGray.cgColor
        maxBtn.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        
        levels.addArrangedSubview(minBtn)
        levels.addArrangedSubview(valueField)
        levels.addArrangedSubview(maxBtn)
        
        view.addArrangedSubview(slider)
        view.addArrangedSubview(levels)
        
        levels.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -Constants.Popup.margins).isActive = true
        
        self.slider = slider
        self.sliderValueField = valueField
        self.minBtn = minBtn
        self.maxBtn = maxBtn
        
        return view
    }

    private func curveControl() -> NSView {
        let view = NSStackView(frame: NSRect(x: 0, y: 0, width: self.frame.width, height: 54))
        view.heightAnchor.constraint(equalToConstant: 54).isActive = true
        view.widthAnchor.constraint(equalToConstant: self.frame.width).isActive = true
        view.identifier = NSUserInterfaceItemIdentifier(rawValue: "curve")
        view.orientation = .vertical
        view.distribution = .fill
        view.spacing = 4
        view.edgeInsets = NSEdgeInsets(top: 2, left: Constants.Popup.margins/2, bottom: 4, right: Constants.Popup.margins/2)

        let topRow = NSStackView()
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 6

        let sensorPopup = NSPopUpButton()
        sensorPopup.controlSize = .small
        sensorPopup.font = NSFont.systemFont(ofSize: 11)
        sensorPopup.target = self
        sensorPopup.action = #selector(self.curveSensorChanged)
        self.curveSensorPopup = sensorPopup
        self.populateCurveSensorPopup()

        let targetField = TextView()
        targetField.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        targetField.textColor = .systemBlue
        targetField.alignment = .trailing
        targetField.stringValue = FanCurveController.shared.lastTarget(for: self.fan.id).map { "\($0) RPM" } ?? "Auto"
        targetField.setContentHuggingPriority(.required, for: .horizontal)
        self.curveTargetLabel = targetField

        topRow.addArrangedSubview(sensorPopup)
        topRow.addArrangedSubview(targetField)

        let bottomRow = NSStackView()
        bottomRow.orientation = .horizontal
        bottomRow.alignment = .centerY
        bottomRow.spacing = 6

        let startLabel = TextView()
        startLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        startLabel.textColor = .secondaryLabelColor
        startLabel.stringValue = "Start \(Int(self.curveConfig.startTemp))°C"
        self.curveStartLabel = startLabel

        let startStepper = NSStepper()
        startStepper.controlSize = .mini
        startStepper.minValue = 30
        startStepper.maxValue = 85
        startStepper.increment = 5
        startStepper.doubleValue = self.curveConfig.startTemp
        startStepper.valueWraps = false
        startStepper.target = self
        startStepper.action = #selector(self.curveStartChanged)
        self.curveStartStepper = startStepper

        let maxLabel = TextView()
        maxLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        maxLabel.textColor = .secondaryLabelColor
        maxLabel.stringValue = "Max \(Int(self.curveConfig.maxTemp))°C"
        self.curveMaxLabel = maxLabel

        let maxStepper = NSStepper()
        maxStepper.controlSize = .mini
        maxStepper.minValue = 50
        maxStepper.maxValue = 105
        maxStepper.increment = 5
        maxStepper.doubleValue = self.curveConfig.maxTemp
        maxStepper.valueWraps = false
        maxStepper.target = self
        maxStepper.action = #selector(self.curveMaxChanged)
        self.curveMaxStepper = maxStepper

        bottomRow.addArrangedSubview(startLabel)
        bottomRow.addArrangedSubview(startStepper)
        bottomRow.addArrangedSubview(NSView())
        bottomRow.addArrangedSubview(maxLabel)
        bottomRow.addArrangedSubview(maxStepper)

        view.addArrangedSubview(topRow)
        view.addArrangedSubview(bottomRow)
        topRow.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -Constants.Popup.margins).isActive = true
        bottomRow.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -Constants.Popup.margins).isActive = true

        return view
    }

    private func populateCurveSensorPopup() {
        guard let popup = self.curveSensorPopup else { return }
        popup.removeAllItems()
        let choices = self.temperatureSensors.isEmpty
            ? [("Average CPU", "Average CPU"), ("Average GPU", "Average GPU")]
            : self.temperatureSensors
        for (key, name) in choices {
            let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
            item.representedObject = key
            popup.menu?.addItem(item)
        }
        if let idx = choices.firstIndex(where: { $0.0 == self.curveConfig.sensorKey }) {
            popup.selectItem(at: idx)
        } else if !choices.isEmpty {
            popup.selectItem(at: 0)
        }
    }

    private func setCurveEnabled(_ enabled: Bool) {
        self.curveConfig.enabled = enabled
        self.curveConfig.save(fanId: self.fan.id)
        FanCurveController.shared.resetCache(for: self.fan.id)
    }

    private func toggleCurveView(_ state: Bool) {
        guard let view = self.curveView else { return }
        if state {
            if view.superview == nil {
                self.addArrangedSubview(view)
            }
        } else {
            view.removeFromSuperview()
        }
        let h = self.arrangedSubviews.map({ $0.bounds.height }).reduce(0, +)
        self.setFrameSize(NSSize(width: self.frame.width, height: h + self.horizontalMargin))
        self.sizeCallback()
    }

    @objc private func curveSensorChanged(_ sender: NSPopUpButton) {
        guard let key = sender.selectedItem?.representedObject as? String else { return }
        self.curveConfig.sensorKey = key
        self.curveConfig.save(fanId: self.fan.id)
        FanCurveController.shared.resetCache(for: self.fan.id)
        if self.syncState {
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: [
                "curveSensor": key,
                "curveStart": self.curveConfig.startTemp,
                "curveMax": self.curveConfig.maxTemp
            ])
        }
    }

    @objc private func curveStartChanged(_ sender: NSStepper) {
        let start = sender.doubleValue
        self.curveConfig.startTemp = start
        if self.curveConfig.maxTemp < start + 10 {
            self.curveConfig.maxTemp = min(105, start + 10)
            self.curveMaxStepper?.doubleValue = self.curveConfig.maxTemp
            self.curveMaxLabel?.stringValue = "Max \(Int(self.curveConfig.maxTemp))°C"
        }
        self.curveStartLabel?.stringValue = "Start \(Int(start))°C"
        self.curveConfig.save(fanId: self.fan.id)
        FanCurveController.shared.resetCache(for: self.fan.id)
        if self.syncState {
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: [
                "curveSensor": self.curveConfig.sensorKey,
                "curveStart": self.curveConfig.startTemp,
                "curveMax": self.curveConfig.maxTemp
            ])
        }
    }

    @objc private func curveMaxChanged(_ sender: NSStepper) {
        let maxT = sender.doubleValue
        self.curveConfig.maxTemp = maxT
        if self.curveConfig.startTemp > maxT - 10 {
            self.curveConfig.startTemp = max(30, maxT - 10)
            self.curveStartStepper?.doubleValue = self.curveConfig.startTemp
            self.curveStartLabel?.stringValue = "Start \(Int(self.curveConfig.startTemp))°C"
        }
        self.curveMaxLabel?.stringValue = "Max \(Int(maxT))°C"
        self.curveConfig.save(fanId: self.fan.id)
        FanCurveController.shared.resetCache(for: self.fan.id)
        if self.syncState {
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: [
                "curveSensor": self.curveConfig.sensorKey,
                "curveStart": self.curveConfig.startTemp,
                "curveMax": self.curveConfig.maxTemp
            ])
        }
    }
    
    private func toggleControlView(_ state: Bool) {
        guard let view = self.controlView else {
            return
        }
        
        if state {
            self.slider?.doubleValue = self.speed
            if self.speedState {
                self.setSpeed(value: Int(self.speed), then: {
                    DispatchQueue.main.async {
                        self.sliderValueField?.textColor = .systemBlue
                    }
                })
            }
            self.addArrangedSubview(view)
        } else {
            self.sliderValueField?.stringValue = ""
            self.sliderValueField?.textColor = .secondaryLabelColor
            self.minBtn?.state = .off
            self.maxBtn?.state = .off
            view.removeFromSuperview()
        }
        
        let h = self.arrangedSubviews.map({ $0.bounds.height }).reduce(0, +)
        self.setFrameSize(NSSize(width: self.frame.width, height: h + self.horizontalMargin))
        self.sizeCallback()
    }
    
    private func setSpeed(value: Int, then: @escaping () -> Void = {}) {
        self.sliderValueField?.stringValue = "\(value) RPM"
        self.sliderValueField?.textColor = .secondaryLabelColor
        self.fan.customSpeed = value
        
        self.debouncer?.cancel()
        
        let task = DispatchWorkItem { [weak self] in
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                if let id = self?.fan.id {
                    SMCHelper.shared.setFanSpeed(id, speed: value)
                }
                then()
            }
        }
        
        self.debouncer = task
        DispatchQueue.main.asyncAfter(deadline: DispatchTime.now() + 0.3, execute: task)
    }
    
    @objc private func sliderCallback(_ sender: NSSlider) {
        var value = sender.doubleValue
        if value > self.fan.maxSpeed {
            value = self.fan.maxSpeed
        } else if value < self.fan.minSpeed {
            value = self.fan.minSpeed
        }
        
        self.minBtn?.state = .off
        self.maxBtn?.state = .off
        
        self.setSpeed(value: Int(value), then: {
            DispatchQueue.main.async {
                self.slider?.intValue = Int32(value)
                self.sliderValueField?.textColor = .systemBlue
            }
        })
        
        if sender.tag != 4 {
            if self.fan.minSpeed != 0 && self.fan.maxSpeed != 0 && self.fan.maxSpeed != self.fan.minSpeed {
                let percentage = Int((100*(value-self.fan.minSpeed))/(self.fan.maxSpeed - self.fan.minSpeed))
                NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["percentage": percentage])
            } else {
                NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["speed": Int(value)])
            }
        }
    }
    
    @objc func setMin() {
        self.slider?.doubleValue = self.fan.minSpeed
        self.maxBtn?.state = .off
        self.setSpeed(value: Int(self.fan.minSpeed))
        NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["speed": Int(self.fan.minSpeed)])
    }
    
    @objc func setMax() {
        self.slider?.doubleValue = self.fan.maxSpeed
        self.minBtn?.state = .off
        self.setSpeed(value: Int(self.fan.maxSpeed))
        NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["speed": Int(self.fan.maxSpeed)])
    }
    
    @objc private func wakeListener() {
        self.resetModeAfterSleep = true
        FanCurveController.shared.setSleeping(false)
        
        if self.curveConfig.enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let self, self.curveConfig.enabled else { return }
                SMCHelper.shared.setFanMode(self.fan.id, mode: FanMode.forced.rawValue)
                FanCurveController.shared.resetCache(for: self.fan.id)
            }
            return
        }
        
        if self.speedState {
            if let mode = self.willSleepMode, let speed = self.willSleepSpeed {
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                    guard let self else { return }
                    SMCHelper.shared.setFanMode(self.fan.id, mode: mode.rawValue)
                    self.modeButtons?.setMode(mode)
                    if !mode.isAutomatic {
                        self.setSpeed(value: speed, then: { [weak self] in
                            DispatchQueue.main.async { [weak self] in
                                self?.sliderValueField?.textColor = .systemBlue
                            }
                        })
                    }
                }
            }
            self.willSleepMode = nil
            self.willSleepSpeed = nil
        }
        
        if let value = self.fan.customSpeed, !self.fan.mode.isAutomatic {
            self.setSpeed(value: value, then: { [weak self] in
                DispatchQueue.main.async { [weak self] in
                    self?.sliderValueField?.textColor = .systemBlue
                }
            })
        }
    }
    
    @objc private func sleepListener() {
        FanCurveController.shared.setSleeping(true)
        if self.curveConfig.enabled, SMCHelper.shared.isActive() {
            SMCHelper.shared.setFanMode(self.fan.id, mode: FanMode.automatic.rawValue)
            return
        }
        guard SMCHelper.shared.isActive(), let mode = self.fan.customMode, !mode.isAutomatic else { return }
        
        self.willSleepMode = mode
        self.willSleepSpeed = self.fan.customSpeed
        SMCHelper.shared.setFanMode(self.fan.id, mode: FanMode.automatic.rawValue)
        self.modeButtons?.setMode(.automatic)
    }
    
    @objc private func syncFanSpeed(_ notification: Notification) {
        guard self.syncState else { return }
        if let sensorKey = notification.userInfo?["curveSensor"] as? String,
           let start = notification.userInfo?["curveStart"] as? Double,
           let maxT = notification.userInfo?["curveMax"] as? Double {
            if self.curveConfig.sensorKey != sensorKey || self.curveConfig.startTemp != start || self.curveConfig.maxTemp != maxT {
                self.curveConfig.sensorKey = sensorKey
                self.curveConfig.startTemp = start
                self.curveConfig.maxTemp = maxT
                self.curveConfig.save(fanId: self.fan.id)
                self.curveStartStepper?.doubleValue = start
                self.curveMaxStepper?.doubleValue = maxT
                self.curveStartLabel?.stringValue = "Start \(Int(start))°C"
                self.curveMaxLabel?.stringValue = "Max \(Int(maxT))°C"
                self.populateCurveSensorPopup()
                FanCurveController.shared.resetCache(for: self.fan.id)
            }
            return
        }
        var speed = notification.userInfo?["speed"] as? Int
        if let percentage = notification.userInfo?["percentage"] as? Int {
            speed = ((Int(self.fan.maxSpeed - self.fan.minSpeed)*percentage)/100) + Int(self.fan.minSpeed)
        }
        
        guard let speed, self.fan.customSpeed != speed else { return }
        
        let slider = NSSlider()
        slider.tag = 4
        slider.maxValue = 30000
        slider.intValue = Int32(speed)
        
        self.sliderCallback(slider)
    }

    @objc private func handleRemoteFanStateDidChange(_ notification: Notification) {
        guard let action = notification.userInfo?["action"] as? String else { return }
        let targetFanId = (notification.userInfo?["fanId"] as? Int) ?? -1
        guard targetFanId < 0 || targetFanId == self.fan.id else { return }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.curveConfig = FanCurveConfig.load(fanId: self.fan.id)
            switch action {
            case "auto":
                self.fan.mode = .automatic
                self.modeButtons?.applyVisualPreset("auto")
                self.toggleCurveView(false)
                self.toggleControlView(false)
            case "curve":
                self.fan.mode = .forced
                self.modeButtons?.applyVisualPreset("curve")
                self.toggleControlView(false)
                self.toggleCurveView(true)
            case "turbo":
                self.fan.mode = .forced
                self.modeButtons?.applyVisualPreset("turbo")
                self.toggleCurveView(false)
                self.toggleControlView(false)
            default:
                break
            }
        }
    }
    
    public func update(_ value: Fan) {
        DispatchQueue.main.async(execute: {
            if (self.window?.isVisible ?? false) || !self.ready {
                self.fan.value = value.value
                
                self.speedView?.update(value, format: self.fanValue)
                if self.curveConfig.enabled, let target = FanCurveController.shared.lastTarget(for: self.fan.id) {
                    self.curveTargetLabel?.stringValue = "\(target) RPM"
                }
                
                if self.resetModeAfterSleep && !value.mode.isAutomatic {
                    if self.sliderValueField?.stringValue.isEmpty != true && self.slider?.doubleValue != value.value {
                        self.slider?.doubleValue = value.value
                        self.sliderValueField?.stringValue = ""
                    }
                    self.modeButtons?.setMode(.forced)
                    self.resetModeAfterSleep = false
                }
                
                self.ready = true
            }
        })
    }
    
    @objc private func installHelper() {
        SMCHelper.shared.install { [weak self] state in
            DispatchQueue.main.async {
                switch state {
                case .enabled:
                    NotificationCenter.default.post(name: .fanHelperState, object: nil, userInfo: ["state": true])
                case .requiresApproval:
                    self?.showApprovalPending()
                case .failed:
                    self?.showInstallFailed()
                    NotificationCenter.default.post(name: .fanHelperState, object: nil, userInfo: ["state": false])
                }
            }
        }
    }
    
    @objc private func openLoginItems() {
        guard #available(macOS 13, *) else { return }
        (self.window as? PopupWindow)?.dismissIfUnlocked()
        SMCHelper.shared.openLoginItems()
    }
    
    private func showApprovalPending() {
        self.helperButton?.title = localizedString("Approve in System Settings ▸ Login Items")
        self.helperButton?.action = #selector(self.openLoginItems)
        
        self.startApprovalPolling()
        
        let alert = NSAlert()
        alert.messageText = localizedString("Fan helper needs your approval")
        alert.informativeText = localizedString("To control the fans, approve the Vitals fan helper administrator prompt.")
        alert.addButton(withTitle: localizedString("OK"))
        alert.runModal()
    }
    
    private func showInstallFailed() {
        let alert = NSAlert()
        alert.messageText = localizedString("Could not enable the fan helper")
        alert.informativeText = localizedString("Administrator authorization is required to install the Vitals SMC fan helper. Try again and confirm the macOS password prompt.")
        alert.addButton(withTitle: localizedString("OK"))
        alert.runModal()
    }
    
    private func startApprovalPolling() {
        self.approvalPollTimer?.invalidate()
        var elapsed: TimeInterval = 0
        self.approvalPollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            elapsed += 2
            if SMCHelper.shared.isInstalled {
                timer.invalidate()
                self?.approvalPollTimer = nil
                DispatchQueue.main.async {
                    self?.helperButton?.title = localizedString("Install fan helper")
                    self?.helperButton?.action = #selector(FanView.installHelper)
                    self?.setupControls(true)
                }
            } else if elapsed >= 60 {
                timer.invalidate()
                self?.approvalPollTimer = nil
            }
        }
    }
    
    private func setupControls(_ isInstalled: Bool? = nil) {
        let helperState = isInstalled ?? SMCHelper.shared.isInstalled
        self.helperInstalled = helperState
        
        if !self.controlState {
            self.helperView?.removeFromSuperview()
            self.controlView?.removeFromSuperview()
            self.curveView?.removeFromSuperview()
            self.buttonsView?.removeFromSuperview()
        } else {
            if helperState {
                self.helperView?.removeFromSuperview()
                if self.fan.maxSpeed != self.fan.minSpeed, let v = self.buttonsView {
                    self.addArrangedSubview(v)
                }
                if self.curveConfig.enabled, let v = self.curveView {
                    self.controlView?.removeFromSuperview()
                    self.addArrangedSubview(v)
                } else if self.fan.mode == .forced, let v = self.controlView {
                    self.curveView?.removeFromSuperview()
                    self.addArrangedSubview(v)
                }
            } else {
                self.buttonsView?.removeFromSuperview()
                self.controlView?.removeFromSuperview()
                self.curveView?.removeFromSuperview()
                if let v = self.helperView {
                    self.addArrangedSubview(v)
                }
            }
        }
        
        let h = self.arrangedSubviews.map({ $0.bounds.height }).reduce(0, +)
        self.setFrameSize(NSSize(width: self.frame.width, height: h + self.horizontalMargin))
        self.sizeCallback()
    }
    
    @objc private func changeHelperState(_ notification: Notification) {
        guard let state = notification.userInfo?["state"] as? Bool else { return }
        self.setupControls(state)
    }
    
    @objc private func recheckHelperState() {
        guard SMCHelper.shared.isInstalled != self.helperInstalled else { return }
        self.setupControls()
    }
    
    @objc private func controlCallback(_ notification: Notification) {
        guard let state = notification.userInfo?["state"] as? Bool else { return }
        self.controlState = state
        self.setupControls()
    }
}

private class ModeButtons: NSStackView {
    public var callback: (FanMode) -> Void = {_ in }
    public var curveCallback: () -> Void = {}
    public var turbo: () -> Void = {}
    public var off: () -> Void = {}
    
    private var fansSyncState: Bool { Store.shared.bool(key: "Sensors_fansSync", defaultValue: false) }
    
    private var modes: ModeSwitch
    
    private var offBtn: NSButton
    private var turboBtn: NSButton
    
    public init(frame: NSRect, mode: FanMode, curveEnabled: Bool = false) {
        self.modes = .init(mode, curveEnabled: curveEnabled)
        
        self.offBtn = NSButton(image: iconFromSymbol(name: "nosign", scale: .medium), target: nil, action: #selector(self.offMode))
        self.turboBtn = NSButton(image: iconFromSymbol(name: "snowflake", scale: .large), target: nil, action: #selector(self.turboMode))
        
        super.init(frame: frame)
        
        self.orientation = .horizontal
        self.alignment = .centerY
        self.distribution = .fillProportionally
        self.spacing = 0
        self.wantsLayer = true
        self.layer?.cornerRadius = Constants.Popup.radius
        self.edgeInsets = .init(top: 0, left: Constants.Popup.margins/2, bottom: 0, right: Constants.Popup.margins/2)
        
        self.modes.autoCallback = { [weak self] in
            if let self {
                self.offBtn.state = .off
                self.turboBtn.state = .off
                self.callback(.automatic)
            }
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["mode": "automatic"])
            NotificationCenter.default.post(name: .checkFanModes, object: nil)
        }
        self.modes.manualCallback = { [weak self] in
            if let self {
                self.offBtn.state = .off
                self.turboBtn.state = .off
                self.callback(.forced)
            }
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["mode": "forced"])
        }
        self.modes.curveCallback = { [weak self] in
            if let self {
                self.offBtn.state = .off
                self.turboBtn.state = .off
                self.curveCallback()
            }
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["mode": "curve"])
        }
        
        self.offBtn.setButtonType(.toggle)
        self.offBtn.isBordered = false
        self.offBtn.target = self
        
        self.turboBtn.setButtonType(.toggle)
        self.turboBtn.isBordered = false
        self.turboBtn.target = self
        
        self.addArrangedSubview(self.modes)
        self.addArrangedSubview(self.offBtn)
        self.addArrangedSubview(self.turboBtn)
        
        NSLayoutConstraint.activate([
            self.modes.heightAnchor.constraint(equalTo: self.heightAnchor, constant: -Constants.Popup.margins),
            self.offBtn.widthAnchor.constraint(equalToConstant: 26),
            self.offBtn.heightAnchor.constraint(equalToConstant: self.frame.height),
            self.turboBtn.widthAnchor.constraint(equalToConstant: 26),
            self.turboBtn.heightAnchor.constraint(equalToConstant: self.frame.height)
        ])
        
        NotificationCenter.default.addObserver(self, selector: #selector(self.syncFanMode), name: .syncFansControl, object: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self)
    }
    
    override func updateLayer() {
        self.layer?.backgroundColor = (self.isDarkMode ? NSColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 0.25) : NSColor(red: 245/255, green: 245/255, blue: 245/255, alpha: 1)).cgColor
    }
    
    @objc private func offMode(_ sender: NSButton) {
        if sender.state.rawValue == 0 {
            self.offBtn.state = .on
            return
        }
        
        if !Store.shared.bool(key: "Sensors_turnOffFanAlert", defaultValue: false) {
            let alert = NSAlert()
            alert.messageText = localizedString("Turn off fan")
            alert.informativeText = localizedString("You are going to turn off the fan. This is not recommended action that can damage your mac, are you sure you want to do that?")
            alert.showsSuppressionButton = true
            alert.addButton(withTitle: localizedString("Turn off"))
            alert.addButton(withTitle: localizedString("Cancel"))
            
            if alert.runModal() == .alertFirstButtonReturn {
                if let suppressionButton = alert.suppressionButton, suppressionButton.state == .on {
                    Store.shared.set(key: "Sensors_turnOffFanAlert", value: true)
                }
                self.toggleOffMode(sender)
            } else {
                self.offBtn.state = .off
            }
        } else {
            self.toggleOffMode(sender)
        }
    }
    
    private func toggleOffMode(_ sender: NSButton) {
        self.modes.change()
        self.offBtn.state = .on
        self.turboBtn.state = .off
        self.off()
        
        if sender.tag != 4 {
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["mode": "off"])
        }
    }
    
    @objc private func turboMode(_ sender: NSButton) {
        if sender.state.rawValue == 0 {
            self.turboBtn.state = .on
            return
        }
        
        self.modes.change()
        self.offBtn.state = .off
        self.turboBtn.state = .on
        self.turbo()
        
        if sender.tag != 4 {
            NotificationCenter.default.post(name: .syncFansControl, object: nil, userInfo: ["mode": "turbo"])
        }
    }
    
    @objc private func syncFanMode(_ notification: Notification) {
        guard let mode = notification.userInfo?["mode"] as? String, self.fansSyncState else {
            return
        }
        
        if mode == "automatic" {
            self.setMode(.automatic)
        } else if mode == "forced" {
            self.setMode(.forced)
        } else if mode == "curve" {
            self.modes.change(curve: true)
            self.offBtn.state = .off
            self.turboBtn.state = .off
            self.curveCallback()
        } else if mode == "off" {
            let btn = NSButton()
            btn.state = .on
            btn.tag = 4
            self.offMode(btn)
        } else if mode == "turbo" {
            let btn = NSButton()
            btn.state = .on
            btn.tag = 4
            self.turboMode(btn)
        }
    }
    
    public func setMode(_ mode: FanMode) {
        if mode.isAutomatic {
            self.modes.change(auto: true)
            self.offBtn.state = .off
            self.turboBtn.state = .off
            self.callback(.automatic)
        } else if mode == .forced {
            self.modes.change(manual: true)
            self.offBtn.state = .off
            self.turboBtn.state = .off
            self.callback(.forced)
        }
    }

    public func applyVisualPreset(_ action: String) {
        switch action {
        case "auto":
            self.modes.change(auto: true)
            self.offBtn.state = .off
            self.turboBtn.state = .off
        case "curve":
            self.modes.change(curve: true)
            self.offBtn.state = .off
            self.turboBtn.state = .off
        case "turbo":
            self.modes.change()
            self.offBtn.state = .off
            self.turboBtn.state = .on
        default:
            break
        }
    }
}

private class ModeSwitch: NSStackView {
    public var autoCallback: (() -> Void)?
    public var manualCallback: (() -> Void)?
    public var curveCallback: (() -> Void)?
    
    private var autoBtn: NSButton = {
        let button: NSButton = NSButton(title: localizedString("Auto"), target: nil, action: #selector(ModeSwitch.autoMode))
        button.setButtonType(.toggle)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = Constants.Popup.radius
        button.layer?.backgroundColor = NSColor.clear.cgColor
        button.attributedTitle = NSAttributedString(string: localizedString("Auto"), attributes: [
            .foregroundColor: NSColor.secondaryLabelColor,
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
        ])
        return button
    }()
    
    private var manualBtn: NSButton = {
        let button: NSButton = NSButton(title: localizedString("Manual"), target: nil, action: #selector(ModeSwitch.manualMode))
        button.setButtonType(.toggle)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = Constants.Popup.radius
        button.layer?.backgroundColor = NSColor.clear.cgColor
        button.attributedTitle = NSAttributedString(string: localizedString("Manual"), attributes: [
            .foregroundColor: NSColor.secondaryLabelColor,
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
        ])
        return button
    }()

    private var curveBtn: NSButton = {
        let button: NSButton = NSButton(title: localizedString("Curve"), target: nil, action: #selector(ModeSwitch.curveMode))
        button.setButtonType(.toggle)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = Constants.Popup.radius
        button.layer?.backgroundColor = NSColor.clear.cgColor
        button.attributedTitle = NSAttributedString(string: localizedString("Curve"), attributes: [
            .foregroundColor: NSColor.secondaryLabelColor,
            .font: NSFont.systemFont(ofSize: 11, weight: .semibold)
        ])
        return button
    }()
    
    private var selectedColor: CGColor {
        (self.isDarkMode ? NSColor(red: 95/255, green: 95/255, blue: 95/255, alpha: 1) : .textBackgroundColor).cgColor
    }
    
    init(_ mode: FanMode, curveEnabled: Bool = false) {
        super.init(frame: .zero)
        
        self.orientation = .horizontal
        self.alignment = .centerY
        self.distribution = .fillEqually
        self.wantsLayer = true
        self.layer?.cornerRadius = Constants.Popup.radius
        self.spacing = 0
        self.edgeInsets = .init(top: 2, left: 2, bottom: 2, right: 2)
        
        self.autoBtn.target = self
        self.autoBtn.state = (!curveEnabled && mode.isAutomatic) ? .on : .off
        self.autoBtn.layer?.backgroundColor = self.autoBtn.state == .on ? self.selectedColor : NSColor.clear.cgColor
        
        self.manualBtn.target = self
        self.manualBtn.state = (!curveEnabled && mode == .forced) ? .on : .off
        self.manualBtn.layer?.backgroundColor = self.manualBtn.state == .on ? self.selectedColor : NSColor.clear.cgColor

        self.curveBtn.target = self
        self.curveBtn.state = curveEnabled ? .on : .off
        self.curveBtn.layer?.backgroundColor = self.curveBtn.state == .on ? self.selectedColor : NSColor.clear.cgColor
        
        self.addArrangedSubview(self.autoBtn)
        self.addArrangedSubview(self.manualBtn)
        self.addArrangedSubview(self.curveBtn)
        
        NSLayoutConstraint.activate([
            self.autoBtn.heightAnchor.constraint(equalTo: self.heightAnchor, constant: -4),
            self.manualBtn.heightAnchor.constraint(equalTo: self.heightAnchor, constant: -4),
            self.curveBtn.heightAnchor.constraint(equalTo: self.heightAnchor, constant: -4)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func updateLayer() {
        self.layer?.backgroundColor = (self.isDarkMode ? NSColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 0.25) : NSColor(red: 225/255, green: 225/255, blue: 225/255, alpha: 1)).cgColor
        self.autoBtn.layer?.backgroundColor = self.autoBtn.state == .on ? self.selectedColor : NSColor.clear.cgColor
        self.manualBtn.layer?.backgroundColor = self.manualBtn.state == .on ? self.selectedColor : NSColor.clear.cgColor
        self.curveBtn.layer?.backgroundColor = self.curveBtn.state == .on ? self.selectedColor : NSColor.clear.cgColor
    }
    
    public func change(auto: Bool = false, manual: Bool = false, curve: Bool = false) {
        self.autoBtn.state = auto ? .on : .off
        self.manualBtn.state = manual ? .on : .off
        self.curveBtn.state = curve ? .on : .off
        
        self.autoBtn.layer?.backgroundColor = auto ? self.selectedColor : NSColor.clear.cgColor
        self.manualBtn.layer?.backgroundColor = manual ? self.selectedColor : NSColor.clear.cgColor
        self.curveBtn.layer?.backgroundColor = curve ? self.selectedColor : NSColor.clear.cgColor
    }
    
    @objc private func autoMode() {
        self.change(auto: true)
        self.autoCallback?()
    }
    
    @objc private func manualMode() {
        self.change(manual: true)
        self.manualCallback?()
    }

    @objc private func curveMode() {
        self.change(curve: true)
        self.curveCallback?()
    }
}
