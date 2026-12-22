import SwiftUI

struct DayButton: View {
    let date: Date
    let isSelected: Bool
    let hasExams: Bool
    let hasLessons: Bool
    let action: () -> Void
    
    private var selectedColor: Color { hasExams ? .purple : .blue }
    private var unselectedColor: Color {
        if !hasLessons {
            return Color.green.opacity(0.15)
        }
        return Color(.secondarySystemFill)
    }
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(Formatters.shortDayName.string(from: date).capitalized)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(
                        Capsule()
                            .fill(isSelected ? selectedColor : unselectedColor)
                            .shadow(color: isSelected ? selectedColor.opacity(0.4) : Color.clear, radius: 4, x: 0, y: 3)
                    )
                    .foregroundColor(isSelected ? .white : (hasExams ? .purple : hasLessons ? .primary : .secondary))
                    .overlay(
                        Capsule()
                            .stroke(hasExams && !isSelected ? Color.purple.opacity(0.5) : Color.primary.opacity(0.0), lineWidth: isSelected ? 0 : 2)
                    )
                
                Text(Formatters.dayMonth.string(from: date))
                    .font(.system(size: 10, weight: .regular))
                    .foregroundColor(isSelected || hasLessons || hasExams ? .secondary : .secondary.opacity(0.5))
            }
            .minimumScaleFactor(0.8)
            .lineLimit(1)
            .contentShape(Rectangle())
        }
        .buttonStyle(HapticScaleButtonStyle())
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isSelected)
    }
}

struct HapticScaleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, isPressed in
                if isPressed {
                    HapticManager.shared.impact(.light)
                }
            }
    }
}
