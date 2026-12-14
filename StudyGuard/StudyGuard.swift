import AppKit
import Combine
import SwiftUI
import WebKit

struct FocusApp: Codable, Identifiable, Hashable {
    var bundleID: String
    var name: String
    var id: String { bundleID }
}

struct StudySession: Codable, Identifiable {
    var id = UUID()
    var startedAt: Date
    var subject: String
    var seconds: Int
    var completed: Bool
}

struct StudyDay: Identifiable {
    var date: Date
    var seconds: Int
    var id: Date { date }
}

struct FocusTask: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var estimatedRounds: Int
    var completedRounds = 0
    var isDone = false
}

struct TopicTotal: Identifiable {
    var name: String
    var seconds: Int
    var id: String { name }
}

enum TimerPhase: String, CaseIterable, Identifiable {
    case focus, shortBreak, longBreak
    var id: String { rawValue }
    var title: String {
        switch self {
        case .focus: return "Focus"
        case .shortBreak: return "Short break"
        case .longBreak: return "Long break"
        }
    }
    var presets: [Int] {
        switch self {
        case .focus: return [25, 50, 90]
        case .shortBreak: return [5, 10, 15]
        case .longBreak: return [15, 20, 30]
        }
    }
}

private struct SavedTimerState: Codable {
    var duration: Int
    var secondsLeft: Int
    var isRunning: Bool
    var isBreak: Bool
    var breakDuration: Int
    var endDate: Date?
    var sessionStartedAt: Date?
    var accountedThrough: Date?
    var sessionSeconds: Int
    var recordedDays: [String: Int]?
    // Added in 1.7.0. Optional so timers saved by earlier versions still restore.
    var isPaused: Bool?
    var isLongBreak: Bool?
    var longBreakDuration: Int?
    var plannedSeconds: Int?
    var completedRounds: Int?
}

@MainActor
final class FocusModel: ObservableObject {
    /// A day counts toward a streak once it has this much focus time.
    static let streakThreshold = 25 * 60

    @Published var duration = 25
    @Published var secondsLeft = 25 * 60
    @Published var isRunning = false
    @Published private(set) var isPaused = false
    @Published var isBreak = false
    @Published private(set) var isLongBreak = false
    @Published var breakDuration = 5
    @Published var longBreakDuration = 15
    @Published private(set) var plannedSeconds = 25 * 60
    @Published private(set) var completedRounds = 0
    @Published var roundsBeforeLongBreak = 4 {
        didSet { defaults.set(roundsBeforeLongBreak, forKey: "roundsBeforeLongBreak") }
    }
    @Published var autoStartBreaks = false {
        didSet { defaults.set(autoStartBreaks, forKey: "autoStartBreaks") }
    }
    @Published var autoStartFocus = false {
        didSet { defaults.set(autoStartFocus, forKey: "autoStartFocus") }
    }
    @Published var chimeEnabled = true {
        didSet { defaults.set(chimeEnabled, forKey: "chimeEnabled") }
    }
    @Published private(set) var tasks: [FocusTask] = []
    @Published private(set) var activeTaskID: UUID?
    @Published var subject = "" {
        didSet { defaults.set(subject, forKey: "studySubject") }
    }
    @Published var dailyGoalMinutes = 60 {
        didSet { defaults.set(dailyGoalMinutes, forKey: "dailyGoalMinutes") }
    }
    @Published var history: [StudySession] = []
    @Published var selectedApps: [FocusApp] = []
    @Published var blockedDomains: [String] = ["youtube.com", "instagram.com"]
    @Published var newDomain = ""
    @Published var activeTab = 0
    @Published var notice = "Choose a duration, then start your session."
    @Published var totalFocusSeconds: Int
    @Published var todayFocusSeconds: Int
    @Published var sessionsStarted: Int

