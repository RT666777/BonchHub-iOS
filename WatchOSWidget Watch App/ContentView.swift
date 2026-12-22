import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "applewatch")
                .font(.largeTitle)
                .foregroundStyle(.tint)
            
            Text("СПбГУТ")
                .font(.headline)
            
            Text("Данные синхронизируются с iPhone автоматически")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
