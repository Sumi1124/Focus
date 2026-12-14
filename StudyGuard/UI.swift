import AppKit
import CoreText
import SwiftUI
import WebKit

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var colorScheme: ColorScheme? {
        switch self { case .system: return nil; case .light: return .light; case .dark: return .dark }
    }
    var nativeAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// Scoreboard style: white and true black, one signal yellow, Barlow Condensed for numbers and headings.
enum Ink {
    // Dynamic AppKit colors also adapt native controls and sheets to the chosen appearance.
    static let paper = adaptive(light: 0xFFFFFF, dark: 0x0E0E0E)
    static let rail = adaptive(light: 0xF4F4F2, dark: 0x1A1A1A)
    static let text = adaptive(light: 0x111111, dark: 0xF5F5F3)
    static let muted = adaptive(light: 0x5E5E5E, dark: 0xA3A3A3)
    static let line = adaptive(light: 0xE3E3E0, dark: 0x2C2C2C)
    /// Heavy rules, borders and selected segments.
    static let ink = adaptive(light: 0x111111, dark: 0xF5F5F3)
    static let empty = adaptive(light: 0xCFCFCB, dark: 0x3D3D3B)
    static let yellow = fixed(0xFFD400)
    /// Text and marks placed on yellow or sky, in both appearances.
    static let onYellow = fixed(0x111111)
    static let sky = adaptive(light: 0xBFE3FF, dark: 0x9FD3FF)
    static let accentText = adaptive(light: 0x111111, dark: 0xFFD400)
    static let alert = adaptive(light: 0xC62828, dark: 0xFF6B6B)
    static let selected = adaptive(light: 0xFFF1A8, dark: 0x3A3300)
    static let field = adaptive(light: 0xFFFFFF, dark: 0x161616)
    static let heat = [
        adaptive(light: 0xEDEDEA, dark: 0x1E1E1E),
        adaptive(light: 0xC4C4BF, dark: 0x3D3D3B),
        adaptive(light: 0x8A8A85, dark: 0x6B6B68),
        adaptive(light: 0x4A4A47, dark: 0xA9A9A5),
        adaptive(light: 0x111111, dark: 0xF5F5F3)
    ]
    // The sidebar stays black in both appearances.
    static let sidebar = adaptive(light: 0x111111, dark: 0x000000)
    static let sidebarText = fixed(0xFFFFFF)
    static let sidebarMuted = fixed(0xA3A3A3)
    static let sidebarLine = fixed(0x333333)

    static func phaseAccent(isBreak: Bool) -> Color { isBreak ? sky : yellow }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let value = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double((value >> 16) & 255) / 255,
                           green: Double((value >> 8) & 255) / 255,
                           blue: Double(value & 255) / 255, alpha: 1)
        })
    }
    private static func fixed(_ value: UInt32) -> Color { adaptive(light: value, dark: value) }

    /// Barlow for running text.
    static func sans(_ size: CGFloat = 15, _ weight: Font.Weight = .regular) -> Font {
        switch weight {
        case .semibold, .bold, .heavy, .black: return .custom("Barlow-SemiBold", size: size)
        case .medium: return .custom("Barlow-Medium", size: size)
        default: return .custom("Barlow-Regular", size: size)
        }
    }
    /// Barlow Condensed for numbers, headings, labels and buttons.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        switch weight {
        case .bold, .heavy, .black: return .custom("BarlowCondensed-Bold", size: size)
        case .semibold: return .custom("BarlowCondensed-SemiBold", size: size)
        default: return .custom("BarlowCondensed-Medium", size: size)
        }
    }
    /// Small labels. Condensed type runs narrow, so labels sit two points larger than the size asked for.
    static func mono(_ size: CGFloat = 12) -> Font { display(size + 2, .semibold) }
    static func title(_ size: CGFloat = 54) -> Font { display(size, .semibold) }
    /// Commands the reader types, such as Terminal commands.
    static func code(_ size: CGFloat = 12) -> Font { .system(size: size, design: .monospaced) }

    static func registerFonts() {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
              let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return }
        for url in urls where url.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
    static var icon: NSImage {
        if let url = Bundle.main.url(forResource: "StudyGuard-1024", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        return NSApplication.shared.applicationIconImage
    }
    static func duration(_ seconds: Int, precise: Bool = false) -> String {
        if precise && seconds < 60 { return "\(seconds)s" }
        if seconds >= 3600 { return "\(seconds / 3600)h \((seconds % 3600) / 60)m" }
        return "\(seconds / 60) min"
    }
    /// "6H 05M", for totals on the scoreboard.
    static func hoursMinutes(_ seconds: Int) -> String {
        "\(seconds / 3600)H \(String(format: "%02d", (seconds % 3600) / 60))M"
    }
}

