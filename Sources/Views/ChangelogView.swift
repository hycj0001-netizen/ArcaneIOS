import SwiftUI

/// 更新日志（对应 `Changelog`）。
struct ChangelogView: View {
    var body: some View {
        List {
            ForEach(Array(ChangelogStore.entries.enumerated()), id: \.offset) { _, entry in
                Section("\(entry.version) · \(entry.date)") {
                    ForEach(Array(entry.notes.enumerated()), id: \.offset) { _, note in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color.accentColor)
                                .font(.caption)
                            Text(note).font(.subheadline)
                        }
                    }
                }
            }
        }
        .navigationTitle("更新日志")
        .onAppear { ChangelogStore.seenVersion = "1.0.60beta107" }
    }
}
