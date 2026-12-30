import AppKit
import ThumbCore

/// Views and hit testing share the same ordered, filtered set of commands.
enum ButtonGroup: String, CaseIterable {
    case footer, navigation, pages, tools

    var tools: [Tool] {
        switch self {
        case .footer: return [.back, .forward, .zoomOut, .zoomIn, .rightClick, .enter]
        case .navigation: return [.back, .forward, .top, .bottom]
        case .pages: return [.pageUp, .pageDown]
        case .tools: return [.leftSpace, .mission, .rightSpace, .prevTab, .lastApp, .nextTab, .settings, .precision, .quit]
        }
    }
    static func group(for tool: Tool, mode: Tool) -> Self? {
        let groups: [Self]
        switch mode {
        case .pad: groups = [.footer]
        case .reader: groups = [.navigation, .pages]
        case .more: groups = [.tools]
        default: return nil
        }
        return groups.first { $0.tools.contains(tool) }
    }
}

@MainActor final class PanelLayout: ObservableObject {
    private struct Group: Codable {
        var order: [Tool] = []
        var hidden: Set<Tool> = []
        var movedSettings: Bool?  // absent in layouts saved before the mirrored tools grid
    }
    private struct Layout: Codable {
        var positions: [String: CGPoint] = [:]
        var groups: [String: Group] = [:]
    }
    private static let key = "panelLayout.v1"
    private static let usageKey = "buttonFrequency.v1"
    private var counts: [String: [String: Int]]
    private let defaults: UserDefaults?
    @Published private var state: Layout
    var hasPositions: Bool { !state.positions.isEmpty }
    var customized: Bool { hasPositions || !state.groups.isEmpty }
    var onChange: () -> Void = {}

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        counts = defaults?.dictionary(forKey: Self.usageKey) as? [String: [String: Int]] ?? [:]
        state = defaults?.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Layout.self, from: $0) } ?? Layout()
    }

    // Keep only local totals per tab. Halve older counts periodically so a
    // change in habit can surface without storing a history of taps.
    func record(_ tool: Tool, mode: Tool) {
        guard tool != .quit, ButtonGroup.group(for: tool, mode: mode) != nil else { return }
        var tab = counts[mode.rawValue, default: [:]]
        if tab.values.contains(where: { $0 >= 32 }) { tab = tab.mapValues { $0 / 2 } }
        tab[tool.rawValue, default: 0] += 1
        counts[mode.rawValue] = tab
        defaults?.set(counts, forKey: Self.usageKey)
    }
    func primary(in mode: Tool, visible: Set<Tool>, training: Bool) -> Tool? {
        let candidates: [Tool]
        switch mode {
        case .pad: candidates = [.enter, .rightClick, .back, .forward, .zoomIn, .zoomOut]
        case .reader: candidates = [.pageDown, .pageUp, .top, .bottom, .back, .forward]
        // Never promote Quit to the primary action, including from old usage counts.
        case .more: candidates = [.settings, .precision, .lastApp, .mission, .nextTab, .prevTab, .leftSpace, .rightSpace]
        default: return nil
        }
        let tab = counts[mode.rawValue, default: [:]]
        // Require a repeated action before replacing a familiar default.
        var best: Tool?
        var high = 2
        for tool in candidates where visible.contains(tool) {
            if best == nil { best = tool }
            let count = training ? 0 : tab[tool.rawValue, default: 0]
            if count > high { best = tool; high = count }
        }
        return best
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(state) { defaults?.set(data, forKey: Self.key) }
        onChange()
    }
    func reset(positionsOnly: Bool = false) {
        guard customized else { return }
        if positionsOnly { state.positions.removeAll() }
        else { state = Layout() }
        persist()
    }

    private func key(_ side: Side, _ compact: Bool) -> String {
        "\(side.rawValue).\(compact ? "entry" : "panel")"
    }
    func move(_ frame: CGRect, in area: CGRect, side: Side, compact: Bool) {
        // Ratios of available travel retain the nearest edge after a display or size change.
        let p = CGPoint(x: (frame.minX-area.minX) / max(1, area.width-frame.width),
                        y: (frame.minY-area.minY) / max(1, area.height-frame.height))
        guard p.x.isFinite, p.y.isFinite else { return }
        state.positions[key(side, compact)] = p
        persist()
    }
    func frame(in area: CGRect, size: CGSize, side: Side, compact: Bool, lift: CGFloat) -> CGRect {
        guard let p = state.positions[key(side, compact)] ?? state.positions[key(side, true)] else {
            return Corner.frame(inside: area, size: size, side: side, inset: 10, lift: lift)
        }
        let x = area.minX + (area.width-size.width)*p.x
        let y = area.minY + (area.height-size.height)*p.y
        return Self.constrain(CGRect(origin: .init(x: x, y: y), size: size), to: area)
    }
    static func constrain(_ frame: CGRect, to area: CGRect) -> CGRect {
        let x = max(area.minX, min(area.maxX-frame.width, frame.minX.rounded()))
        let y = max(area.minY, min(area.maxY-frame.height, frame.minY.rounded()))
        return CGRect(origin: .init(x: x, y: y), size: frame.size)
    }

    func buttons(_ group: ButtonGroup, side: Side, editing: Bool) -> [Tool] {
        let saved = state.groups[group.rawValue] ?? Group()
        var tools = saved.order
        if tools.isEmpty || tools.count != group.tools.count || Set(tools) != Set(group.tools) { tools = group.tools }
        if group == .footer && side == .left {
            // Put the two thumb-side shortcuts at the opposite end while
            // keeping back/forward and zoom controls in reading order.
            tools = Array(tools.suffix(2).reversed()) + tools.dropLast(2)
        }
        if !editing { tools.removeAll { saved.hidden.contains($0) } }
        // A deliberate move of Settings wins. Swapping other commands or
        // shrinking a row should still leave Settings at the thumb-side corner.
        let moved = saved.movedSettings ?? (!saved.order.isEmpty && saved.order.firstIndex(of: .settings) != 6)
        if group == .tools, !moved, let index = tools.firstIndex(of: .settings) {
            let corner = side == .right ? tools.count - 1 : (tools.count - 1) / 3 * 3
            tools.swapAt(index, corner)
        }
        return tools
    }
    func hidden(_ tool: Tool, in group: ButtonGroup) -> Bool {
        state.groups[group.rawValue]?.hidden.contains(tool) == true
    }
    func edit(_ tool: Tool, in group: ButtonGroup, swapWith other: Tool? = nil, side: Side = .right) {
        var saved = state.groups[group.rawValue] ?? Group()
        let movingSettings = group == .tools && (tool == .settings || other == .settings) && other != nil
        let canonical: Side = group == .tools ? .left : .right
        var tools = buttons(group, side: movingSettings ? side : canonical, editing: true)
        guard let i = tools.firstIndex(of: tool) else { return }
        if let other {
            guard let j = tools.firstIndex(of: other), j != i else { return }
            tools.swapAt(i, j)
            if movingSettings {
                let corner = side == .left ? 6 : 8
                saved.movedSettings = tools[corner] != .settings
                if saved.movedSettings == false { tools.swapAt(6, corner) }
            }
            saved.order = tools == group.tools && saved.movedSettings != true ? [] : tools
        } else if !saved.hidden.insert(tool).inserted {
            saved.hidden.remove(tool)
        }
        state.groups[group.rawValue] = saved.order.isEmpty && saved.hidden.isEmpty ? nil : saved
        persist()
    }
}