/// A thin divider, or with `heavy` the 2-point ink rule under headings.
struct InkRule: View {
    var heavy = false
    var body: some View {
        Rectangle().fill(heavy ? Ink.ink : Ink.line).frame(height: heavy ? 2 : 1).accessibilityHidden(true)
    }
}

/// An uppercase condensed label.
struct InkLabel: View {
    let text: String
    var size: CGFloat = 14
    var weight: Font.Weight = .semibold
    var color: Color = Ink.muted
    init(_ text: String, size: CGFloat = 14, weight: Font.Weight = .semibold, color: Color = Ink.muted) {
        self.text = text; self.size = size; self.weight = weight; self.color = color
    }
    var body: some View {
        Text(text.uppercased()).font(Ink.display(size, weight)).tracking(size * 0.07).foregroundStyle(color)
    }
}

/// A section title over a heavy rule, with an optional note on the right.
struct InkSectionHeader: View {
    let title: String
    var detail = ""
    var emphasizeDetail = false
    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased()).font(Ink.display(24, .semibold)).tracking(0.7)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                if emphasizeDetail {
                    Text(detail.uppercased()).font(Ink.display(16, .semibold)).monospacedDigit()
                } else if !detail.isEmpty {
                    InkLabel(detail, size: 13, weight: .medium)
                }
            }
            InkRule(heavy: true)
        }
    }
}

/// The StudyGuard mark: a yellow square with a clock hand.
struct InkMark: View {
    var size: CGFloat = 26
    var body: some View {
        ZStack {
            Rectangle().fill(Ink.yellow)
            Path { path in
                path.move(to: CGPoint(x: size * 0.5, y: size * 0.27))
                path.addLine(to: CGPoint(x: size * 0.5, y: size * 0.5))
                path.addLine(to: CGPoint(x: size * 0.65, y: size * 0.62))
            }.stroke(Ink.onYellow, style: StrokeStyle(lineWidth: max(2, size / 10), lineCap: .square))
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct InkButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, dark }
    var kind: Kind
    var height: CGFloat
    var fontSize: CGFloat
    init(primary: Bool = true, height: CGFloat = 44, fontSize: CGFloat = 18) {
        self.init(kind: primary ? .primary : .secondary, height: height, fontSize: fontSize)
    }
    init(kind: Kind, height: CGFloat = 44, fontSize: CGFloat = 18) {
        self.kind = kind; self.height = height; self.fontSize = fontSize
    }
    func makeBody(configuration: Configuration) -> some View {
        InkButtonBody(configuration: configuration, kind: kind, height: height, fontSize: fontSize)
    }
}

private struct InkButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: InkButtonStyle.Kind
    let height: CGFloat
    let fontSize: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        configuration.label
            .font(Ink.display(fontSize, kind == .primary ? .bold : .semibold))
            .textCase(.uppercase).tracking(fontSize * 0.06).lineLimit(1)
            .foregroundStyle(kind == .primary ? Ink.onYellow : kind == .dark ? Ink.paper : Ink.text)
            .padding(.horizontal, 16).frame(minHeight: height)
            .background(kind == .primary ? Ink.yellow : kind == .dark ? Ink.ink : Ink.paper)
            .overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
            .contentShape(Rectangle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
    }
}

