import AppKit
import SwiftUI

// MARK: Shared pieces

/// A boxed bar that fills from the left as the run elapses.
struct InkProgressBar: View {
    let progress: Double
    let accent: Color
    var height: CGFloat = 18
    var body: some View {
        GeometryReader { geometry in
            let inner = max(0, geometry.size.width - 4)
            let width = inner * min(1, max(0, progress))
            ZStack(alignment: .leading) {
                Rectangle().fill(Ink.paper)
                Rectangle().fill(accent).frame(width: width).padding(.leading, 2)
                if width > 0 && width < inner {
                    Rectangle().fill(Ink.ink).frame(width: 2).offset(x: width)
                }
            }
        }
        .frame(height: height)
        .overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
        .accessibilityHidden(true)
    }
}

/// A small square and a word: RUNNING, PAUSED or READY.
struct TimerStatus: View {
    @ObservedObject var model: FocusModel
    var size: CGFloat = 15
    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(model.isRunning && !model.isPaused ? Ink.phaseAccent(isBreak: model.isBreak) : Ink.paper)
                .frame(width: size * 0.6, height: size * 0.6)
                .overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
            Text(model.isRunning ? (model.isPaused ? "PAUSED" : "RUNNING") : "READY")
                .font(Ink.display(size, .semibold)).tracking(size * 0.08)
        }.accessibilityElement(children: .combine)
    }
}

/// Pause or resume, +5 min and end while running; presets and start otherwise.
struct TimerControls: View {
    @ObservedObject var model: FocusModel
    var height: CGFloat = 56
    var showPresets = true
    var body: some View {
        HStack(spacing: 10) {
            if model.isRunning {
                Button { model.togglePause() } label: {
                    Text(model.isPaused ? "Resume" : "Pause").frame(maxWidth: .infinity)
                }.buttonStyle(InkButtonStyle(height: height, fontSize: height * 0.39))
                Button("+5 min") { model.extend(minutes: 5) }
                    .buttonStyle(InkButtonStyle(primary: false, height: height, fontSize: height * 0.34))
                    .accessibilityLabel("Add 5 minutes")
                Button(model.isBreak ? "End break" : "End") { model.toggleSession() }
                    .buttonStyle(InkButtonStyle(primary: false, height: height, fontSize: height * 0.34))
                    .accessibilityLabel(model.isBreak ? "End break" : "End session")
            } else {
                if showPresets {
                    InkSegments(options: model.phase.presets.map { (value: $0, title: "\($0) min") },
                                selection: model.phaseMinutes, height: height, fontSize: height * 0.34) { model.setDuration($0) }
                }
                Button { model.toggleSession() } label: {
                    Text(model.isBreak ? "Start break" : "Start focus").frame(maxWidth: .infinity)
                }.buttonStyle(InkButtonStyle(height: height, fontSize: height * 0.39))
            }
        }
    }
}

// MARK: Session

struct SessionView: View {
    @ObservedObject var model: FocusModel
    @ObservedObject var ambient: AmbientPlayer
    let editDistractions: () -> Void
    let editGoal: () -> Void
    @State private var newTask = ""
    @State private var newEstimate = 2

