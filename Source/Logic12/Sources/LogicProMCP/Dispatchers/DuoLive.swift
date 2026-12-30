import AppKit
import ApplicationServices
import Foundation

/// All writes target native controls in one captured window. Never save, reopen,
/// send global keys, start transport, change automation modes or edit ProjectData.
final class DuoLive {
    typealias E = AXUIElement
    struct Stop: Error {
        let why: String
        init(_ why: String) { self.why = why }
    }
    let input: [String: Any]
    let command: String
    let started = ProcessInfo.processInfo.systemUptime
    var info: [String: Any]
    var attempted = false
    var confirmed = false
    var allowPlaying = false
    var playing = false
    var index = 0
    var name = ""
    var path = ""
    var initialPosition = ""
    var app: E!
    var window: E!
    var header: E!
    var record: E!
    var play: E!
    var clock: [E] = []
    init(_ cmd: String, _ args: [String: Any]) {
        input = args
        command = cmd
        info = [
            "operation": "project." + cmd, "saved": false, "project_reopened": false,
            "write_attempted": false, "disk_verified": false,
        ]
    }
    static func run(_ cmd: String, _ args: [String: Any]) -> ChannelResult {
        let task = DuoLive(cmd, args)
        do { return try task.execute() } catch {
            task.info["write_attempted"] = task.attempted
            task.info["verified"] = false
            task.info["inspect_before_retry"] = task.attempted
            let why = (error as? Stop)?.why ?? "Unable to read the current Logic controls"
            if task.attempted {
                task.info["hint"] = why + ". Partial changes are possible. Inspect the project before retrying."
                return .error(HonestContract.encodeStateC(error: .readbackMismatch, hint: why, extras: task.info))
            }
            return .error(HonestContract.encodeStateC(error: .invalidParams, hint: why, extras: task.info))
        }
    }
    func raw(_ e: E, _ k: String) -> CFTypeRef? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, k as CFString, &v) == .success else { return nil }
        return v
    }
    func text(_ e: E, _ key: String = "AXValue") -> String {
        let v = raw(e, key)
        return (v as? String) ?? (v as? NSNumber)?.stringValue ?? ""
    }
    func role(_ e: E) -> String { text(e, "AXRole") }
    func desc(_ e: E) -> String { text(e, "AXDescription") }
    func children(_ e: E) -> [E] { raw(e, "AXChildren") as? [E] ?? [] }
    func elem(_ e: E, _ k: String) -> E? {
        guard let v = raw(e, k), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! E)
    }
    func one(_ list: [E], _ why: String) throws -> E {
        guard list.count == 1, let e = list.first else { throw Stop(why) }
        return e
    }
    func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }
    func flag(_ key: String) throws -> Bool {
        guard let value = input[key] else { return false }
        guard CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID(), let b = value as? Bool else {
            throw Stop(key + " must be boolean")
        }
        return b
    }
    func number(_ key: String) throws -> Double {
        guard let n = input[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite
        else { throw Stop(key + " must be a finite number") }
        return n.doubleValue
    }
    func integer(_ key: String, _ range: ClosedRange<Int>) throws -> Int {
        guard let n = Int(exactly: try number(key)), range.contains(n) else { throw Stop("Invalid " + key) }
        return n
    }
    func string(_ key: String) throws -> String {
        guard let s = input[key] as? String, !s.isEmpty else { throw Stop("Missing " + key) }
        return s
    }
    func position(_ s: String) throws -> String {
        let p = s.split(whereSeparator: { $0.isWhitespace }).compactMap { Int($0) }
        guard p.count == 4, p.allSatisfy({ $0 > 0 }), p.map(String.init).joined(separator: " ") == s else {
            throw Stop("Position needs four positive integers, e.g. 1 2 1 1")
        }
        return s
    }
    func now() throws -> String { try position(clock.map { text($0) }.joined(separator: " ")) }
    func sameWindow() -> Bool {
        guard let win = elem(app, "AXMainWindow"), CFEqual(win, window),
            let focus = elem(app, "AXFocusedWindow"), CFEqual(focus, window),
            let url = URL(string: text(win, "AXDocument")), url.isFileURL, normalized(url.path) == path,
            (raw(win, "AXSheets") as? [E] ?? []).isEmpty, text(win, "AXModal") != "1"
        else { return false }
        return true
    }
    func selection() throws -> E {
        guard case .read(let headers) = AXLogicProElements.allTrackHeadersRead(in: window),
            headers.indices.contains(index), headers.allSatisfy({ ["0", "1"].contains(text($0, "AXSelected")) }),
            headers.filter({ text($0, "AXSelected") == "1" }).count == 1, text(headers[index], "AXSelected") == "1",
            children(headers[index]).filter({ role($0) == "AXTextField" && desc($0) == name }).count == 1
        else { throw Stop("Select exactly the requested track. Check its zero-based index and exact name") }
        return headers[index]
    }
    func guardLive(_ full: Bool = false) throws {
        guard ProcessInfo.processInfo.systemUptime - started < 14, !Task.isCancelled,
            OperationTraceContext.automationInterruption == nil,
            sameWindow(), text(record) == "0", text(play) == (playing ? "1" : "0"),
            text(header, "AXSelected") == "1"
        else { throw Stop("Window, transport, track, deadline or write ownership changed") }
        if full {
            guard CFEqual(try selection(), header), !AXLogicProElements.dialogPresent(runtime: .production) else {
                throw Stop("Track layout changed or a dialog is open")
            }
        }
    }
    func authorize() throws {
        try guardLive(true)
        guard confirmed, OperationTraceContext.admitAutomation("project." + command) else {
            throw Stop("No write authorization")
        }
        attempted = true
        info["write_attempted"] = true
    }
    func execute() throws -> ChannelResult {
        confirmed = try flag("confirmed")
        allowPlaying = try flag("allow_playing")
        let isCC = command == "cc_set_live"
        let reading = command == "live_status"
        guard reading || isCC || command == "automation_set_live" else { throw Stop("Unknown live command") }
        let common: Set<String> = [
            "path", "index", "expected_name", "confirmed", "allow_playing", "position", "value",
        ]
        guard
            Set(input.keys).isSubset(
                of: common.union(isCC ? ["region", "cc", "midi_channel", "create"] : ["parameter"]))
        else { throw Stop("Unexpected parameter") }
        if reading && !input.isEmpty { throw Stop("live_status takes no parameters") }
        if !reading {
            let project = try string("path")
            guard project.hasPrefix("/"), project.hasSuffix(".logicx") || project.hasSuffix(".logicx/") else {
                throw Stop("Specify absolute path of the open .logicx")
            }
            path = normalized(project)
            index = try integer("index", 0...4095)
            name = try string("expected_name")
        }
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: LogicProTarget.current.bundleID)
        guard apps.count == 1, let target = apps.first, AXIsProcessTrusted() else {
            throw Stop("Require one running Logic and Accessibility permission")
        }
        app = AXUIElementCreateApplication(target.processIdentifier)
        guard let win = elem(app, "AXMainWindow") else { throw Stop("No Logic project window") }
        window = win
        if reading {
            guard let url = URL(string: text(win, "AXDocument")), url.isFileURL, url.path.hasSuffix(".logicx") else {
                throw Stop("Open a named Logic project with a file path")
            }
            path = normalized(url.path)
            guard case .read(let headers) = AXLogicProElements.allTrackHeadersRead(in: win),
                let selected = headers.firstIndex(where: { text($0, "AXSelected") == "1" })
            else { throw Stop("Select a track") }
            index = selected
            name = desc(
                try one(
                    children(headers[selected]).filter { role($0) == "AXTextField" }, "Cannot identify the track name"
                ))
        }
        guard sameWindow() else {
            throw Stop("Focus the requested Logic Tracks window, check path and dismiss dialogs")
        }
        let bar = try one(
            children(win).filter {
                role($0) == "AXGroup" && ["控制条", "Control Bar", "Control bar"].contains(desc($0))
            }, "Show the Logic control bar")
        let controls = children(bar)
        func check(_ names: [String]) throws -> E {
            try one(
                controls.filter { role($0) == "AXCheckBox" && names.contains(text($0, "AXTitle")) },
                "Show Play and Record controls")
        }
        record = try check(["录音", "Record"])
        play = try check(["播放", "Play"])
        playing = text(play) == "1"
        guard text(record) == "0", !playing || allowPlaying || !confirmed else {
            throw Stop("Stop recording. Playback edits require allow_playing:true")
        }
        let lcd = controls.filter { role($0) == "AXGroup" }.flatMap { children($0) }.filter {
            role($0) == "AXGroup" && ["播放头位置", "Playhead Position", "Playhead position"].contains(desc($0))
        }
        let groups = lcd.map { children($0) }.filter {
            $0.count == 4 && $0.allSatisfy { role($0) == "AXSlider" } && desc($0[3]).lowercased().hasPrefix("tick")
        }
        guard groups.count == 1 else { throw Stop("Show bar/beat/division/tick in the Logic control bar") }
        clock = groups[0]
        initialPosition = try now()
        header = try selection()
        try guardLive(true)
        info["path"] = path
        info["track_index"] = index
        info["track_name"] = name
        info["playing"] = playing
        info["playhead_before"] = initialPosition
        if reading {
            info["read_only"] = true
            info["position"] = initialPosition
            info["allow_playing_required"] = playing
            info["expected_name"] = name
            info["index"] = index
            for e in children(header) {
                if role(e) == "AXPopUpButton" && ["自动化参数", "Automation Parameter"].contains(desc(e)) {
                    info["lane"] = text(e)
                }
                if role(e) == "AXPopUpButton" && ["自动化模式", "Automation Mode"].contains(desc(e)) {
                    info["mode"] = text(e)
                }
            }
            if let v = AXLogicProElements.findVolumeFader(in: header, requireUnique: true) {
                info["volume"] = text(v, "AXValueDescription")
            }
            if let v = AXLogicProElements.findPanControlInHeader(header) {
                info["pan_display"] = text(v, "AXValueDescription")
            }
            do { try visibleEvents() } catch {
                info["events_unavailable"] = (error as? Stop)?.why ?? "Event list unavailable"
            }
            try guardLive(true)
            return .success(HonestContract.encodeStateA(extras: info))
        }
        info["preview"] = !confirmed
        return try isCC ? ccEdit() : automate()
    }
    func preview() -> ChannelResult {
        info["applied"] = false
        info["verified"] = false
        info["hint"] = "Inspection only. To write after reviewing, repeat with confirmed:true."
        return .success(HonestContract.encodeStateA(extras: info))
    }

    func automationMenu() throws -> E {
        guard let top = elem(app, "AXMenuBar") else { throw Stop("No menu bar") }
        let mix = try one(
            children(top).filter { ["混音", "Mix"].contains(text($0, "AXTitle")) }, "Mix menu unavailable")
        let create = try one(
            children(mix).flatMap { children($0) }.filter {
                ["创建轨道自动化", "Create Track Automation"].contains(text($0, "AXTitle"))
            }, "Create Track Automation unavailable")
        let titles = [
            "为可视参数创建 1 个自动化点", "Create 1 Automation Point for Visible Parameter",
            "Create 1 Automation Point for Visible Parameter at Playhead",
        ]
        let item = try one(
            children(create).flatMap { children($0) }.filter { titles.contains(text($0, "AXTitle")) },
            "Visible parameter automation command unavailable")
        guard text(item, "AXEnabled") == "1" else { throw Stop("Visible parameter action disabled") }
        return item
    }
    func undoTitle() -> String {
        guard let top = elem(app, "AXMenuBar"),
            let edit = children(top).first(where: { ["编辑", "Edit"].contains(text($0, "AXTitle")) }),
            let first = children(edit).flatMap({ children($0) }).first
        else { return "" }
        return text(first, "AXTitle")
    }
    func automate() throws -> ChannelResult {
        let param = try string("parameter")
        let value = try number("value")
        let volume = param == "volume"
        guard (volume && (-60.0...0.0).contains(value)) || (param == "pan" && (-1.0...1.0).contains(value)) else {
            throw Stop("Require volume in -60...0 dB or pan in -1...1")
        }
        if input["position"] != nil {
            guard !playing, try position(string("position")) == initialPosition else {
                throw Stop("Move the stopped playhead to the requested position first")
            }
        }
        let controls = children(header)
        let trackMode = controls.filter { role($0) == "AXButton" && desc($0) == "Track" }.count == 1
        let enabled =
            controls.filter {
                role($0) == "AXCheckBox" && ["启用自动化", "Enable Automation"].contains(desc($0)) && text($0) == "1"
            }.count == 1
        guard trackMode || (enabled && !controls.contains(where: { ["Region", "片段"].contains(desc($0)) })) else {
            throw Stop("Show automation (A) and choose Track, not Region")
        }
        let mode = try one(
            controls.filter { role($0) == "AXPopUpButton" && ["自动化模式", "Automation Mode"].contains(desc($0)) },
            "Show automation mode")
        let lane = try one(
            controls.filter { role($0) == "AXPopUpButton" && ["自动化参数", "Automation Parameter"].contains(desc($0)) },
            "Show automation parameter")
        let visible = text(lane)
        let allowed = volume ? ["音量", "Volume"] : ["Pan", "声像", "平衡", "Balance", "Pan/Balance", "声像/平衡"]
        guard text(mode) == "Read", allowed.contains(visible) else {
            throw Stop("Choose Read and show the requested absolute automation lane. Current lane: " + visible)
        }
        guard
            let slider = volume
                ? AXLogicProElements.findVolumeFader(in: header, requireUnique: true)
                : AXLogicProElements.findPanControlInHeader(header)
        else { throw Stop("Enlarge the track header to expose the requested fader") }
        let menu = try automationMenu()
        info["parameter"] = param
        info["requested"] = value
        info["before"] = text(slider, "AXValueDescription")
        info["write_method"] = "native_visible_parameter_point"
        info["lane"] = visible
        if !confirmed { return preview() }
        func current() -> Bool {
            guard (try? guardLive()) != nil, text(mode) == "Read", text(lane) == visible,
                let parent = elem(slider, "AXParent"), CFEqual(parent, header),
                playing || (try? now()) == initialPosition
            else { return false }
            return true
        }
        try authorize()
        let move = AccessibilityChannel.moveSlider(
            slider, to: volume ? .level(value) : .pan(value), runtime: .production, isCurrent: current,
            extras: ["operation": "project.automation_set_live"])
        let receipt = (try? JSONSerialization.jsonObject(with: Data(move.message.utf8))) as? [String: Any] ?? [:]
        info["fader"] = receipt
        info["point_command_sent"] = false
        guard move.isSuccess, receipt["verified"] as? Bool == true, current() else {
            throw Stop("Fader did not reach target. No point command sent")
        }
        let landed = text(slider)
        guard !landed.isEmpty else { throw Stop("Fader value disappeared before point command") }
        let beforeUndo = undoTitle()
        try guardLive(true)
        let action = try automationMenu()
        guard text(action, "AXTitle") == text(menu, "AXTitle"), current(), text(slider) == landed else {
            throw Stop("Automation target changed")
        }
        info["point_position_before"] = try now()
        guard OperationTraceContext.admitAutomation("live-point"),
            AXUIElementPerformAction(action, "AXPress" as CFString) == .success
        else {
            throw Stop("Logic did not acknowledge point creation")
        }
        info["point_command_sent"] = true
        usleep(95_000)
        try guardLive(true)
        info["point_position_after"] = try now()
        var afterUndo = undoTitle()
        for _ in 0..<6 where afterUndo == beforeUndo && !playing {
            usleep(55_000)
            afterUndo = undoTitle()
        }
        try guardLive(true)
        info["undo_menu_changed"] = afterUndo != beforeUndo
        info["automation_display"] =
            children(header).first(where: {
                role($0) == "AXButton" && ["自动化值", "Automation Value"].contains(desc($0))
            }).map { text($0, "AXValueDescription") } ?? ""
        info["undo_reports_point"] = afterUndo.contains("自动化点") || afterUndo.lowercased().contains("automation point")
        info["observed"] = text(slider, "AXValueDescription")
        info["fader_verified"] = text(slider) == landed
        info["point_verified"] = false
        info["hint"] =
            "Logic accepted the point command. Fader and Undo menu are indirect evidence. Check the lane before repeating. The project was not saved."
        return .success(HonestContract.encodeStateB(reason: .readbackUnavailable, extras: info))
    }

    struct Row {
        let row: E, channel: E, number: E, value: E
        let pos: String
    }
    func numberValue(_ e: E) throws -> Int {
        guard let n = Int(text(e, "AXValueDescription")) else { throw Stop("Unreadable event slider") }
        return n
    }
    func coords(_ row: E) throws -> Row? {
        let cells = children(row)
        guard cells.count >= 8, let type = children(cells[3]).first else {
            throw Stop("Show the standard Event List columns")
        }
        guard ["控制", "控制器", "Control", "Controller", "Control Change"].contains(desc(type)) else { return nil }
        guard let pos = children(cells[2]).first, let ch = children(cells[4]).first,
            let num = children(cells[5]).first, let level = children(cells[6]).first,
            role(pos) == "AXGroup", [ch, num, level].allSatisfy({ role($0) == "AXSlider" })
        else { throw Stop("Unexpected controller row") }
        let p = try position(desc(pos).split(whereSeparator: { $0.isWhitespace }).joined(separator: " "))
        return Row(row: row, channel: ch, number: num, value: level, pos: p)
    }
    func ccEdit() throws -> ChannelResult {
        let region = try string("region")
        let pos = try position(string("position"))
        let cc = try integer("cc", 0...119)
        let channel = try integer("midi_channel", 1...16)
        let goal = try integer("value", 0...127)
        let create = try flag("create")
        let (controls, pathLabel, enabled, table) = try eventPanel()
        return try writeCC(controls, pathLabel, enabled, table, region, pos, cc, channel, goal, create)
    }
    func visibleEvents() throws {
        let (_, label, enabled, table) = try eventPanel()
        guard !text(label).isEmpty, text(enabled) == "1", let rows = raw(table, "AXRows") as? [E],
            let visible = raw(table, "AXVisibleRows") as? [E]
        else { throw Stop("Enter one MIDI region and show controllers") }
        let region = text(label)
        var output = [[String: Any]]()
        for row in visible.prefix(256) {
            if let r = try coords(row) {
                output.append([
                    "position": r.pos, "midi_channel": try numberValue(r.channel), "cc": try numberValue(r.number),
                    "value": try numberValue(r.value),
                ])
            }
        }
        guard text(label) == region else { throw Stop("Event List changed") }
        info["event_list_region"] = region
        info["visible_controllers"] = output
        info["visible_only"] = true
        info["all_rows_in_view"] = visible.count == rows.count && rows.count <= 256
        info["event_count"] = rows.count
    }
    func eventPanel() throws -> ([E], E, E, E) {
        let panes = children(window).flatMap { children($0) }.filter { p in
            role(p) == "AXGroup"
                && children(p).contains {
                    role($0) == "AXStaticText" && ["片段路径", "Region Path", "Region path"].contains(desc($0))
                }
        }
        let pane = try one(panes, "Open List Editors (D) > Event, inside the selected MIDI region")
        let controls = children(pane)
        let pathLabel = try one(
            controls.filter {
                role($0) == "AXStaticText" && ["片段路径", "Region Path", "Region path"].contains(desc($0))
            }, "Missing region path")
        let enabled = try one(
            controls.filter {
                role($0) == "AXCheckBox" && ["控制器", "Controller", "Controllers"].contains(text($0, "AXTitle"))
            }, "Show controller events")
        let group = try one(
            controls.filter { role($0) == "AXGroup" && ["事件", "Events", "Event"].contains(desc($0)) },
            "Open the Event List")
        let table = try one(
            children(group).flatMap { children($0) }.filter { role($0) == "AXTable" },
            "Cannot locate the Event List table")
        return (controls, pathLabel, enabled, table)
    }
    func writeCC(
        _ controls: [E], _ pathLabel: E, _ enabled: E, _ table: E, _ region: String, _ pos: String, _ cc: Int,
        _ channel: Int, _ goal: Int, _ create: Bool
    ) throws -> ChannelResult {
        func lockRegion() throws {
            guard text(pathLabel) == region, text(enabled) == "1", let win = elem(table, "AXWindow"),
                CFEqual(win, window)
            else { throw Stop("Controller filter, window or event region changed") }
            var candidates = [E]()
            func visit(_ node: E, _ depth: Int) {
                if depth == 0 { return }
                for c in children(node) {
                    let r = role(c)
                    if r == "AXLayoutArea" && desc(c) == desc(header) {
                        for item in children(c) where role(item) == "AXLayoutItem" {
                            let labels = children(item).filter { role($0) == "AXTextField" }
                            if labels.count == 1 && desc(labels[0]) == region { candidates.append(item) }
                        }
                    } else if ["AXGroup", "AXSplitGroup", "AXScrollArea"].contains(r) {
                        visit(c, depth - 1)
                    }
                }
            }
            visit(window, 9)
            guard candidates.count == 1, text(candidates[0], "AXSelected") == "1" else {
                throw Stop(
                    "Select a unique MIDI region with that name on this track and hide automation (A) if the lane obscures the region"
                )
            }
        }
        func allRows() throws -> [E] {
            guard let rows = raw(table, "AXRows") as? [E], rows.count <= 256,
                let visible = raw(table, "AXVisibleRows") as? [E], visible.count == rows.count,
                let selected = raw(table, "AXSelectedRows") as? [E], selected.count <= 1
            else { throw Stop("Show all events (max 256) and deselect multiple Event List rows") }
            return rows
        }
        func matching(_ rows: [E]) throws -> [Row] { try rows.compactMap { try coords($0) }.filter { $0.pos == pos } }
        try lockRegion()
        let before = try allRows()
        info["events_before"] = before.count
        let here = try matching(before)
        info["position"] = pos
        info["region"] = region
        info["cc"] = cc
        info["midi_channel"] = channel
        info["requested"] = goal
        info["create"] = create
        // The list creates a controller using Logic's last-used settings. Identify the
        // new event by position, not row index, before touching any slider.
        let target: Row
        if create {
            guard !playing, initialPosition == pos, before.count < 256, here.isEmpty else {
                throw Stop("Creation requires a stopped playhead at an empty CC position")
            }
            guard
                let b = controls.firstIndex(where: {
                    role($0) == "AXButton" && ["创建新事件", "Create New Event", "Create new event"].contains(desc($0))
                }),
                controls.indices.contains(b + 1), role(controls[b + 1]) == "AXPopUpButton",
                ["控制器", "Controller", "Control"].contains(text(controls[b + 1])),
                text(controls[b], "AXEnabled") == "1"
            else { throw Stop("Choose Controller beside the Event List + button before creating a CC") }
            if !confirmed { return preview() }
            try authorize()
            try lockRegion()
            guard try now() == pos, try allRows().count == before.count, try matching(allRows()).isEmpty,
                ["控制器", "Controller", "Control"].contains(text(controls[b + 1])),
                AXUIElementPerformAction(controls[b], "AXPress" as CFString) == .success
            else { throw Stop("Could not create controller at playhead") }
            usleep(120_000)
            try guardLive(true)
            try lockRegion()
            let added = try allRows()
            let found = try matching(added)
            guard added.count == before.count + 1, found.count == 1 else {
                throw Stop("New CC was not uniquely visible")
            }
            target = found[0]
            info["inserted"] = true
        } else {
            let found = try here.filter { try numberValue($0.channel) == channel && numberValue($0.number) == cc }
            guard found.count == 1 else { throw Stop("Require exactly one CC at that channel, position and number") }
            target = found[0]
            info["before"] = try numberValue(target.value)
            guard let selected = raw(table, "AXSelectedRows") as? [E],
                selected.isEmpty || (selected.count == 1 && CFEqual(selected[0], target.row))
            else { throw Stop("Deselect the unrelated event before editing") }
            if try numberValue(target.value) == goal && confirmed {
                info["observed"] = goal
                info["verify_source"] = "live_event_list"
                info["changed"] = false
                return .success(HonestContract.encodeStateA(extras: info))
            }
            if !confirmed { return preview() }
            try authorize()
        }
        // Logic interprets numeric AX writes as one step. Sending the full target
        // once can acknowledge success while moving only a single MIDI unit.
        func adjust(_ control: E, _ dest: Int, _ isLevel: Bool) throws {
            for _ in 0..<130 {
                try guardLive()
                guard text(pathLabel) == region, text(enabled) == "1", let row = try coords(target.row),
                    row.pos == pos,
                    CFEqual(row.value, target.value), CFEqual(row.number, target.number),
                    CFEqual(row.channel, target.channel),
                    let selected = raw(table, "AXSelectedRows") as? [E],
                    selected.isEmpty || (selected.count == 1 && CFEqual(selected[0], target.row))
                else { throw Stop("Event row, position or selection changed") }
                let old = try numberValue(control)
                if old == dest { return }
                if isLevel {
                    guard try numberValue(row.number) == cc, try numberValue(row.channel) == channel else {
                        throw Stop("Wrong controller or MIDI channel")
                    }
                }
                guard (0...127).contains(old) else { throw Stop("Controller value outside MIDI range") }
                let limit = isLevel ? 4_294_967_295 : (CFEqual(control, row.channel) ? 16 : 119)
                let rawValue = NSNumber(value: dest > old ? limit : (CFEqual(control, row.channel) ? 1 : 0))
                guard OperationTraceContext.admitAutomation("live-cc-step"),
                    AXUIElementSetAttributeValue(control, "AXValue" as CFString, rawValue) == .success
                else { throw Stop("Event control refused write") }
                usleep(4000)
                let next = try numberValue(control)
                guard (0...127).contains(next), abs(next - dest) < abs(old - dest) else {
                    throw Stop("Event value did not converge")
                }
            }
            throw Stop("Event adjustment limit reached")
        }
        if create {
            try adjust(target.channel, channel, false)
            try adjust(target.number, cc, false)
        }
        try adjust(target.value, goal, true)
        usleep(65_000)
        try guardLive(true)
        try lockRegion()
        let after = try allRows()
        let found = try matching(after).filter {
            try numberValue($0.channel) == channel && numberValue($0.number) == cc
        }
        guard after.count == before.count + (create ? 1 : 0), found.count == 1,
            try numberValue(found[0].value) == goal
        else { throw Stop("CC readback mismatch") }
        info["observed"] = goal
        info["changed"] = true
        info["event_count"] = after.count
        info["verify_source"] = "live_event_list"
        return .success(HonestContract.encodeStateA(extras: info))
    }
}