/// Joined boxes for picking one value. The selected box is filled with ink.
struct InkSegments<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    let selection: Value
    var height: CGFloat = 40
    var fontSize: CGFloat = 16
    let select: (Value) -> Void
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                let isOn = option.value == selection
                Button { select(option.value) } label: {
                    Text(option.title.uppercased()).font(Ink.display(fontSize, .semibold)).tracking(fontSize * 0.05)
                        .lineLimit(1).fixedSize()
                        .padding(.horizontal, fontSize * 0.85).frame(height: height)
                        .foregroundStyle(isOn ? Ink.paper : Ink.text)
                        .background(isOn ? Ink.ink : Ink.paper)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .opacity(isEnabled || isOn ? 1 : 0.45)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                if index < options.count - 1 {
                    Rectangle().fill(Ink.ink).frame(width: 2, height: height).accessibilityHidden(true)
                }
            }
        }.overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
    }
}

/// A boxed − value + control.
struct InkStepper: View {
    let label: String
    let value: String
    var canDecrease = true
    var canIncrease = true
    let decrease: () -> Void
    let increase: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            box("−", enabled: canDecrease, name: "Less \(label)", action: decrease)
            Rectangle().fill(Ink.ink).frame(width: 2)
            Text(value.uppercased()).font(Ink.display(18, .semibold)).tracking(0.7).monospacedDigit()
                .frame(minWidth: 88).accessibilityLabel("\(label): \(value)")
            Rectangle().fill(Ink.ink).frame(width: 2)
            box("+", enabled: canIncrease, name: "More \(label)", action: increase)
        }.frame(height: 34).overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
    }
    private func box(_ symbol: String, enabled: Bool, name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol).font(Ink.display(20, .semibold)).frame(width: 34, height: 34).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35).accessibilityLabel(name)
    }
}

struct InkLink: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title.uppercased()).font(Ink.display(16, .semibold)).tracking(0.9).underline()
                .foregroundStyle(Ink.text)
        }.buttonStyle(.plain)
    }
}

/// A text field drawn as a single heavy underline.
struct InkField: View {
    let placeholder: String
    @Binding var text: String
    var font = Ink.sans(15)
    var onSubmit: () -> Void = {}
    var body: some View {
        TextField(placeholder, text: $text).textFieldStyle(.plain).font(font)
            .frame(height: 38)
            .overlay(alignment: .bottom) { Rectangle().fill(Ink.ink).frame(height: 2) }
            .onSubmit(onSubmit)
    }
}

