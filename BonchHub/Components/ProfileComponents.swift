import SwiftUI

struct TGIconBox: View {
    let icon: String
    let color: Color
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(color)
                .frame(width: 28, height: 28)
            
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
        }
    }
}

struct TGRow: View {
    let icon: String
    let color: Color
    let title: String
    
    var body: some View {
        HStack(spacing: 12) {
            TGIconBox(icon: icon, color: color)
            Text(title)
                .foregroundStyle(.primary)
        }
    }
}

struct TGToggleRow: View {
    let icon: String
    let color: Color
    let title: String
    @Binding var isOn: Bool
    
    var body: some View {
        HStack(spacing: 12) {
            TGIconBox(icon: icon, color: color)
            Toggle(title, isOn: $isOn)
        }
    }
}