    private var endDate: Date?
    private var sessionStartedAt: Date?
    private var accountedThrough: Date?
    private var sessionSeconds = 0
    private var ticker: AnyCancellable?
    private var lifecycleObservers: [AnyCancellable] = []
    private var lastQuitRequest: [String: Date] = [:]
    private var browserChecksInProgress = Set<String>()
    private let defaults: UserDefaults
    private let statsDateKey = "focusSecondsByDay"
    private let timerStateKey = "savedTimerState"
    private var recordedToday: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        recordedToday = defaults.dictionary(forKey: statsDateKey) as? [String: Int] ?? [:]
        totalFocusSeconds = recordedToday.values.reduce(0, +)
        todayFocusSeconds = recordedToday[Self.dayKey(for: Date())] ?? 0
        sessionsStarted = defaults.integer(forKey: "completedFocusSessions")
        subject = defaults.string(forKey: "studySubject") ?? ""
        let savedGoal = defaults.integer(forKey: "dailyGoalMinutes")
        dailyGoalMinutes = savedGoal == 0 ? 60 : min(360, max(15, savedGoal))
        let savedRounds = defaults.integer(forKey: "roundsBeforeLongBreak")
        roundsBeforeLongBreak = savedRounds == 0 ? 4 : min(8, max(2, savedRounds))
        autoStartBreaks = defaults.bool(forKey: "autoStartBreaks")
        autoStartFocus = defaults.bool(forKey: "autoStartFocus")
        chimeEnabled = defaults.object(forKey: "chimeEnabled") as? Bool ?? true
        if let data = defaults.data(forKey: "studySessionHistory"),
           let saved = try? JSONDecoder().decode([StudySession].self, from: data) {
            history = saved
        }
        if let data = defaults.data(forKey: "selectedApps"),
           let saved = try? JSONDecoder().decode([FocusApp].self, from: data) {
            selectedApps = saved
        }
        let savedDomains = defaults.stringArray(forKey: "blockedDomains")
        if let savedDomains { blockedDomains = savedDomains }
        if let data = defaults.data(forKey: "focusTasks"),
           let saved = try? JSONDecoder().decode([FocusTask].self, from: data) {
            tasks = saved
            activeTaskID = defaults.string(forKey: "activeTaskID").flatMap(UUID.init(uuidString:))
            if let id = activeTaskID, !tasks.contains(where: { $0.id == id }) { activeTaskID = nil }
        } else {
            // First launch of 1.7: carry the topic typed in earlier versions into the plan.
            let topic = subject.trimmingCharacters(in: .whitespacesAndNewlines)
            if !topic.isEmpty {
                let task = FocusTask(title: String(topic.prefix(100)), estimatedRounds: 2)
                tasks = [task]
                activeTaskID = task.id
            }
            saveTasks()
        }
        restoreTimerState()
        refreshTicker()
        lifecycleObservers.append(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification).sink { [weak self] _ in
            self?.checkpointTimerState()
        })
        lifecycleObservers.append(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification).sink { [weak self] _ in
            self?.checkpointTimerState()
        })
        lifecycleObservers.append(Timer.publish(every: 60, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.refreshCalendarDay()
        })
    }

    var weeklyDays: [StudyDay] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (-6...0).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            return StudyDay(date: date, seconds: recordedToday[Self.dayKey(for: date)] ?? 0)
        }
    }

    var goalProgress: Double {
        min(1, Double(todayFocusSeconds) / Double(dailyGoalMinutes * 60))
    }

    // MARK: Phases and rounds

    var phase: TimerPhase { !isBreak ? .focus : (isLongBreak ? .longBreak : .shortBreak) }

    var phaseMinutes: Int { minutes(for: phase) }

    func minutes(for phase: TimerPhase) -> Int {
        switch phase {
        case .focus: return duration
        case .shortBreak: return breakDuration
        case .longBreak: return longBreakDuration
        }
    }

    /// Share of the current run that has elapsed, from 0 to 1.
    var progress: Double {
        guard isRunning, plannedSeconds > 0 else { return 0 }
        return min(1, max(0, 1 - Double(secondsLeft) / Double(plannedSeconds)))
    }

    /// Focus rounds finished in the current cycle, capped at the cycle length.
    var roundsInCycle: Int { min(completedRounds, roundsBeforeLongBreak) }

    var currentRound: Int {
        isBreak ? max(1, roundsInCycle) : min(completedRounds + 1, roundsBeforeLongBreak)
    }

    var plannedMinutes: Int { isRunning ? max(1, plannedSeconds / 60) : phaseMinutes }

    // MARK: Statistics

    func focusSeconds(on date: Date) -> Int { recordedToday[Self.dayKey(for: date)] ?? 0 }

    var weekFocusSeconds: Int { weeklyDays.reduce(0) { $0 + $1.seconds } }

    var roundsToday: Int {
        history.filter { $0.completed && Calendar.current.isDateInToday($0.startedAt) }.count
    }

    var roundsThisWeek: Int {
        let calendar = Calendar.current
        guard let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: Date())) else { return 0 }
        return history.filter { $0.completed && $0.startedAt >= start }.count
    }

    /// Consecutive days, ending today or yesterday, that reached the streak threshold.
    var currentStreak: Int {
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: Date())
        if focusSeconds(on: day) < Self.streakThreshold, let yesterday = calendar.date(byAdding: .day, value: -1, to: day) {
            day = yesterday
        }
        var count = 0
        while focusSeconds(on: day) >= Self.streakThreshold {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    var bestStreak: Int {
        let calendar = Calendar.current
        let days = recordedToday.filter { $0.value >= Self.streakThreshold }.keys.compactMap(Self.date(forKey:)).sorted()
        var best = 0
        var run = 0
        var previous: Date?
        for day in days {
            if let previous, calendar.dateComponents([.day], from: previous, to: day).day == 1 {
                run += 1
            } else {
                run = 1
            }
            best = max(best, run)
            previous = day
        }
        return max(best, currentStreak)
    }

    /// Columns of seven days for the focus calendar, oldest week first. Future days are nil.
    func calendarWeeks(_ count: Int = 20) -> [[StudyDay?]] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let first = calendar.date(byAdding: .weekOfYear, value: -(count - 1), to: thisWeek) else { return [] }
        return (0..<count).map { week in
            (0..<7).map { offset -> StudyDay? in
                guard let date = calendar.date(byAdding: .day, value: week * 7 + offset, to: first), date <= today else { return nil }
                return StudyDay(date: date, seconds: focusSeconds(on: date))
            }
        }
    }

    /// Focus time per session title over recent days, largest first.
    func topicTotals(days: Int = 30, limit: Int = 5) -> [TopicTotal] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        var totals: [String: Int] = [:]
        for session in history where session.startedAt >= cutoff {
            totals[session.subject, default: 0] += session.seconds
        }
        let rows: [TopicTotal] = totals.map { TopicTotal(name: $0.key, seconds: $0.value) }
        let sorted = rows.sorted { (first: TopicTotal, second: TopicTotal) -> Bool in
            if first.seconds != second.seconds { return first.seconds > second.seconds }
            return first.name < second.name
        }
        return Array(sorted.prefix(limit))
    }

    // MARK: Plan

    var activeTask: FocusTask? { tasks.first { $0.id == activeTaskID } }

    var upNextTasks: [FocusTask] { tasks.filter { !$0.isDone && $0.id != activeTaskID } }

    /// The task can change except while a focus round is running.
    var canChangeTask: Bool { !(isRunning && !isBreak) }

    func addTask(_ title: String, estimate: Int) {
        let clean = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        guard !clean.isEmpty else { return }
        let task = FocusTask(title: clean, estimatedRounds: min(12, max(1, estimate)))
        tasks.append(task)
        if activeTaskID == nil && canChangeTask {
            activeTaskID = task.id
            subject = task.title
        }
        saveTasks()
    }

    /// Selecting the active task again clears the selection.
    func selectTask(_ task: FocusTask?) {
        guard canChangeTask else { return }
        if let task, task.id != activeTaskID, !task.isDone {
            activeTaskID = task.id
            subject = task.title
        } else {
            activeTaskID = nil
            subject = ""
        }
        saveTasks()
    }

    func toggleDone(_ task: FocusTask) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].isDone.toggle()
        if tasks[index].isDone, activeTaskID == task.id, canChangeTask {
            if let next = upNextTasks.first {
                activeTaskID = next.id
                subject = next.title
            } else {
                activeTaskID = nil
                subject = ""
            }
        }
        saveTasks()
    }

    func removeTask(_ task: FocusTask) {
        guard task.id != activeTaskID || canChangeTask else { return }
        tasks.removeAll { $0.id == task.id }
        if activeTaskID == task.id {
            activeTaskID = nil
            subject = ""
        }
        saveTasks()
    }

    func clearFinishedTasks() {
        tasks.removeAll { $0.isDone && !($0.id == activeTaskID && !canChangeTask) }
        if let id = activeTaskID, !tasks.contains(where: { $0.id == id }) {
            activeTaskID = nil
            subject = ""
        }
        saveTasks()
    }

    private func saveTasks() {
        if let data = try? JSONEncoder().encode(tasks) { defaults.set(data, forKey: "focusTasks") }
        defaults.set(activeTaskID?.uuidString, forKey: "activeTaskID")
    }

    private func refreshCalendarDay() {
        todayFocusSeconds = recordedToday[Self.dayKey(for: Date())] ?? 0
    }

    func selectMode(isBreak: Bool) {
        selectPhase(isBreak ? .shortBreak : .focus)
    }

    func selectPhase(_ phase: TimerPhase) {
        guard !isRunning else { return }
        isBreak = phase != .focus
        isLongBreak = phase == .longBreak
        resetClock()
        saveTimerState()
    }

    func resetCycle() {
        guard !isRunning else { return }
        completedRounds = 0
        if isLongBreak { selectPhase(.focus) } else { saveTimerState() }
    }

    private func resetClock() {
        secondsLeft = phaseMinutes * 60
        plannedSeconds = secondsLeft
    }

    var timeString: String {
        String(format: "%02d:%02d", max(0, secondsLeft) / 60, max(0, secondsLeft) % 60)
    }

    func setDuration(_ minutes: Int) {
        guard !isRunning else { return }
        setLength(minutes, for: phase)
    }

    /// Changes a phase's length. A running timer keeps its current end time.
    func setLength(_ minutes: Int, for phase: TimerPhase) {
        switch phase {
        case .focus: duration = min(180, max(1, minutes))
        case .shortBreak: breakDuration = min(60, max(1, minutes))
        case .longBreak: longBreakDuration = min(60, max(1, minutes))
        }
        if !isRunning && phase == self.phase { resetClock() }
        saveTimerState()
    }

    func toggleSession() {
        if isRunning {
            endSession(message: isBreak ? "Break ended." : "Session ended.")
        } else {
            startSession()
        }
    }

    func togglePause() {
        guard isRunning else { return }
        if isPaused {
            endDate = Date().addingTimeInterval(TimeInterval(secondsLeft))
            accountedThrough = Date()
            isPaused = false
            notice = isBreak ? "Break resumed." : "Focus resumed. Selected app and tab controls are enabled."
            saveTimerState()
            refreshTicker()
            closeSelectedApps()
        } else {
            recordFocusTime()
            if let endDate { secondsLeft = max(0, Int(ceil(endDate.timeIntervalSinceNow))) }
            endDate = nil
            isPaused = true
            ticker?.cancel()
            ticker = nil
            notice = isBreak ? "Break paused." : "Paused. App and tab controls are off until you resume."
            saveTimerState()
        }
    }

    func extend(minutes: Int = 5) {
        guard isRunning, minutes > 0 else { return }
        let seconds = minutes * 60
        if !isPaused, let current = endDate {
            let extended = current.addingTimeInterval(TimeInterval(seconds))
            endDate = extended
            secondsLeft = max(0, Int(ceil(extended.timeIntervalSinceNow)))
        } else {
            secondsLeft += seconds
        }
        plannedSeconds += seconds
        notice = "Added \(minutes) minutes."
        saveTimerState()
    }

    private func startSession() {
        refreshCalendarDay()
        resetClock()
        sessionStartedAt = Date()
        accountedThrough = sessionStartedAt
        sessionSeconds = 0
        endDate = Date().addingTimeInterval(TimeInterval(secondsLeft))
        isPaused = false
        isRunning = true
        if !isBreak {
            sessionsStarted += 1
            defaults.set(sessionsStarted, forKey: "completedFocusSessions")
        }
        notice = isBreak ? "\(phase.title) active. App and tab controls are paused." : "Focus session active. Selected app and tab controls are enabled."
        saveTimerState()
        refreshTicker()
        closeSelectedApps()
    }

    func addApplication() {
        let panel = NSOpenPanel()
        panel.title = "Choose apps to restrict during focus"
        panel.prompt = "Add App"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { continue }
            let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            if !selectedApps.contains(where: { $0.bundleID == id }) {
                selectedApps.append(FocusApp(bundleID: id, name: name))
            }
        }
        saveApps()
        if isRunning { closeSelectedApps() }
    }

    func removeApp(_ app: FocusApp) {
        selectedApps.removeAll { $0.id == app.id }
        saveApps()
    }

    func addDomain() {
        let clean = newDomain.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .split(separator: "/").first.map(String.init) ?? ""
        guard !clean.isEmpty, clean.contains("."), !blockedDomains.contains(clean) else { return }
        blockedDomains.append(clean)
        defaults.set(blockedDomains, forKey: "blockedDomains")
        newDomain = ""
    }

    func removeDomain(_ domain: String) {
        blockedDomains.removeAll { $0 == domain }
        defaults.set(blockedDomains, forKey: "blockedDomains")
    }

    func isBlocked(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return blockedDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private func saveApps() {
        if let data = try? JSONEncoder().encode(selectedApps) { defaults.set(data, forKey: "selectedApps") }
    }

    private func refreshTicker() {
        ticker?.cancel()
        ticker = nil
        guard isRunning, !isPaused else { return }
        ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            guard let self, let endDate = self.endDate else { return }
            self.recordFocusTime()
            let remaining = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
            self.secondsLeft = remaining
            self.saveTimerState()
            self.closeSelectedApps()
            if remaining == 0 {
                let chime = self.chimeEnabled
                self.endSession(message: self.isBreak ? "Break complete." : "Session complete.", completed: true)
                if chime { NSSound(named: "Glass")?.play() }
            }
        }
    }

    private func recordFocusTime() {
        guard isRunning, !isBreak, var cursor = accountedThrough, let endDate else { return }
        let elapsed = max(0, Int(min(Date(), endDate).timeIntervalSince(cursor)))
        guard elapsed > 0 else { return }
        let target = cursor.addingTimeInterval(TimeInterval(elapsed))
        let origin = cursor
        while cursor < target {
            let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: cursor)) ?? target
            let segmentEnd = min(target, dayEnd)
            let seconds = Int(segmentEnd.timeIntervalSince(origin)) - Int(cursor.timeIntervalSince(origin))
            recordedToday[Self.dayKey(for: cursor), default: 0] += seconds
            cursor = segmentEnd
        }
        accountedThrough = target
        totalFocusSeconds += elapsed
        sessionSeconds += elapsed
        todayFocusSeconds = recordedToday[Self.dayKey(for: Date())] ?? 0
        defaults.set(recordedToday, forKey: statsDateKey)
    }

    private func checkpointTimerState() {
        if isRunning {
            recordFocusTime()
            if let endDate {
                secondsLeft = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
            }
        }
        saveTimerState()
    }

    private func saveTimerState() {
        let state = SavedTimerState(
            duration: duration,
            secondsLeft: secondsLeft,
            isRunning: isRunning,
            isBreak: isBreak,
            breakDuration: breakDuration,
            endDate: endDate,
            sessionStartedAt: sessionStartedAt,
            accountedThrough: accountedThrough,
            sessionSeconds: sessionSeconds,
            recordedDays: recordedToday,
            isPaused: isPaused,
            isLongBreak: isLongBreak,
            longBreakDuration: longBreakDuration,
            plannedSeconds: plannedSeconds,
            completedRounds: completedRounds
        )
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: timerStateKey)
        }
    }

    private func restoreTimerState() {
        guard let data = defaults.data(forKey: timerStateKey),
              let state = try? JSONDecoder().decode(SavedTimerState.self, from: data) else { return }
        duration = min(180, max(1, state.duration))
        breakDuration = min(60, max(1, state.breakDuration))
        longBreakDuration = min(60, max(1, state.longBreakDuration ?? 15))
        isBreak = state.isBreak
        isLongBreak = state.isBreak && (state.isLongBreak ?? false)
        isRunning = state.isRunning
        isPaused = state.isRunning && (state.isPaused ?? false)
        completedRounds = max(0, state.completedRounds ?? 0)
        secondsLeft = max(0, state.secondsLeft)
        plannedSeconds = max(1, state.plannedSeconds ?? max(secondsLeft, phaseMinutes * 60))
        endDate = state.endDate
        sessionStartedAt = state.sessionStartedAt
        accountedThrough = state.accountedThrough
        sessionSeconds = max(0, state.sessionSeconds)
        if let recordedDays = state.recordedDays {
            recordedToday = recordedDays
            totalFocusSeconds = recordedToday.values.reduce(0, +)
            refreshCalendarDay()
        }

        // Ignore incomplete active-session snapshots instead of leaving the timer stuck.
        if isRunning && (sessionStartedAt == nil || accountedThrough == nil || (!isPaused && endDate == nil)) {
            isRunning = false
            isPaused = false
            endDate = nil
            sessionStartedAt = nil
            accountedThrough = nil
            sessionSeconds = 0
            resetClock()
        } else if isRunning && isPaused {
            endDate = nil
            notice = isBreak ? "Break paused." : "Paused. Resume when you are ready."
            saveTimerState()
        } else if isRunning, let endDate {
            secondsLeft = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
            recordFocusTime()
            notice = isBreak ? "Break resumed." : "Focus session resumed."
            if secondsLeft == 0 {
                endSession(message: isBreak ? "Break completed while StudyGuard was closed." : "Focus session completed while StudyGuard was closed.", completed: true, autoAdvance: false)
            } else {
                saveTimerState()
            }
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static func dayKey(for date: Date) -> String {
        dayFormatter.timeZone = .current
        return dayFormatter.string(from: date)
    }

    private static func date(forKey key: String) -> Date? {
        dayFormatter.timeZone = .current
        return dayFormatter.date(from: key)
    }

    private func closeSelectedApps() {
        guard isRunning, !isBreak, !isPaused else { return }
        let browserNames = [
            "com.apple.Safari": "Safari",
            "com.google.Chrome": "Google Chrome",
            "com.microsoft.edgemac": "Microsoft Edge",
            "com.brave.Browser": "Brave Browser"
        ]
        let browserMarkers = ["safari", "chrome", "chromium", "edge", "brave", "firefox", "arc", "opera", "vivaldi", "orion", "browser"]
        for selected in selectedApps {
            if let browserName = browserNames[selected.bundleID] {
                closeBlockedTabs(in: selected, appleScriptName: browserName)
                continue
            }
            let appIdentity = (selected.name + " " + selected.bundleID).lowercased()
            if browserMarkers.contains(where: appIdentity.contains) {
                notice = "\(selected.name) stays open. Tab closing currently supports Safari, Chrome, Edge, and Brave."
                continue
            }
            for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == selected.bundleID {
                guard let id = app.bundleIdentifier else { continue }
                if let lastRequest = lastQuitRequest[id], Date().timeIntervalSince(lastRequest) < 15 { continue }
                lastQuitRequest[id] = Date()
                app.terminate() // Graceful request; the user can cancel if the app has unsaved work.
            }
        }
    }

    private func closeBlockedTabs(in app: FocusApp, appleScriptName: String) {
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == app.bundleID }),
              !blockedDomains.isEmpty,
              browserChecksInProgress.insert(app.bundleID).inserted else { return }
        let now = Date()
        if let lastRequest = lastQuitRequest[app.bundleID], now.timeIntervalSince(lastRequest) < 3 {
            browserChecksInProgress.remove(app.bundleID)
            return
        }
        lastQuitRequest[app.bundleID] = now
        let hosts = blockedDomains.map {
            "\"\($0.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\""
        }.joined(separator: ", ")
        let scriptSource = """
        set blockedHosts to {\(hosts)}
        tell application "\(appleScriptName)"
            repeat with winRef in windows
                repeat with tabRef in tabs of winRef
                    try
                        set tabURL to URL of tabRef
                        repeat with hostRef in blockedHosts
                            if tabURL contains (hostRef as text) then
                                close tabRef
                                exit repeat
                            end if
                        end repeat
                    end try
                end repeat
            end repeat
        end tell
        """
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var error: NSDictionary?
            NSAppleScript(source: scriptSource)?.executeAndReturnError(&error)
            let hadError = error != nil
            DispatchQueue.main.async { [weak self] in
                self?.browserChecksInProgress.remove(app.bundleID)
                if hadError {
                    self?.notice = "Allow StudyGuard to control \(appleScriptName) in System Settings → Privacy & Security → Automation."
                }
            }
        }
    }

    /// Ends the current run. A completed run advances the cycle: focus → break → focus.
    /// `autoAdvance` is false when a run finished while the app was closed, so nothing starts late.
    private func endSession(message: String, completed: Bool = false, autoAdvance: Bool = true) {
        recordFocusTime()
        let finishedBreak = isBreak
        let finishedLongBreak = isBreak && isLongBreak
        if !isBreak, sessionSeconds > 0, let startedAt = sessionStartedAt {
            let title = subject.trimmingCharacters(in: .whitespacesAndNewlines)
            history.insert(StudySession(startedAt: startedAt, subject: title.isEmpty ? "Focus session" : title, seconds: sessionSeconds, completed: completed), at: 0)
            history = Array(history.prefix(100))
            if let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: "studySessionHistory") }
        }
        isRunning = false
        isPaused = false
        endDate = nil
        sessionStartedAt = nil
        accountedThrough = nil
        sessionSeconds = 0
        ticker?.cancel()
        ticker = nil
        var text = message
        var startNext = false
        if completed && !finishedBreak {
            completedRounds += 1
            if let id = activeTaskID, let index = tasks.firstIndex(where: { $0.id == id }) {
                tasks[index].completedRounds += 1
                saveTasks()
            }
            isBreak = true
            isLongBreak = completedRounds >= roundsBeforeLongBreak
            text = isLongBreak ? "Round \(roundsInCycle) of \(roundsBeforeLongBreak) complete. Time for a long break." : "Round complete. Take a short break."
            startNext = autoAdvance && autoStartBreaks
        } else if finishedBreak {
            // Breaks, finished or ended early, return to focus. A long break starts a new cycle.
            if finishedLongBreak { completedRounds = 0 }
            isBreak = false
            isLongBreak = false
            if completed {
                text = "Break complete. Ready for the next round."
                startNext = autoAdvance && autoStartFocus
            }
        }
        resetClock()
        notice = text
        saveTimerState()
        if startNext {
            startSession()
            notice = text + (isBreak ? " The break started automatically." : " The next round started automatically.")
        }
    }
}
