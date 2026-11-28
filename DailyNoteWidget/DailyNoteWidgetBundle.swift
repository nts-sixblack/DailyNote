import AppIntents
import SwiftUI
import WidgetKit

@main
struct DailyNoteWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayTasksWidget()
        NoteWidget()
        ChecklistWidget()
        AgendaWidget()
        DateWidget()
        #if os(iOS)
        QuickNoteControl()
        QuickChecklistControl()
        RefreshLockScreenControl()
        #endif
    }
}

#if os(iOS)
/// Lock Screen / Control Center / Action button control that jumps straight into a new note.
struct QuickNoteControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "DailyNote.QuickNoteControl") {
            ControlWidgetButton(action: NewNoteIntent()) {
                Label("Ghi chú nhanh", systemImage: "square.and.pencil")
            }
        }
        .displayName("Ghi chú nhanh")
        .description("Mở DailyNote và bắt đầu viết ngay.")
    }
}

struct QuickChecklistControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "DailyNote.QuickChecklistControl") {
            ControlWidgetButton(action: NewNoteIntent(checklist: true)) {
                Label("Việc cần làm mới", systemImage: "checklist")
            }
        }
        .displayName("Việc cần làm mới")
        .description("Tạo danh sách việc cần làm mới.")
    }
}

/// Runs the wallpaper shortcut so the Lock Screen picks up tasks just ticked off or added.
struct RefreshLockScreenControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "DailyNote.RefreshLockScreenControl") {
            ControlWidgetButton(action: RefreshLockScreenIntent()) {
                Label("Cập nhật Lock Screen", systemImage: "arrow.triangle.2.circlepath")
            }
        }
        .displayName("Cập nhật Lock Screen")
        .description("Vẽ lại việc cần làm và lịch lên hình nền ngay.")
    }
}
#endif
