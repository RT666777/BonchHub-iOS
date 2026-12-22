import SwiftUI

struct SubjectDetailView: View {
    let subject: DiarySubject
    
    var body: some View {
        List {
            if subject.summary.average != nil {
                Section {
                    DiaryAverageCard(summary: subject.summary)
                }
            }

            ForEach(subject.cells.reversed()) { cell in
                HStack(spacing: 8) {
                    DiaryBadgeCellView(cell: cell, spacing: 5) { badge in
                        Text(badge.mark)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(badgeColor(for: badge.mark))
                    }

                    Text("-")
                        .foregroundColor(.secondary)

                    Text(formatDate(cell.date))
                        .font(.body)
                        .foregroundColor(.primary)

                    Spacer()
                }
                .padding(.vertical, 4)
            }
        }
        .winterListBackground()
        .listStyle(InsetGroupedListStyle())
        .navigationTitle(subject.name)
        .navigationBarTitleDisplayMode(.large)
    }
    
    private func badgeColor(for mark: String) -> Color {
        switch mark {
        case "5": return .green
        case "4": return .blue
        case "3": return .orange
        case "2": return .red
        case "Н", "н": return .gray
        default: return .primary
        }
    }
    
    private func formatDate(_ dateString: String) -> String {
        let inputFormatter = DateFormatter()
        inputFormatter.dateFormat = "yyyy-MM-dd"
        
        guard let date = inputFormatter.date(from: dateString) else {
            return dateString
        }
        
        let outputFormatter = DateFormatter()
        outputFormatter.locale = Locale(identifier: "ru_RU")
        outputFormatter.dateFormat = "d MMMM yyyy, EEEE"
        
        return outputFormatter.string(from: date)
    }
}
