import SwiftUI

struct LeadDayPicker: View {
    @Binding var selection: Set<Int>
    private let options = [14, 7, 3, 1, 0]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.self) { day in
                let isSelected = selection.contains(day)
                Button {
                    if isSelected {
                        if selection.count > 1 {
                            selection.remove(day)
                        }
                    } else {
                        selection.insert(day)
                    }
                } label: {
                    Text(day == 0 ? "Same day" : "\(day)d before")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .foregroundStyle(isSelected ? .white : .primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day == 0 ? "Same day" : "\(day) \(day == 1 ? "day" : "days") before")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .help(selection.count == 1 && isSelected ? "Keep at least one reminder day selected" : "Change reminder days")
            }
        }
    }
}
