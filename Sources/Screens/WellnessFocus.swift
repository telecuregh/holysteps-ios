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
    private let options = ["My day","Energy","Sleep","Stress","Food","Connection","Checkups","Pelvic health","Hide"]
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
                Text(first.isEmpty ? tr("Your focus") : first + " · " + tr("Today")).font(.headline).lineLimit(1)
                Spacer()
                Menu {
                    ForEach(options, id: \.self) { choice in
                        Button(tr(choice)) {
                            selection = choice
                            UserDefaults.hs.set(choice, forKey: key + ".topic")
                        }
                    }
                } label: { Label(tr(selection == "Hide" ? "Show focus" : selection), systemImage: "chevron.down").font(.subheadline) }
            }
            if selection != "Hide" {
                if selection == "Pelvic health" { BladderLog(key: key + ".bladder").id(key) }
                T(done ? "You made time for yourself today." : low && selection == "My day" ? "You logged low energy. Choose one thing to take off your plate today." : ideas[index])
                HStack {
                    T("\(count) of 7 days · past week").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button(tr(done ? "Undo" : "Mark done")) {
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

private struct BladderLog: View {
    let key: String
    private let guide = wellnessIdeas["Pelvic guide"]!
    @State private var entries = [String]()
    @State private var limit = 5
    @State private var confirm = false
    private func save(_ list: [String]) {
        guard key.hasPrefix("personalWellness." + (AccountStore.shared.uid ?? "local") + ".") else { return }
        entries = Array(list.prefix(150))
        UserDefaults.hs.set(entries, forKey: key)
    }
    var body: some View {
        DisclosureGroup(tr(guide[0])) {
            VStack(alignment: .leading, spacing: 10) {
                T(guide[1]).font(.footnote)
                ForEach(2...6, id: \.self) { index in
                    Button("+ " + tr(guide[index])) {
                        save([Date.now.formatted(date: .abbreviated, time: .shortened) + " · " + guide[index]] + entries)
                    }.buttonStyle(.bordered)
                }
                ForEach(0..<min(limit, entries.count), id: \.self) { n in Text(entries[n]).font(.footnote) }
                if entries.count > limit { Button(tr("Show more")) { limit += 10 } }
                if !entries.isEmpty {
                    HStack {
                        Button(tr("Undo last")) { save(Array(entries.dropFirst())) }
                        Button(tr("Clear diary"), role: .destructive) { confirm = true }
                    }.buttonStyle(.borderless)
                    .confirmationDialog(tr("Clear all diary entries?"), isPresented: $confirm) {
                        Button(tr("Clear diary"), role: .destructive) { save([]) }
                    }
                }
                T(guide[7]).bold()
                T(guide[8])
                T(guide[9]).font(.caption)
            }
        }.onAppear { entries = UserDefaults.hs.stringArray(forKey: key) ?? [] }
    }
}
