import SwiftUI
import AuthenticationServices
import PhotosUI
import Combine

struct ProfileHeaderView: View {
    let name: String
    let description: String
    
    var body: some View {
        HStack {
            Image(systemName: "person.circle.fill")
                .font(.system(size: 50))
                .foregroundColor(.blue)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.headline)
                    .lineLimit(1)
                
                Text(description.isEmpty ? "Нет описания" : description)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }
}

struct AboutAppView: View {
    
    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    Image(systemName: "graduationcap.fill")
                        .font(.system(size: 64))
                        .foregroundColor(.blue)
                        .padding(.vertical, 10)
                    
                    Text("Bonch Hub")
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    Text("Версия \(appVersion)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            
            Section(header: Text("О разработчике")) {
                Link(destination: URL(string: "https://github.com/RT666777/BonchHub-iOS")!) {
                    HStack {
                        Text("GitHub")
                        Spacer()
                        Image(systemName: "globe")
                            .foregroundColor(.gray)
                    }
                }
            }

            Section {
                Text("© 2026 Bonch Hub. Все права защищены.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("О приложении")
        .navigationBarTitleDisplayMode(.inline)
    }
}
