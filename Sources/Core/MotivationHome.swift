import Foundation

/// The daily-motivation card on Home (the in-app twin of the widget's message): the same library, the same topic choice
/// and the same picker as the verse widget, so the card and the widget show the same message at the same time. Pure
/// (Foundation only), so it is unit tested on Linux too. Nothing here reads or sends anything.
enum MotivationHome {
    struct Card: Equatable {
        /// The local day the card is for (MotivationPicker.dayNumber), which is what "dismissed for today" remembers.
        let day: Int
        let id: String
        let text: String
        /// The source of a quotation, or else the topic's name.
        let footer: String
        let quoted: Bool
    }

    /// What the card should show now, or nil when the switch is off, there is nothing chosen, the day's card was closed,
    /// or the person is in Teen Mode (Teen Home has its own design). `chosenTopics` is the saved choice; topics that don't
    /// fit the mode (faith topics in Wellness mode) are dropped here, so Wellness mode never shows faith wording.
    static func card(library: MotivationLibrary?, on: Bool, chosenTopics: [String], faith: Bool, teen: Bool, lang: String,
                     date: Date, dismissedDay: Int?, calendar: Calendar = .current) -> Card? {
        guard on, !teen, let library else { return nil }
        let (slot, day) = MotivationPicker.slotNow(date, calendar: calendar)
        if dismissedDay == day { return nil }
        let topics = library.effectiveTopics(chosen: chosenTopics, faith: faith, teen: false)
        guard let m = MotivationPicker.pick(library, topics: topics, counter: MotivationPicker.slotIndex(slot, day: day)) else { return nil }
        let text = MotivationLibrary.text(m.text, lang)
        guard !text.isEmpty else { return nil }
        let ref = m.ref.flatMap { $0.isEmpty ? nil : $0 }
        let footer = ref.map { MotivationRef.shown($0, lang: lang) } ?? library.topic(m.topic).map { MotivationLibrary.text($0.label, lang) } ?? ""
        return Card(day: day, id: m.id, text: text, footer: footer, quoted: ref != nil)
    }
}
