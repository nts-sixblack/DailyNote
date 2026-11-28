import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var dailyNote: Note?
    @State private var calendarModel = CalendarModel.shared
    @State private var editingEvent: EventDraft?
    @State private var viewedOtherDay = false
    @State private var isWide = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var items: [ChecklistItem]
    @Query private var routines: [Routine]
    @Query private var routineLogs: [RoutineLog]
    @Query(filter: #Predicate<Note> { !$0.isTrashed && $0.showOnLockScreen }, sort: \Note.updatedAt, order: .reverse)
    private var lockNotes: [Note]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heading
                weekStrip
                    .notebookPanel()

                if isWide && !dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 16) {
                        VStack(spacing: 16) {
                            tasks
                            journal
                        }
                        VStack(spacing: 16) {
                            agenda
                            lockScreenNotes
                        }
                        .frame(maxWidth: 340)
                    }
                } else {
                    tasks
                    agenda
                    journal
                    lockScreenNotes
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            .frame(maxWidth: 1_100)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.background)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 780 } action: { isWide = $0 }
        .navigationTitle("Hôm nay")
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Ghi chú mới", systemImage: "square.and.pencil") { model.createNote(in: context) }
            }
        }
        .onAppear {
            if day < Calendar.current.startOfDay(for: Date()) && !viewedOtherDay {
                day = Calendar.current.startOfDay(for: Date())
            }
            loadDaily()
        }
        .onChange(of: day) { loadDaily() }
        .sheet(item: $editingEvent) { EventEditorView(draft: $0) }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if Calendar.current.isDateInToday(day) {
                    Text(greeting)
                } else {
                    Text(day.formatted(.dateTime.weekday(.wide).locale(.dailyNoteVietnamese)).capitalized)
                }
            }
            .font(.system(.largeTitle, design: .serif, weight: .semibold))
            .accessibilityAddTraits(.isHeader)

            Text(day.formatted(.dateTime.day().month(.wide).year().locale(.dailyNoteVietnamese)))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var greeting: LocalizedStringKey {
        switch Calendar.current.component(.hour, from: Date()) {
        case ..<11: "Chào buổi sáng"
        case ..<18: "Chào buổi chiều"
        default: "Chào buổi tối"
        }
    }

    private var weekStrip: some View {
        let calendar = CalendarPrefs.calendar
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: weekStart) }
        let listedItems = items.filter(DayPlan.isListed)
        _ = routineLogs.count

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(day.formatted(.dateTime.month(.wide).locale(.dailyNoteVietnamese)).capitalized)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if !calendar.isDateInToday(day) {
                    Button("Về hôm nay") { select(Date()) }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.borderless)
                        .frame(minHeight: 44)
                }
                weekArrow(-7, title: "Tuần trước", symbol: "chevron.left")
                weekArrow(7, title: "Tuần sau", symbol: "chevron.right")
            }

            HStack(spacing: 2) {
                ForEach(days, id: \.self) { date in
                    let selected = calendar.isDate(date, inSameDayAs: day)
                    let today = calendar.isDateInToday(date)
                    let plan = DayPlan.make(day: date, routines: routines, items: listedItems)
                    weekDay(date, plan: plan, selected: selected, today: today)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Các ngày trong tuần")
        }
    }

    private func weekArrow(_ offset: Int, title: LocalizedStringKey, symbol: String) -> some View {
        Button {
            if let date = CalendarPrefs.calendar.date(byAdding: .day, value: offset, to: day) {
                select(date)
            }
        } label: {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }

    private func weekDay(_ date: Date, plan: DayPlan, selected: Bool, today: Bool) -> some View {
        Button { select(date) } label: {
            VStack(spacing: 5) {
                Text(date.formatted(.dateTime.weekday(.short).locale(.dailyNoteVietnamese)))
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(date.formatted(.dateTime.day()))
                    .font(.body.weight(selected || today ? .semibold : .regular).monospacedDigit())
                GeometryReader { track in
                    let ink = selected ? Color(.notebookSurface) : Color.accentColor
                    Capsule().fill(ink.opacity(0.23))
                        .overlay(alignment: .leading) {
                            Capsule().fill(ink).frame(width: track.size.width * plan.progress)
                        }
                }
                .frame(width: 16, height: 3)
                .opacity(plan.total == 0 ? 0 : 1)
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(selected ? Color(.notebookSurface) : (today ? Color.accentColor : Color.primary))
            .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(.dailyNoteVietnamese)))
        .accessibilityValue(plan.total > 0 ? Text("Đã xong \(plan.done) trên \(plan.total) việc") : Text("Chưa có việc"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func select(_ date: Date) {
        let calendar = CalendarPrefs.calendar
        withAnimation(reduceMotion ? nil : .snappy) {
            day = calendar.startOfDay(for: date)
            viewedOtherDay = !calendar.isDateInToday(date)
        }
    }

    private var tasks: some View {
        DayTasksCard(day: day)
            .notebookPanel()
    }

    private var agenda: some View {
        panel("Lịch trong ngày", symbol: "calendar") {
            if calendarModel.hasAccess {
                let events = calendarModel.events(on: day)
                if events.isEmpty {
                    Text("Không có sự kiện.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(events) { event in
                    Button {
                        if let ekEvent = CalendarStore.ekEvent(id: event.id) {
                            editingEvent = EventDraft(event: ekEvent)
                        }
                    } label: {
                        EventRow(event: event)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else {
                CalendarAccessCard(model: calendarModel, showsTitle: false)
            }
        } trailing: {
            if calendarModel.hasAccess {
                Button("Thêm sự kiện", systemImage: "plus") { editingEvent = EventDraft(day: day) }
                    .labelStyle(.iconOnly)
            }
        }
    }

    private var journal: some View {
        panel("Nhật ký", symbol: "book") {
            if let dailyNote {
                NoteEditorView(note: dailyNote, compact: true)
                    .id(dailyNote.id)
            }
        } trailing: {
            if let dailyNote {
                Button("Mở nhật ký", systemImage: "arrow.up.left.and.arrow.down.right") {
                    if dailyNote.modelContext == nil { context.insert(dailyNote) }
                    model.open(dailyNote)
                }
                .labelStyle(.iconOnly)
            }
        }
    }

    @ViewBuilder
    private var lockScreenNotes: some View {
        if !lockNotes.isEmpty {
            panel("Đang hiện trên Lock Screen", symbol: "lock.iphone") {
                ForEach(lockNotes) { note in
                    Button { model.open(note) } label: {
                        HStack(spacing: 10) {
                            if !note.emoji.isEmpty { Text(note.emoji) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(note.displayTitle).font(.body.weight(.medium))
                                if !note.preview.isEmpty {
                                    Text(note.preview).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } trailing: { EmptyView() }
        }
    }

    private func panel<Content: View, Trailing: View>(
        _ title: LocalizedStringKey, symbol: String,
        @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: symbol)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                trailing()
                    .buttonStyle(.borderless)
            }
            content()
        }
        .notebookPanel()
    }

    private func loadDaily() {
        if let existing = context.dailyNote(for: day, create: false) {
            dailyNote = existing
        } else {
            let note = Note()
            note.dailyDate = day
            note.emoji = "📅"
            dailyNote = note
        }
    }
}
