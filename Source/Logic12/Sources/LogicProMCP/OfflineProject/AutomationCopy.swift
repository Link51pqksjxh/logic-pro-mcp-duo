import Foundation
import Darwin

/// Narrow, opt-in writer for saved Logic 12.3 projects. No live Logic session,
/// ownership token, generic project mutation or in-place mode is involved.
enum AutomationCopy {
    typealias Project = LogicProjectData
    typealias Editor = OfflineProjectEditor
    typealias Fields = [String: Any]
    static func fail(_ text: String) -> Project.Failure { .outOfRange(text) }

    static func run(_ input: Fields) -> Editor.Outcome {
        var attempted = false
        do {
            guard Set(input.keys) == ["source", "destination", "mode", "edits", "confirmed"],
                  input["mode"] as? String == "automation_copy", input["confirmed"] as? Bool == true,
                  let path = input["source"] as? String, let dst = input["destination"] as? String,
                  path.hasPrefix("/"), dst.hasPrefix("/"), !path.utf8.contains(0), !dst.utf8.contains(0),
                  let edits = input["edits"] as? [Fields], (1...128).contains(edits.count)
            else { throw fail("Require absolute source and destination, confirmed:true and 1...128 edits") }
            let fm = FileManager.default
            let src = Editor.canonical(URL(fileURLWithPath: path))
            let parent = src.deletingLastPathComponent()
            let raw = URL(fileURLWithPath: dst).standardizedFileURL
            let target = parent.appendingPathComponent(raw.lastPathComponent)
            guard src.pathExtension == "logicx", target.pathExtension == "logicx",
                  Editor.canonical(raw.deletingLastPathComponent()).path == parent.path,
                  !target.lastPathComponent.hasPrefix("."), !fm.fileExists(atPath: target.path)
            else { throw fail("Choose a new sibling .logicx path. Existing projects cannot be replaced.") }
            guard let version = OfflineVersionGate.installedLogicVersion(),
                  version == "12.3" || version.hasPrefix("12.3.") else { throw fail("Requires Logic 12.3.x") }
            let initial = Editor.files(src)
            let source = try Editor.load(src)
            guard source.fileFormat == 2513 else { throw fail("Requires a 2513 project") }
            var data = source, results = [Fields]()
            for e in edits {
                try Task.checkCancellation()
                guard let field = e["field"] as? String else { throw fail("Missing field") }
                if field.hasPrefix("cc_") {
                    results.append(try applyCC(e, field, &data))
                } else {
                    let edit = try parseTrack(e, field)
                    guard let lane = edit.lane else { throw fail("Only track automation and MIDI CC edits") }
                    let target = try data.laneTarget(channel: lane.channel, parameter: lane.parameter, slot: lane.slot)
                    if lane.slot != nil {
                        guard target.plugin != nil, Int(lane.parameter) == nil else {
                            throw fail("Specify a known plug-in parameter by name, not an arbitrary index")
                        }
                    }
                    try edit.apply(to: &data)
                    let home = try data.automationHome(channel: lane.channel)
                    let count = data.lanes(of: home).first { $0.id == target.id }?.points.count ?? 0
                    var info: Fields = ["field": field, "channel": lane.channel, "parameter": target.name,
                                        "point_count": count, "unit": target.scale.unit]
                    if let name = target.plugin { info["plugin"] = name; info["slot"] = lane.slot }
                    results.append(info)
                }
            }
            guard source.bytes != data.bytes else { throw fail("No net change") }
            guard OperationTraceContext.claimDeadlineEffect("automation_copy", rejectTaskCancellationWithoutContext: true)
            else { throw fail("Cancelled before staging") }
            let stage = parent.appendingPathComponent(".lpm-\(UUID().uuidString)")
            attempted = true
            try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? fm.removeItem(at: stage) }
            let copy = stage.appendingPathComponent("copy.logicx")
            try fm.copyItem(at: src, to: copy)
            let file = try Editor.projectDataURL(copy)
            guard file.resolvingSymlinksInPath().path == file.path,
                  try Editor.load(copy).bytes == source.bytes else { throw fail("Linked or changed ProjectData") }
            // No stale crash-recovery state or undo journal from the source document.
            for name in ["Autosave", "Undo Data.nosync"] {
                let url = file.deletingLastPathComponent().appendingPathComponent(name)
                if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
            }
            try Data(data.bytes).write(to: file, options: .atomic)
            guard try Editor.load(copy).bytes == data.bytes, Editor.files(src) == initial,
                  try Editor.load(src).bytes == source.bytes else { throw fail("Source changed or readback failed") }
            try Task.checkCancellation()
            guard renamex_np(copy.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
                throw fail("Could not publish new project without overwriting an existing path")
            }
            return .init(success: true, json: ["mode": "automation_copy", "success": true, "state": "B",
                "verified": false, "disk_readback": true, "logic_resave_verified": false,
                "write_attempted": true, "source_unchanged": true, "includes_unsaved_edits": false,
                "path": target.path, "edits": results, "file_format": data.fileFormat])
        } catch {
            return .init(success: false, json: ["mode": "automation_copy", "success": false, "state": "C",
                "error": "automation_copy_failed", "hint": "\(error)", "verified": false, "write_attempted": attempted])
        }
    }

    static func parseTrack(_ e: Fields, _ field: String) throws -> TimelineEdit {
        let place: Set<String> = ["bar","tick","marker"]
        let span: Set<String> = ["from_bar","to_bar","from_tick","to_tick","from_marker","to_marker"]
        var keys: Set<String> = ["field","channel","parameter","slot","unit"]
        switch field {
        case "automation_set":
            keys.insert("points")
            guard let list = e["points"] as? [Fields], list.count <= 65536 else { throw fail("Invalid points") }
            for p in list {
                guard Set(p.keys).isSubset(of: place.union(["value","tick_fraction"])) else { throw fail("Unexpected point key") }
                try validateNumbers(p)
            }
        case "automation_change","automation_add": keys.formUnion(place); keys.insert("value")
        case "automation_delete": keys.formUnion(place)
        case "automation_clear": keys.formUnion(span)
        case "automation_fade": keys.formUnion(span.union(["from_value","to_value"]))
        case "automation_trim": keys.formUnion(span.union(["by","marker"]))
        default: throw fail("Unexpected edit field \(field)")
        }
        try validateNumbers(e)
        if let unit = e["unit"], unit as? String != "raw" { throw fail("unit must be raw or omitted") }
        guard Set(e.keys).isSubset(of: keys), let edit = try TimelineEdit.parse(field: field, e), edit.lane != nil
        else { throw fail("Invalid automation fields") }
        return edit
    }

    static func validateNumbers(_ e: Fields) throws {
        for (key, v) in e {
            if let n = v as? NSNumber {
                guard CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
                      abs(n.doubleValue) <= Double(Project.Regions.maxTick) else { throw fail("Invalid number in \(key)") }
            }
            if key.contains("marker") && (v as? String ?? "").isEmpty { throw fail("Invalid marker") }
        }
    }

    /// MIDI events use region-relative ticks in this API. A controller is
    /// identified by the sequence, controller number AND MIDI channel.
    static func applyCC(_ e: Fields, _ field: String, _ d: inout Project) throws -> Fields {
        typealias Line = Project.EventLines
        func number(_ row: Fields, _ key: String, _ range: ClosedRange<Int>) throws -> Int {
            guard let n = row[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let i = Int(exactly: n.doubleValue), range.contains(i) else { throw fail("Invalid \(key)") }
            return i
        }
        guard let which = e["region"] as? String, !which.isEmpty else { throw fail("Specify region name or #N") }
        let r = try d.editableRegion(which, "CC editing")
        // The clip may expose only part of the underlying sequence. Include
        // its slip offset for addressing and keep events outside the clip.
        let origin = Project.Regions.barOne + r.offset
        guard let sequence = r.sequence, let len = r.length, len > 0,
              len < Project.Regions.maxTick - origin, !r.looped else {
            throw fail("Use one unlooped MIDI region of known length")
        }
        let channel = try number(e, "midi_channel", 1...16), cc = try number(e, "cc", 0...119)
        let status = UInt8(0xb0 + channel - 1)
        let valid = 0...(len - 1)
        func mine(_ line: Line) -> Bool {
            line.head[0] == status && Int(line.head[12]) == cc && valid.contains(tick(line))
        }
        func tick(_ line: Line) -> Int { Project.tick(line.head) - origin }
        let (events, tail) = try d.split(sequence.events)
        let old = events.filter(mine)
        var insertions = [Int: Int]()
        var remove: (Line) -> Bool = { _ in false }
        var keys: Set<String> = ["field","region","midi_channel","cc"]
        func span() throws -> ClosedRange<Int> {
            let a = try number(e, "from_tick", valid), b = try number(e, "to_tick", valid)
            guard a <= b else { throw fail("Reverse CC range") }
            return a...b
        }
        switch field {
        case "cc_set":
            keys.insert("points")
            guard let points = e["points"] as? [Fields], (1...65536).contains(points.count)
            else { throw fail("cc_set needs 1...65536 points") }
            for p in points {
                let t = try number(p, "tick", valid)
                guard p.count == 2, insertions[t] == nil else { throw fail("Invalid or duplicate CC point") }
                insertions[t] = try number(p, "value", 0...127)
            }
            remove = { _ in true }
        case "cc_add", "cc_change", "cc_delete":
            keys.insert("tick")
            let t = try number(e, "tick", valid)
            let matches = old.filter { tick($0) == t }
            guard matches.count == (field == "cc_add" ? 0 : 1) else { throw fail("Unexpected CC count at tick \(t)") }
            if field != "cc_delete" {
                keys.insert("value")
                insertions[t] = try number(e, "value", 0...127)
            }
            remove = { tick($0) == t }
        case "cc_clear":
            keys.formUnion(["from_tick","to_tick"])
            let range = e["from_tick"] == nil && e["to_tick"] == nil ? nil : try span()
            remove = { range?.contains(tick($0)) ?? true }
            guard old.contains(where: remove) else { throw fail("No matching CC points to clear") }
        case "cc_fade":
            keys.formUnion(["from_tick","to_tick","from_value","to_value","step_ticks"])
            let range = try span(), a = range.lowerBound, b = range.upperBound
            let v = try number(e, "from_value", 0...127), w = try number(e, "to_value", 0...127)
            let step = e["step_ticks"] == nil ? 30 : try number(e,"step_ticks",1...len)
            guard b > a, (b-a)/step < 65535 else { throw fail("Invalid or too dense CC ramp") }
            for t in stride(from: a, to: b, by: step) {
                let part = Double(t - a) / Double(b - a)
                insertions[t] = Int((Double(v) + Double(w - v) * part).rounded())
            }
            insertions[b] = w
            remove = { range.contains(tick($0)) }
        default: throw fail("Unknown CC edit")
        }
        guard Set(e.keys).isSubset(of: keys) else { throw fail("Unexpected CC fields") }
        let kept = events.filter { !mine($0) || !remove($0) }
        let added: [Line] = insertions.sorted { $0.key < $1.key }.map { t, v in
            var head = [UInt8](repeating: 0, count: 16)
            head[0] = status; head[12] = UInt8(cc); head[15] = 1
            Project.put32(&head, 4, t + origin)
            // The file holds a 31-bit MIDI value with the seven high bits
            // carrying the CC. Expand the low six bits above the midpoint.
            Project.put32(&head, 8, (v << 24) | (v > 64 ? (v & 63) * 0x41041 : 0))
            return (head, [])
        }
        // Stable merge, leaving all existing same-tick events in their byte order.
        var merged = [Line](), next = 0
        for item in kept {
            let kind = Int(item.head[0]) & 0xf0
            while next < added.count && (tick(added[next]) < tick(item) ||
                (tick(added[next]) == tick(item) && kind != 0xc0 && kind != 0xb0)) {
                merged.append(added[next]); next += 1
            }
            merged.append(item)
        }
        merged.append(contentsOf: added.dropFirst(next))
        let new = try d.replacingPayload(of: sequence.events, with: Project.joined(merged, tail))
        guard let seq = new.sequence(slot: r.slot) else { throw fail("Lost MIDI sequence") }
        let check = try new.split(seq.events)
        let actual = check.events.filter { mine($0) && remove($0) }
        guard actual.count == added.count, check.tail == tail,
              Project.joined(actual, []) == Project.joined(added, []),
              Project.joined(check.events.filter { !mine($0) || !remove($0) }, []) == Project.joined(kept, []),
              actual.allSatisfy({ insertions[tick($0)] == Int($0.head[11]) }) else { throw fail("CC verification failed") }
        d = new
        return ["field":field, "region":which, "midi_channel":channel, "cc":cc,
                "region_offset_ticks":r.offset, "written":added.count, "replaced_or_removed":events.count-kept.count, "point_count":check.events.filter(mine).count]
    }
}