@main
struct StudyGuardApp: App {
    @StateObject private var model = FocusModel()
    @StateObject private var updater = AppUpdater()
    @StateObject private var notebook = NotebookModel()
    @StateObject private var ambient = AmbientPlayer()
    @AppStorage("studyguard.appearance") private var appearance = AppAppearance.system.rawValue
    @AppStorage("studyguard.menuBarTimer") private var showMenuBar = true
    private var selectedAppearance: AppAppearance { AppAppearance(rawValue: appearance) ?? .system }
    init() { Ink.registerFonts() }
    var body: some Scene {
        WindowGroup(id: "main") {
            MainView(model: model, updater: updater, notebook: notebook, ambient: ambient)
                .frame(minWidth: 1040, minHeight: 760)
                .preferredColorScheme(selectedAppearance.colorScheme)
                .onAppear { NSApp.appearance = selectedAppearance.nativeAppearance }
                .onChange(of: appearance) { _ in NSApp.appearance = selectedAppearance.nativeAppearance }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 860)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates || model.isRunning)
            }
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarTimerView(model: model).preferredColorScheme(selectedAppearance.colorScheme)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MainView: View {
    @ObservedObject var model: FocusModel
    @ObservedObject var updater: AppUpdater
    @ObservedObject var notebook: NotebookModel
    @ObservedObject var ambient: AmbientPlayer
    @AppStorage("studyguard.appearance") private var appearance = AppAppearance.system.rawValue
    private var preferredScheme: ColorScheme? { (AppAppearance(rawValue: appearance) ?? .system).colorScheme }
    @State private var showBrowser = false
    @State private var showSettings = false
    @State private var showDistractions = false
    @State private var showGoal = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if model.activeTab == 0 {
                        SessionView(model: model, ambient: ambient,
                                    editDistractions: { showDistractions = true }, editGoal: { showGoal = true })
                    } else if model.activeTab == 2 {
                        HistoryView(model: model)
                    } else if model.activeTab == 3 {
                        NotebookView(model: notebook, focusModel: model).padding(.top, 26)
                    } else {
                        browser
                    }
                }.padding(.horizontal, 44).padding(.top, 34).padding(.bottom, 30)
                    .frame(maxWidth: 1128, alignment: .leading).frame(maxWidth: .infinity)
            }.background(Ink.paper)
        }
        .font(Ink.sans()).foregroundStyle(Ink.text).background(Ink.paper)
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { ambient.attach(to: model) }
        .sheet(isPresented: $showSettings) {
            SettingsView(model: model, updater: updater, ambient: ambient).preferredColorScheme(preferredScheme)
        }
        .sheet(isPresented: $showDistractions) { DistractionsView(model: model).preferredColorScheme(preferredScheme) }
        .sheet(isPresented: $showGoal) { GoalView(model: model).preferredColorScheme(preferredScheme) }
        .sheet(isPresented: $showBrowser) { StudyBrowser(model: model).frame(minWidth: 800, minHeight: 600).preferredColorScheme(preferredScheme) }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                InkMark()
                Text("STUDYGUARD").font(Ink.display(21, .bold)).tracking(0.85)
            }.padding(.horizontal, 20).padding(.top, 54).padding(.bottom, 36)
            navigation("Session", number: "01", index: 0)
            navigation("History", number: "02", index: 2)
            navigation("Study Browser", number: "03", index: 1)
            navigation("Study Notebook", number: "04", index: 3)
            Spacer(minLength: 40)
            if model.isRunning { liveTimer }
            Text("History, tasks and notebooks stay on this Mac.").font(Ink.sans(12)).foregroundStyle(Ink.sidebarMuted)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 20).padding(.top, 10)
            Button { showSettings = true } label: {
                Text("SETTINGS").font(Ink.display(17, .medium)).tracking(0.7).frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 22)
        }
        .foregroundStyle(Ink.sidebarText)
        .frame(width: 210).background(Ink.sidebar)
    }

    private var liveTimer: some View {
        Button { model.activeTab = 0 } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.isPaused ? "PAUSED · \(model.phase.title.uppercased())" : liveLabel)
                    .font(Ink.display(13, .medium)).tracking(0.8).foregroundStyle(Ink.sidebarMuted)
                Text(model.timeString).font(Ink.display(38, .semibold)).monospacedDigit()
                    .foregroundStyle(Ink.phaseAccent(isBreak: model.isBreak))
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 14)
                .overlay(alignment: .top) { Rectangle().fill(Ink.sidebarLine).frame(height: 1) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, 20)
            .accessibilityLabel("\(model.phase.title), \(model.timeString) left. Show session.")
    }

    private var liveLabel: String {
        model.isBreak ? model.phase.title.uppercased() : "ROUND \(model.currentRound)/\(model.roundsBeforeLongBreak) · FOCUS"
    }

    private func navigation(_ name: String, number: String, index: Int) -> some View {
        let isOn = model.activeTab == index
        return Button { model.activeTab = index } label: {
            HStack(spacing: 12) {
                Text(number).font(Ink.display(13, .medium)).foregroundStyle(isOn ? Ink.onYellow : Ink.sidebarMuted)
                    .frame(width: 20, alignment: .leading)
                Text(name.uppercased()).font(Ink.display(18, isOn ? .semibold : .medium)).tracking(0.7)
                    .foregroundStyle(isOn ? Ink.onYellow : Ink.sidebarText)
                Spacer(minLength: 0)
            }.padding(.horizontal, 20).frame(height: 48)
                .background(isOn ? Ink.yellow : .clear)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var header: some View {
        let title: String
        let section: String
        switch model.activeTab {
        case 0: title = model.phase.title; section = "Session"
        case 2: title = "Your record"; section = "History"
        case 3: title = "Study Notebook"; section = "Notebook"
        default: title = "Study Browser"; section = "Browser"
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    InkLabel(section, size: 14, weight: .medium)
                    Text(title.uppercased()).font(Ink.display(54, .semibold)).tracking(0.5)
                        .lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                }
                Spacer()
                InkLabel(Date.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), size: 15, weight: .medium)
            }
            InkRule(heavy: true)
        }
    }

    private var browser: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 40) {
                VStack(alignment: .leading, spacing: 0) {
                    InkSectionHeader(title: "Browser", detail: "Opens in its own window")
                    browserPreview.padding(.top, 20)
                    Button("Open browser ↗") { showBrowser = true }.buttonStyle(InkButtonStyle(height: 52, fontSize: 20)).padding(.top, 20)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    InkSectionHeader(title: "Blocked sites", detail: "\(model.blockedDomains.count)")
                    Text("Used in Study Browser and selected browsers.").font(Ink.sans(13)).foregroundStyle(Ink.muted)
                        .fixedSize(horizontal: false, vertical: true).padding(.vertical, 12)
                    if model.blockedDomains.isEmpty { Text("No sites selected").foregroundStyle(Ink.muted).padding(.vertical, 14) }
                    ForEach(model.blockedDomains, id: \.self) { domain in
                        InkRule()
                        Text(domain).font(Ink.display(18, .medium)).lineLimit(2).padding(.vertical, 12)
                    }
                    InkRule()
                    InkLink(title: "Edit list") { showDistractions = true }.padding(.top, 16)
                }.frame(width: 280, alignment: .leading)
            }.padding(.top, 26)
            InkRule(heavy: true).padding(.top, 30)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                InkLabel("Safari, Chrome, Edge & Brave", size: 16, color: Ink.text)
                Text("Only blocked tabs close during focus.").foregroundStyle(Ink.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                InkLink(title: "Edit") { showDistractions = true }.accessibilityLabel("Edit selected browsers")
            }.padding(.top, 14)
        }
    }

    private var browserPreview: some View {
        let site = model.blockedDomains.first
        return VStack(spacing: 0) {
            Text(site.map { "https://\($0)" } ?? "https://www.wikipedia.org")
                .font(Ink.code(12)).foregroundStyle(Ink.muted).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Ink.rail)
            InkRule(heavy: true)
            VStack(spacing: 14) {
                Spacer()
                Text((site == nil ? "Ready to browse" : "This site is blocked").uppercased()).font(Ink.display(32, .semibold))
                Text(site.map { "\($0) is on your block list." } ?? "Add sites to restrict in Edit list.")
                    .foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                Spacer()
                InkLabel("Browser preview", size: 12).padding(.bottom, 24)
            }.padding(.horizontal, 24).frame(height: 248).frame(maxWidth: .infinity).background(Ink.field)
        }.overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
    }
}

