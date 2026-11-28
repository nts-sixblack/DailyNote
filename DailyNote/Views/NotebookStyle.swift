import SwiftUI

extension View {
    func notebookPrimaryButton() -> some View {
        buttonStyle(.borderedProminent)
            .tint(Color(hex: "1B6E66"))
    }

    func notebookPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.notebookSurface), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct DailyNoteWordmark: View {
    var body: some View {
        HStack(spacing: 9) {
            Image(.brandMark)
                .resizable()
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            Text("DailyNote")
                .font(.headline)
        }
    }
}

extension Locale {
    static let dailyNoteVietnamese = Locale(identifier: "vi_VN")
}