    init(model: FocusModel, ambient: AmbientPlayer, editDistractions: @escaping () -> Void, editGoal: @escaping () -> Void) {
        self.model = model
        self.ambient = ambient
        self.editDistractions = editDistractions
        self.editGoal = editGoal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 40) {
                timer.frame(maxWidth: .infinity, alignment: .leading)
                side.frame(width: 290)
            }.padding(.top, 26)
            InkRule(heavy: true).padding(.top, 30)
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                InkLabel(blockingTitle, size: 16, color: Ink.text)
                Text(distractionSummary).foregroundStyle(Ink.muted).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                InkLink(title: "Edit", action: editDistractions).accessibilityLabel("Edit distractions")
            }.padding(.top, 14)
            Text(model.notice).font(Ink.sans(13)).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
        }
    }

    private var blockingTitle: String {
        if model.isBreak { return "Controls paused during breaks" }
        return model.isPaused ? "Blocking paused" : "Blocking during focus"
    }

    private var distractionSummary: String {
        let items = model.selectedApps.map(\.name) + model.blockedDomains
        return items.isEmpty ? "No apps or sites selected" : items.joined(separator: " · ")
    }

    // MARK: Timer column

    private var timer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                InkSegments(options: TimerPhase.allCases.map { (value: $0, title: $0.title) },
                            selection: model.phase) { model.selectPhase($0) }
                    .disabled(model.isRunning)
                Spacer(minLength: 8)
                TimerStatus(model: model)
            }
            Text(model.timeString).font(Ink.display(188, .semibold)).monospacedDigit().tracking(-3)
                .lineLimit(1).minimumScaleFactor(0.4)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                .accessibilityLabel("Time remaining: \(model.timeString)")
            VStack(spacing: 6) {
                InkProgressBar(progress: model.progress, accent: Ink.phaseAccent(isBreak: model.isBreak))
                HStack(spacing: 0) {
                    ForEach(Array(minuteMarks.enumerated()), id: \.offset) { index, mark in
                        Text(mark).font(Ink.display(13, .medium)).foregroundStyle(Ink.muted).monospacedDigit()
                        if index < minuteMarks.count - 1 { Spacer(minLength: 0) }
                    }
                }.accessibilityHidden(true)
            }.padding(.top, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Int(model.progress * Double(model.plannedMinutes))) of \(model.plannedMinutes) minutes elapsed")
            rounds.padding(.top, 20)
            TimerControls(model: model).padding(.top, 24)
            sound.padding(.top, 24)
        }
    }

    private var minuteMarks: [String] {
        let total = model.plannedMinutes
        return (0...5).map { step in
            let value = Int((Double(total) * Double(step) / 5).rounded())
            return step == 5 ? "\(value) MIN" : "\(value)"
        }
    }

    private var rounds: some View {
        HStack(spacing: 6) {
            ForEach(0..<model.roundsBeforeLongBreak, id: \.self) { index in
                roundBlock(index)
            }
            Text(roundsText).font(Ink.display(15, .medium)).tracking(0.75).foregroundStyle(Ink.muted)
                .lineLimit(1).minimumScaleFactor(0.75).padding(.leading, 10)
            Spacer(minLength: 0)
            if !model.isRunning && model.completedRounds > 0 {
                InkLink(title: "Reset") { model.resetCycle() }.accessibilityLabel("Start a new cycle of rounds")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func roundBlock(_ index: Int) -> some View {
        let done = index < model.roundsInCycle
        let current = !model.isBreak && index == model.roundsInCycle
        return Rectangle()
            .fill(done ? Ink.ink : current ? Ink.yellow : Color.clear)
            .frame(width: 40, height: 12)
            .overlay(Rectangle().strokeBorder(done || current ? Ink.ink : Ink.empty, lineWidth: 2))
            .accessibilityHidden(true)
    }

    private var roundsText: String {
        let total = model.roundsBeforeLongBreak
        switch model.phase {
        case .focus: return "ROUND \(model.currentRound) OF \(total) · LONG BREAK AFTER ROUND \(total)"
        case .shortBreak: return "BREAK AFTER ROUND \(model.roundsInCycle) OF \(total)"
        case .longBreak: return "LONG BREAK · A NEW CYCLE STARTS NEXT"
        }
    }

    private var sound: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkRule().padding(.bottom, 8)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    soundLabel
                    soundPicker
                    Spacer(minLength: 8)
                    volume
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 16) { soundLabel; soundPicker }
                    volume
                }
            }
            Text(ambient.statusText).font(Ink.sans(12)).foregroundStyle(ambient.failed ? Ink.alert : Ink.muted)
        }
    }

    private var soundLabel: some View { InkLabel("Sound", size: 15, color: Ink.text) }

    private var soundPicker: some View {
        InkSegments(options: AmbientSound.allCases.map { (value: $0, title: $0.title) },
                    selection: ambient.sound, height: 32, fontSize: 14) { ambient.sound = $0 }
    }

    private var volume: some View {
        HStack(spacing: 8) {
            InkLabel("Vol", size: 14, color: Ink.text)
            Slider(value: $ambient.volume, in: 0...1).frame(width: 110).tint(Ink.ink)
                .accessibilityLabel("Sound volume")
        }.disabled(ambient.sound == .off).opacity(ambient.sound == .off ? 0.4 : 1)
    }

    // MARK: Today and plan column

    private var side: some View {
        VStack(alignment: .leading, spacing: 0) {
            InkLabel("Today", size: 14, weight: .medium)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(model.todayFocusSeconds / 60)").font(Ink.display(96, .semibold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("/ \(model.dailyGoalMinutes) MIN").font(Ink.display(24, .medium)).foregroundStyle(Ink.muted)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(model.todayFocusSeconds / 60) of \(model.dailyGoalMinutes) minutes today")
            InkProgressBar(progress: model.goalProgress, accent: Ink.yellow, height: 12).padding(.top, 10)
            HStack(alignment: .firstTextBaseline) {
                Text(todayLine).font(Ink.display(15, .medium)).tracking(0.75).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                InkLink(title: "Edit goal", action: editGoal)
            }.padding(.top, 10)

            InkSectionHeader(title: "Plan", detail: "Rounds").padding(.top, 28)
            if model.tasks.isEmpty {
                Text("Add what you want to work on. Each finished focus round counts toward the task you pick.")
                    .font(Ink.sans(13)).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 12)
            }
            ForEach(orderedTasks) { task in
                TaskRow(model: model, task: task)
            }
            addTask.padding(.top, 12)
            if model.tasks.contains(where: \.isDone) {
                InkLink(title: "Clear finished") { model.clearFinishedTasks() }.padding(.top, 12)
            }
            if !model.canChangeTask {
                Text("The task stays fixed until this round ends.").font(Ink.sans(12)).foregroundStyle(Ink.muted).padding(.top, 10)
            }
        }
    }

    private var todayLine: String {
        let streak = model.currentStreak
        return "\(streak)-DAY STREAK · \(model.roundsToday) ROUND\(model.roundsToday == 1 ? "" : "S")"
    }

    private var orderedTasks: [FocusTask] {
        let active = model.activeTask.map { [$0] } ?? []
        let done = model.tasks.filter { $0.isDone && $0.id != model.activeTask?.id }
        return active + model.upNextTasks + done
    }

    private var addTask: some View {
        HStack(spacing: 8) {
            InkField(placeholder: "Add a task", text: $newTask, onSubmit: submitTask)
                .onChange(of: newTask) { value in
                    if value.count > 100 { newTask = String(value.prefix(100)) }
                }
            Menu {
                ForEach(1...8, id: \.self) { rounds in
                    Button("\(rounds) round\(rounds == 1 ? "" : "s")") { newEstimate = rounds }
                }
            } label: {
                Text("×\(newEstimate)").font(Ink.display(16, .semibold))
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .padding(.horizontal, 10).frame(height: 38)
            .overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
            .help("Estimated rounds")
            .accessibilityLabel("Estimated rounds: \(newEstimate)")
            Button("Add", action: submitTask)
                .buttonStyle(InkButtonStyle(kind: .dark, height: 38, fontSize: 16))
                .disabled(newTask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func submitTask() {
        model.addTask(newTask, estimate: newEstimate)
        newTask = ""
    }
}

private struct TaskRow: View {
    @ObservedObject var model: FocusModel
    let task: FocusTask
    @State private var hovering = false

    var body: some View {
        let active = task.id == model.activeTask?.id
        let tint = active ? Ink.onYellow : (task.isDone ? Ink.muted : Ink.text)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { model.toggleDone(task) } label: {
                    Rectangle().fill(task.isDone ? tint : Color.clear).frame(width: 16, height: 16)
                        .overlay(Rectangle().strokeBorder(tint, lineWidth: 2))
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(task.isDone ? "Mark \(task.title) not done" : "Mark \(task.title) done")
                Button { model.selectTask(task) } label: {
                    Text(task.title).font(Ink.sans(15, active ? .semibold : .regular)).strikethrough(task.isDone)
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!model.canChangeTask || task.isDone)
                    .help(active ? "Working on \(task.title). Click to clear." : task.title)
                    .accessibilityLabel(active ? "\(task.title), current task" : "Work on \(task.title)")
                if hovering && (!active || model.canChangeTask) {
                    Button { model.removeTask(task) } label: {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).padding(4)
                    }.buttonStyle(.plain).accessibilityLabel("Remove \(task.title)")
                }
                Text("\(task.completedRounds)/\(task.estimatedRounds)").font(Ink.display(17, .semibold)).monospacedDigit()
                    .accessibilityLabel("\(task.completedRounds) of \(task.estimatedRounds) rounds")
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 8).frame(minHeight: 46)
            .background(active ? Ink.yellow : Color.clear)
            InkRule()
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button(task.isDone ? "Mark not done" : "Mark done") { model.toggleDone(task) }
            Button("Remove") { model.removeTask(task) }.disabled(active && !model.canChangeTask)
        }
    }
}

// MARK: History

struct HistoryView: View {
    @ObservedObject var model: FocusModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            stats
            calendar.padding(.top, 28)
            HStack(alignment: .top, spacing: 40) {
                lastSevenDays.frame(maxWidth: .infinity)
                timeByTask.frame(maxWidth: .infinity)
            }.padding(.top, 30)
            recent.padding(.top, 32)
        }
    }

    // MARK: Scoreboard

    private var stats: some View {
        let week = model.weekFocusSeconds
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                stat("Today", value: "\(model.todayFocusSeconds / 60)", unit: "MIN", note: "of a \(model.dailyGoalMinutes) min goal")
                divider
                stat("This week", value: "\(week / 3600):\(String(format: "%02d", (week % 3600) / 60))", unit: "H",
                     note: "\(model.roundsThisWeek) round\(model.roundsThisWeek == 1 ? "" : "s")")
                divider
                stat("Streak", value: "\(model.currentStreak)", unit: model.currentStreak == 1 ? "DAY" : "DAYS",
                     note: "A day counts at \(FocusModel.streakThreshold / 60) min", highlight: true)
                divider
                stat("Best streak", value: "\(model.bestStreak)", unit: model.bestStreak == 1 ? "DAY" : "DAYS",
                     note: "\(Ink.duration(model.totalFocusSeconds)) in total")
            }.fixedSize(horizontal: false, vertical: true)
            InkRule(heavy: true)
        }.padding(.top, 0)
    }

    private var divider: some View { Rectangle().fill(Ink.ink).frame(width: 2).accessibilityHidden(true) }

    private func stat(_ label: String, value: String, unit: String, note: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label.uppercased()).font(Ink.display(14, .semibold)).tracking(1.1)
            (Text(value).font(Ink.display(64, .semibold)) + Text(" \(unit)").font(Ink.display(22, .medium)))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            Text(note).font(Ink.sans(13)).foregroundStyle(highlight ? Ink.onYellow : Ink.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(highlight ? Ink.onYellow : Ink.text)
        .padding(EdgeInsets(top: 18, leading: 20, bottom: 20, trailing: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(highlight ? Ink.yellow : Color.clear)
        .accessibilityElement(children: .combine)
    }

    // MARK: Focus calendar

    private var calendar: some View {
        let weeks = model.calendarWeeks(20)
        let goal = max(1, model.dailyGoalMinutes * 60)
        let goalDays = weeks.joined().compactMap { $0 }.filter { $0.seconds >= goal }.count
        return VStack(alignment: .leading, spacing: 0) {
            InkSectionHeader(title: "Focus calendar", detail: "Last 20 weeks")
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(0..<7, id: \.self) { row in
                        Text(row % 2 == 0 ? weekdaySymbol(row) : "").font(Ink.display(12, .semibold))
                            .foregroundStyle(Ink.muted).frame(height: 16)
                    }
                }
                HStack(spacing: 3) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: 3) {
                            ForEach(0..<week.count, id: \.self) { row in
                                calendarCell(week[row], goal: goal)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Daily focus over the last 20 weeks. The goal was met on \(goalDays) day\(goalDays == 1 ? "" : "s").")
            }.padding(.top, 18)
            HStack(spacing: 4) {
                InkLabel("None", size: 13)
                ForEach(0..<Ink.heat.count, id: \.self) { level in
                    Rectangle().fill(Ink.heat[level]).frame(width: 12, height: 12)
                }
                InkLabel("Goal met", size: 13).padding(.trailing, 14)
                Rectangle().fill(Ink.yellow).frame(width: 12, height: 12).overlay(Rectangle().strokeBorder(Ink.ink, lineWidth: 2))
                InkLabel("Today", size: 13)
            }.padding(.top, 12).accessibilityHidden(true)
        }
    }

    private func weekdaySymbol(_ row: Int) -> String {
        let calendar = Calendar.current
        let symbols = calendar.shortWeekdaySymbols
        return symbols[(calendar.firstWeekday - 1 + row) % 7].uppercased()
    }

    @ViewBuilder
    private func calendarCell(_ day: StudyDay?, goal: Int) -> some View {
        if let day {
            let today = Calendar.current.isDateInToday(day.date)
            Rectangle().fill(today ? Ink.yellow : Ink.heat[heatLevel(day.seconds, goal: goal)])
                .frame(width: 16, height: 16)
                .overlay(Rectangle().strokeBorder(today ? Ink.ink : Color.clear, lineWidth: 2))
                .help("\(day.date.formatted(date: .abbreviated, time: .omitted)): \(day.seconds / 60) min")
        } else {
            Color.clear.frame(width: 16, height: 16)
        }
    }

    private func heatLevel(_ seconds: Int, goal: Int) -> Int {
        guard seconds > 0 else { return 0 }
        let share = Double(seconds) / Double(goal)
        if share >= 1 { return 4 }
        if share >= 0.67 { return 3 }
        if share >= 0.34 { return 2 }
        return 1
    }

    // MARK: Last 7 days and time by task

    private var lastSevenDays: some View {
        let days = model.weeklyDays
        let maximum = max(3600, days.map(\.seconds).max() ?? 0)
        return VStack(alignment: .leading, spacing: 0) {
            InkSectionHeader(title: "Last 7 days", detail: Ink.hoursMinutes(model.weekFocusSeconds), emphasizeDetail: true)
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(days) { day in
                    let today = Calendar.current.isDateInToday(day.date)
                    VStack(spacing: 6) {
                        Spacer(minLength: 0)
                        Text("\(day.seconds / 60)").font(Ink.display(14, .semibold)).monospacedDigit()
                        Rectangle().fill(today ? Ink.yellow : Ink.ink)
                            .frame(height: day.seconds == 0 ? 0 : max(3, 112 * Double(day.seconds) / Double(maximum)))
                            .overlay(Rectangle().strokeBorder(today && day.seconds > 0 ? Ink.ink : Color.clear, lineWidth: 2))
                    }.frame(maxWidth: .infinity).frame(height: 150)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(day.date.formatted(date: .abbreviated, time: .omitted)): \(day.seconds / 60) focus minutes")
                }
            }.padding(.top, 16)
            InkRule(heavy: true)
            HStack(spacing: 12) {
                ForEach(days) { day in
                    let today = Calendar.current.isDateInToday(day.date)
                    Text(day.date.formatted(.dateTime.weekday(.abbreviated)).uppercased())
                        .font(Ink.display(14, .semibold)).tracking(0.7)
                        .foregroundStyle(today ? Ink.text : Ink.muted).frame(maxWidth: .infinity)
                }
            }.padding(.top, 8).accessibilityHidden(true)
        }
    }

    private var timeByTask: some View {
        let topics = model.topicTotals(days: 30, limit: 5)
        let maximum = max(1, topics.first?.seconds ?? 1)
        return VStack(alignment: .leading, spacing: 0) {
            InkSectionHeader(title: "Time by task", detail: "Last 30 days")
            if topics.isEmpty {
                Text("Pick a task in Plan before a round. Time per task shows here.")
                    .foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true).padding(.vertical, 14)
            }
            ForEach(topics) { topic in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 12) {
                        Text(topic.name).lineLimit(1).help(topic.name)
                        Spacer(minLength: 8)
                        Text(Ink.hoursMinutes(topic.seconds)).font(Ink.display(17, .semibold)).monospacedDigit()
                    }
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Rectangle().fill(Ink.heat[0])
                            Rectangle().fill(Ink.ink).frame(width: geometry.size.width * Double(topic.seconds) / Double(maximum))
                        }
                    }.frame(height: 6).accessibilityHidden(true)
                }.padding(.top, 10).padding(.bottom, 8)
                    .accessibilityElement(children: .combine)
                InkRule()
            }
        }
    }

    // MARK: Recent sessions

    private var recent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("RECENT SESSIONS").font(Ink.display(24, .semibold)).tracking(0.7).accessibilityAddTraits(.isHeader)
                Spacer()
                InkLabel("Last 8", size: 13, weight: .medium)
            }.padding(.bottom, 8)
            if model.history.isEmpty {
                InkRule(heavy: true)
                Text("No sessions yet. Your next focus round will appear here.")
                    .foregroundStyle(Ink.muted).padding(.vertical, 20)
            } else {
                HStack(spacing: 16) {
                    columnTitle("Task").frame(maxWidth: .infinity, alignment: .leading)
                    columnTitle("Started").frame(width: 170, alignment: .leading)
                    columnTitle("Length").frame(width: 90, alignment: .leading)
                    columnTitle("Result").frame(width: 120, alignment: .leading)
                }.padding(.bottom, 8).accessibilityHidden(true)
                InkRule(heavy: true)
                ForEach(Array(model.history.prefix(8))) { item in
                    HStack(spacing: 16) {
                        Text(item.subject).lineLimit(1).help(item.subject)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(started(item.startedAt)).foregroundStyle(Ink.muted).frame(width: 170, alignment: .leading)
                        Text(Ink.duration(item.seconds, precise: true).uppercased()).font(Ink.display(17, .semibold))
                            .monospacedDigit().frame(width: 90, alignment: .leading)
                        Text(item.completed ? "COMPLETED" : "ENDED EARLY").font(Ink.display(15, .semibold)).tracking(0.75)
                            .foregroundStyle(item.completed ? Ink.text : Ink.muted).frame(width: 120, alignment: .leading)
                    }.padding(.vertical, 11).accessibilityElement(children: .combine)
                    InkRule()
                }
            }
        }
    }

    private func columnTitle(_ title: String) -> some View {
        Text(title.uppercased()).font(Ink.display(14, .semibold)).tracking(1.1)
    }

    private func started(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(date) { return "Today, \(time)" }
        if calendar.isDateInYesterday(date) { return "Yesterday, \(time)" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }
}