struct SheetHeading: View {
    let title: String
    var detail = ""
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    if !detail.isEmpty { InkLabel(detail, size: 14, weight: .medium) }
                    Text(title.uppercased()).font(Ink.display(40, .semibold)).lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Ink.text)
                        .frame(width: 34, height: 34).overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Close \(title)")
            }
            InkRule(heavy: true)
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: FocusModel
    @ObservedObject var updater: AppUpdater
    @ObservedObject var ambient: AmbientPlayer
    @AppStorage("studyguard.appearance") private var appearance = AppAppearance.system.rawValue
    @AppStorage("studyguard.menuBarTimer") private var showMenuBar = true
    @Environment(\.dismiss) private var dismiss

    private var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.7.0" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeading(title: "Settings", detail: "StudyGuard \(version)") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    section("Timer cycle", first: true)
                    lengthRow("Focus", minutes: model.duration, range: 5...180, step: 5, phase: .focus)
                    lengthRow("Short break", minutes: model.breakDuration, range: 1...30, step: 1, phase: .shortBreak)
                    lengthRow("Long break", minutes: model.longBreakDuration, range: 5...60, step: 5, phase: .longBreak)
                    row("Rounds before a long break") {
                        InkStepper(label: "rounds before a long break", value: "\(model.roundsBeforeLongBreak)",
                                   canDecrease: model.roundsBeforeLongBreak > 2, canIncrease: model.roundsBeforeLongBreak < 8,
                                   decrease: { model.roundsBeforeLongBreak = max(2, model.roundsBeforeLongBreak - 1) },
                                   increase: { model.roundsBeforeLongBreak = min(8, model.roundsBeforeLongBreak + 1) })
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Start breaks automatically", isOn: $model.autoStartBreaks)
                        Toggle("Start the next focus round automatically", isOn: $model.autoStartFocus)
                    }.toggleStyle(.checkbox).padding(.top, 16)
                    note("Finished rounds count toward the task you picked in Plan. A running timer keeps its length.")

                    section("Sound and menu bar")
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Keep ambient sound playing during breaks", isOn: $ambient.playDuringBreaks)
                        Toggle("Chime when a round ends", isOn: $model.chimeEnabled)
                        Toggle("Show the timer in the menu bar", isOn: $showMenuBar)
                    }.toggleStyle(.checkbox)
                    note("Choose a sound under the timer. Sounds are generated on this Mac, nothing is downloaded.")

                    section("Appearance")
                    InkSegments(options: AppAppearance.allCases.map { (value: $0.rawValue, title: $0.title) },
                                selection: appearance) { appearance = $0 }
                    note("System follows your Mac. Light and Dark stay as you choose.")

                    section("Updates")
                    HStack(alignment: .center, spacing: 16) {
                        Text(model.isRunning ? "Finish your session before updating." : updater.status)
                            .font(Ink.sans(13)).foregroundStyle(Ink.muted)
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        Button { dismiss(); updater.checkForUpdates() } label: { Text("Check for updates") }
                            .buttonStyle(InkButtonStyle(primary: false, height: 40, fontSize: 16))
                            .disabled(!updater.canCheckForUpdates || model.isRunning)
                    }
                    Toggle("Check for updates automatically", isOn: Binding(
                        get: { updater.automaticChecks }, set: { updater.setAutomaticChecks($0) }
                    )).toggleStyle(.checkbox).padding(.top, 14)
                    note("Install and Relaunch replaces this app. Your history and settings stay on this Mac.")
                }.padding(.bottom, 20)
            }
            InkRule(heavy: true)
            HStack {
                Text("Settings, tasks and history stay on this Mac.").font(Ink.sans(13)).foregroundStyle(Ink.muted)
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(InkButtonStyle(height: 44, fontSize: 19)).keyboardShortcut(.cancelAction)
            }.padding(.top, 16)
        }.padding(28).frame(width: 600, height: 740).font(Ink.sans()).foregroundStyle(Ink.text).background(Ink.paper)
    }

    private func section(_ title: String, first: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !first { InkRule(heavy: true).padding(.top, 28) }
            Text(title.uppercased()).font(Ink.display(22, .semibold)).tracking(0.7)
                .padding(.top, first ? 22 : 14).padding(.bottom, 8).accessibilityAddTraits(.isHeader)
        }
    }

    private func row<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(label)
                Spacer()
                control()
            }.frame(minHeight: 50)
            InkRule()
        }
    }

    private func lengthRow(_ label: String, minutes: Int, range: ClosedRange<Int>, step: Int, phase: TimerPhase) -> some View {
        row(label) {
            InkStepper(label: label.lowercased(), value: "\(minutes) min",
                       canDecrease: minutes > range.lowerBound, canIncrease: minutes < range.upperBound,
                       decrease: { model.setLength(max(range.lowerBound, minutes - step), for: phase) },
                       increase: { model.setLength(min(range.upperBound, minutes + step), for: phase) })
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Ink.sans(13)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 10)
    }
}

