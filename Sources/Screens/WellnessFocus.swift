import SwiftUI

struct WellnessFocus: View {
    let name: String
    let stage: String
    let low: Bool
    @ObservedObject private var account = AccountStore.shared
    private var key: String { "personalWellness." + (account.uid ?? "local") + "." + stage }
    var body: some View {
        if !TeenProfile.isTeen {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                DailyFocus(name: name, stage: stage, low: low, key: key, now: context.date)
                    .id(key + AppStore.dayKey(context.date))
            }
        }
    }
}

private struct DailyFocus: View {
    let name: String
    let stage: String
    let low: Bool
    let key: String
    let now: Date
    @State private var selection = "My day"
    @State private var dates = Set<String>()
    private let options = ["My day","Energy","Sleep","Stress","Food","Connection","Checkups","Hide"]
    var body: some View {
        let days = (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: now) }.map { AppStore.dayKey($0) }
        let today = AppStore.dayKey(now)
        let done = dates.contains(today)
        let count = days.filter { dates.contains($0) }.count
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        let topic = selection == "My day" ? stage : selection
        let ideas = wellnessIdeas[topic] ?? wellnessIdeas["Energy"]!
        let index = (Calendar.current.ordinality(of: .day, in: .era, for: now) ?? 0) % ideas.count
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(first.isEmpty ? "Your focus" : first + " · Today").font(.headline).lineLimit(1)
                Spacer()
                Menu {
                    ForEach(options, id: \.self) { choice in
                        Button(choice) {
                            selection = choice
                            UserDefaults.hs.set(choice, forKey: key + ".topic")
                        }
                    }
                } label: { Label(selection == "Hide" ? "Show focus" : selection, systemImage: "chevron.down").font(.subheadline) }
            }
            if selection != "Hide" {
                Text(done ? "You made time for yourself today." : low && selection == "My day" ? "You logged low energy. Choose one thing to take off your plate today." : ideas[index])
                HStack {
                    Text("\(count) of 7 days · past week").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button(done ? "Undo" : "Mark done") {
                        if done { dates.remove(today) } else { dates.insert(today) }
                        UserDefaults.hs.set(Array(dates), forKey: key + ".days")
                    }.buttonStyle(.bordered)
                }
            }
        }
        .padding(14).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18)).padding(.horizontal,20).padding(.top,10)
        .onAppear {
            let saved = UserDefaults.hs.string(forKey: key + ".topic") ?? ""
            selection = options.contains(saved) ? saved : "My day"
            dates = Set(UserDefaults.hs.stringArray(forKey: key + ".days") ?? []).intersection(days)
        }
    }
}