// MARK: Menu bar

/// The menu bar item: an icon, plus the time while a run is going.
struct MenuBarLabel: View {
    @ObservedObject var model: FocusModel
    var body: some View {
        if model.isRunning {
            let symbol = model.isPaused ? "pause.fill" : (model.isBreak ? "cup.and.saucer.fill" : "timer")
            Text("\(Image(systemName: symbol)) \(model.timeString)").monospacedDigit()
                .accessibilityLabel("StudyGuard, \(model.phase.title), \(model.timeString) left")
        } else {
            Image(systemName: "timer").accessibilityLabel("StudyGuard")
        }
    }
}

struct MenuBarTimerView: View {
    @ObservedObject var model: FocusModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(phaseLine).font(Ink.display(14, .semibold)).tracking(1.1)
                Spacer()
                TimerStatus(model: model, size: 14)
            }
            Text(model.timeString).font(Ink.display(96, .semibold)).monospacedDigit().tracking(-1)
                .lineLimit(1).minimumScaleFactor(0.5).padding(.top, 4)
                .accessibilityLabel("Time remaining: \(model.timeString)")
            Text(model.activeTask?.title ?? (model.isBreak ? "On a break" : "No task picked"))
                .foregroundStyle(Ink.muted).lineLimit(1)
            InkProgressBar(progress: model.progress, accent: Ink.phaseAccent(isBreak: model.isBreak), height: 14).padding(.top, 14)
            TimerControls(model: model, height: 44, showPresets: false).padding(.top, 14)

            if !model.upNextTasks.isEmpty {
                HStack {
                    InkLabel("Up next", size: 14, color: Ink.text)
                    Spacer()
                    InkLabel("Rounds", size: 14)
                }.padding(.top, 20).padding(.bottom, 6)
                InkRule(heavy: true)
                ForEach(model.upNextTasks.prefix(3)) { task in
                    Button { model.selectTask(task) } label: {
                        HStack {
                            Text(task.title).lineLimit(1)
                            Spacer()
                            Text("\(task.completedRounds)/\(task.estimatedRounds)").font(Ink.display(16, .semibold)).monospacedDigit()
                        }.frame(minHeight: 40).contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(!model.canChangeTask)
                        .accessibilityLabel("Work on \(task.title)")
                    InkRule()
                }
            }

            HStack(alignment: .firstTextBaseline) {
                InkLabel("Today", size: 14, color: Ink.text)
                Spacer()
                Text("\(model.todayFocusSeconds / 60)").font(Ink.display(20, .semibold)).monospacedDigit()
                Text("/ \(model.dailyGoalMinutes) MIN").font(Ink.display(14, .semibold)).foregroundStyle(Ink.muted)
            }.padding(.top, 20)
            InkProgressBar(progress: model.goalProgress, accent: Ink.yellow, height: 10).padding(.top, 6)

            InkRule(heavy: true).padding(.top, 20)
            HStack {
                Button { openMainWindow() } label: {
                    Text("OPEN STUDYGUARD").font(Ink.display(16, .semibold)).tracking(1).underline()
                }.buttonStyle(.plain)
                Spacer()
                Button { NSApp.terminate(nil) } label: {
                    Text("QUIT").font(Ink.display(16, .semibold)).tracking(1).foregroundStyle(Ink.muted)
                }.buttonStyle(.plain).accessibilityLabel("Quit StudyGuard")
            }.frame(minHeight: 32).padding(.top, 10)
        }
        .padding(.horizontal, 20).padding(.vertical, 18).frame(width: 320)
        .font(Ink.sans(14)).foregroundStyle(Ink.text).background(Ink.paper)
    }

    private var phaseLine: String {
        model.isBreak ? model.phase.title.uppercased() : "FOCUS · ROUND \(model.currentRound)/\(model.roundsBeforeLongBreak)"
    }

    private func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
        }
    }
}