struct DistractionsView: View {
    @ObservedObject var model: FocusModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetHeading(title: "Distractions", detail: "Blocked during focus") { dismiss() }
            Text("Choose apps and sites to restrict while a focus round runs. Breaks and pauses lift app and tab controls.")
                .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            HStack(alignment: .top, spacing: 32) {
                VStack(alignment: .leading, spacing: 14) {
                    InkSectionHeader(title: "Apps", detail: "\(model.selectedApps.count)")
                    Text("Supported browsers close blocked tabs.").font(Ink.sans(13)).foregroundStyle(Ink.muted)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if model.selectedApps.isEmpty { Text("No apps selected").foregroundStyle(Ink.muted).padding(.vertical, 14) }
                            ForEach(model.selectedApps) { app in
                                HStack {
                                    Text(app.name).lineLimit(1).help(app.name)
                                    Spacer()
                                    removeButton("Remove \(app.name)") { model.removeApp(app) }
                                }.padding(.vertical, 10)
                                InkRule()
                            }
                        }
                    }.frame(height: 160)
                    Button("+ Choose apps…") { model.addApplication() }.buttonStyle(InkButtonStyle(primary: false, height: 40, fontSize: 16))
                    Text("Other selected apps receive a quit request. Unsupported browsers stay open.")
                        .font(Ink.sans(12)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 14) {
                    InkSectionHeader(title: "Sites", detail: "\(model.blockedDomains.count)")
                    Text("Domains and their subdomains.").font(Ink.sans(13)).foregroundStyle(Ink.muted)
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            if model.blockedDomains.isEmpty { Text("No sites selected").foregroundStyle(Ink.muted).padding(.vertical, 14) }
                            ForEach(model.blockedDomains, id: \.self) { domain in
                                HStack {
                                    Text(domain).font(Ink.display(17, .medium)).lineLimit(1).help(domain)
                                    Spacer()
                                    removeButton("Remove \(domain)") { model.removeDomain(domain) }
                                }.padding(.vertical, 10)
                                InkRule()
                            }
                        }
                    }.frame(height: 160)
                    HStack(spacing: 10) {
                        InkField(placeholder: "example.com", text: $model.newDomain) { model.addDomain() }
                        Button { model.addDomain() } label: { Text("Add") }
                            .buttonStyle(InkButtonStyle(kind: .dark, height: 38, fontSize: 16)).accessibilityLabel("Add blocked domain")
                            .disabled(model.newDomain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Text("Study Browser always uses this list.").font(Ink.sans(12)).foregroundStyle(Ink.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.top, 22)
            Spacer(minLength: 20)
            InkRule(heavy: true).padding(.bottom, 16)
            HStack { Spacer(); Button("Done") { dismiss() }.buttonStyle(InkButtonStyle()).keyboardShortcut(.cancelAction) }
        }.padding(28).frame(width: 720, height: 590).font(Ink.sans()).foregroundStyle(Ink.text).background(Ink.paper)
    }
    private func removeButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.muted).padding(6) }
            .buttonStyle(.plain).accessibilityLabel(name)
    }
}

struct GoalView: View {
    @ObservedObject var model: FocusModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SheetHeading(title: "Daily goal", detail: "Minutes of focus") { dismiss() }
            HStack(alignment: .firstTextBaseline) {
                Text("\(model.dailyGoalMinutes)").font(Ink.display(72, .semibold)).monospacedDigit()
                InkLabel("min a day", size: 20, weight: .medium)
                Spacer()
                Button("− 15") { model.dailyGoalMinutes = max(15, model.dailyGoalMinutes - 15) }
                    .buttonStyle(InkButtonStyle(primary: false, height: 40, fontSize: 18))
                    .disabled(model.dailyGoalMinutes <= 15).accessibilityLabel("Lower the goal by 15 minutes")
                Button("+ 15") { model.dailyGoalMinutes = min(360, model.dailyGoalMinutes + 15) }
                    .buttonStyle(InkButtonStyle(primary: false, height: 40, fontSize: 18))
                    .disabled(model.dailyGoalMinutes >= 360).accessibilityLabel("Raise the goal by 15 minutes")
            }
            Text("\(model.todayFocusSeconds / 60) minutes of focus today. A day counts toward your streak at \(FocusModel.streakThreshold / 60) minutes.")
                .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
            InkRule(heavy: true)
            HStack { Spacer(); Button("Done") { dismiss() }.buttonStyle(InkButtonStyle()).keyboardShortcut(.cancelAction) }
        }.padding(28).frame(width: 460).font(Ink.sans()).foregroundStyle(Ink.text).background(Ink.paper)
    }
}

struct StudyBrowser: View {
    @ObservedObject var model: FocusModel
    @Environment(\.dismiss) private var dismiss
    @State private var address = "https://www.wikipedia.org"
    @State private var blockedURL: URL?
    @State private var addressError = ""
    @State private var webView = WKWebView()
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { webView.goBack() } label: { Image(systemName: "chevron.left") }.disabled(!webView.canGoBack)
                    .accessibilityLabel("Back")
                Button { webView.goForward() } label: { Image(systemName: "chevron.right") }.disabled(!webView.canGoForward)
                    .accessibilityLabel("Forward")
                TextField("Enter a website", text: $address).font(Ink.code(13)).textFieldStyle(.plain)
                    .padding(10).background(Ink.field).overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2)).onSubmit(load)
                Button(action: load) { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Load address")
                Button { dismiss() } label: { Image(systemName: "xmark") }.keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close study browser")
            }.buttonStyle(.plain).padding(16).background(Ink.rail)
            InkRule(heavy: true)
            if !addressError.isEmpty { Text(addressError).font(Ink.sans(12)).foregroundStyle(Ink.alert).padding(10) }
            if let blockedURL {
                VStack(spacing: 16) {
                    Text("THIS SITE IS BLOCKED").font(Ink.display(40, .semibold))
                    Text("\(blockedURL.host ?? "This site") is on your block list.").foregroundStyle(Ink.muted)
                    Text("Enter another address to continue.").font(Ink.sans(13)).foregroundStyle(Ink.muted)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.paper)
            } else {
                BrowserWebView(webView: webView, model: model, address: $address, blockedURL: $blockedURL)
            }
            InkRule(heavy: true)
            HStack {
                Text(model.blockedDomains.isEmpty ? "No blocked sites" : "Blocked: \(model.blockedDomains.joined(separator: " · "))")
                    .lineLimit(1).help(model.blockedDomains.joined(separator: ", "))
                Spacer()
                InkLabel("Study Browser", size: 13)
            }.font(Ink.sans(12)).foregroundStyle(Ink.muted).padding(12).background(Ink.rail)
        }.font(Ink.sans()).foregroundStyle(Ink.text).background(Ink.paper).onAppear(perform: load)
            .onChange(of: model.blockedDomains) { _ in
                if let url = webView.url, model.isBlocked(url) { webView.stopLoading(); blockedURL = url }
            }
    }
    private func load() {
        var value = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.contains("://") { value = "https://" + value }
        guard let url = URL(string: value), ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else {
            addressError = "Enter a valid website address."; return
        }
        addressError = ""
        address = url.absoluteString
        if model.isBlocked(url) { webView.stopLoading(); blockedURL = url; return }
        blockedURL = nil
        webView.load(URLRequest(url: url))
    }
}

struct BrowserWebView: NSViewRepresentable {
    let webView: WKWebView
    @ObservedObject var model: FocusModel
    @Binding var address: String
    @Binding var blockedURL: URL?
    func makeCoordinator() -> Coordinator { Coordinator(model: model, address: $address, blockedURL: $blockedURL) }
    func makeNSView(context: Context) -> WKWebView { webView.navigationDelegate = context.coordinator; return webView }
    func updateNSView(_ nsView: WKWebView, context: Context) { context.coordinator.model = model }
    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var model: FocusModel
        @Binding var address: String
        @Binding var blockedURL: URL?
        init(model: FocusModel, address: Binding<String>, blockedURL: Binding<URL?>) {
            self.model = model; self._address = address; self._blockedURL = blockedURL
        }
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            if model.isBlocked(url) {
                address = url.absoluteString; blockedURL = url; decisionHandler(.cancel)
            } else if navigationAction.targetFrame == nil {
                webView.load(navigationAction.request); decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if let url = webView.url { address = url.absoluteString }
        }
    }
}
