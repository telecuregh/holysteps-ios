import SwiftUI
import UserNotifications

// Android's BabySafetyGuide (BabyScreen.kt) and BabyFeedReminder (data/BabyFeedReminder.kt): safe sleep, when to call
// the doctor and feeding basics (AAP and CDC), free for every parent; and "Time for a feed?" a set time after the last
// feed started.

enum BabyGuide {
    static let safeSleep = [
        "Alone: your baby sleeps in their own space, with no pillows, blankets, bumpers or toys.",
        "Back: always on their back, for naps and at night, until their first birthday.",
        "Crib: a firm, flat mattress with a fitted sheet, in a crib, bassinet or play yard. Not a couch, armchair, swing or car seat.",
        "Share your room, not your bed, ideally for at least the first 6 months.",
        "Keep them from getting too warm: light layers or a wearable blanket that isn't weighted.",
        "Stop swaddling as soon as your baby shows signs of trying to roll over.",
        "No inclined sleepers or loungers, and no smoke or vaping around your baby. A pacifier at sleep time also lowers the risk of SIDS.",
        "White noise: keep it quiet and the speaker at least 2 metres (7 feet) from the crib.",
    ]
    static let callDoctor = [
        "A temperature of 100.4°F (38°C) or higher in a baby under 3 months: call the doctor right away, day or night. A rectal temperature is the most accurate at this age.",
        "From 3 to 6 months, a temperature of 101°F (38.3°C) or higher; from 6 months, 103°F (39.4°C) or higher; and under 2 years, any fever that lasts more than 24 hours (AAP).",
        "A seizure, or your baby won't wake up: call your local emergency number.",
        "Trouble breathing, blue or grey lips, or a pause in breathing: call emergency services.",
        "Very hard to wake, unusually floppy, or a weak, high-pitched cry.",
        "Fewer wet diapers than usual, a dry mouth, or no tears when crying (signs of dehydration).",
        "Green vomit, forceful vomiting after every feed, or blood in the stool.",
        "Yellow skin or eyes that spread or get deeper, especially in the first two weeks.",
        "Refusing to feed, or feeding much less than usual.",
        "You feel something is wrong. Trust that and call.",
    ]
    static let feeding = [
        "Newborns usually feed 8 to 12 times in 24 hours. Feed when you see early hunger cues: rooting, hands to mouth, lip smacking. Crying is a late cue.",
        "By about day 5, expect 6 or more wet diapers a day. Diapers are the best everyday sign your baby is getting enough.",
        "Solids usually start around 6 months, alongside milk, once your baby sits with support and shows interest.",
        "Prepare formula exactly as the label says. Never add extra water.",
        "Babies under 6 months don't need water; breast milk or formula is enough.",
        "No honey before the first birthday, not even a taste: it can cause infant botulism.",
        "Breastfed babies need vitamin D drops (400 IU a day) starting in the first days. Ask your baby's doctor.",
        "When solids start, offer common allergy foods like peanut (thinned peanut butter, never whole nuts) and egg early. If your baby has severe eczema or an egg allergy, ask the doctor first.",
    ]
}

/// "Remind me about the next feed": 2, 2½, 3 or 4 hours after each feed starts; logging a feed moves it.
enum BabyFeedReminder {
    static let choices = [0, 120, 150, 180, 240]
    static var minutes: Int {
        get { UserDefaults.standard.integer(forKey: "babyFeedReminderMin") }
        set { UserDefaults.standard.set(newValue, forKey: "babyFeedReminderMin") }
    }
    static func label(_ m: Int) -> String { m == 0 ? tr("Off") : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60)½ h" }

    /// Schedules (or clears) the reminder from the last feed of [baby].
    static func reschedule(_ entries: [BabyLog.Entry], baby: BabyLog.Baby?) {
        let c = UNUserNotificationCenter.current()
        c.removePendingNotificationRequests(withIdentifiers: ["baby-feed"])
        guard minutes > 0, let baby,
              let last = entries.filter({ $0.babyId == baby.id && ($0.kind == .br || $0.kind == .bo) }).map(\.start).max() else { return }
        let at = last.addingTimeInterval(Double(minutes) * 60)
        guard at > Date() else { return }
        let mins = minutes
        Notify.whenAuthorized {
        let n = UNMutableNotificationContent()
        n.title = tr("Time for a feed? 🍼")
        let name = baby.name.isEmpty ? tr("your baby") : baby.name
        n.body = tr("It's been \(BabyLog.minutes(Double(mins) * 60)) since \(name)'s last feed started.")
        n.sound = .default
        n.userInfo = ["route": "feature:Baby log"]
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
        c.add(UNNotificationRequest(identifier: "baby-feed", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        NotificationBudget.trimSoon()
        }
    }

    /// After a restore or at a start: from the current baby's last feed.
    @MainActor static func rearm() {
        let s = BabyStore.shared
        reschedule(s.data.entries, baby: s.baby)
    }
}

struct BabyFeedReminderCard: View {
    let baby: BabyLog.Baby
    @ObservedObject private var store = BabyStore.shared
    @State private var minutes = BabyFeedReminder.minutes
    private let sky = Color(hex: 0x38BDF8)
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            T("Remind me about the next feed").font(.hs(13, .semibold)).foregroundStyle(HS.text)
            HStack(spacing: 6) {
                ForEach(BabyFeedReminder.choices, id: \.self) { m in
                    let on = minutes == m
                    Button {
                        minutes = m; BabyFeedReminder.minutes = m
                        BabyFeedReminder.reschedule(store.data.entries, baby: baby)
                    } label: {
                        D(BabyFeedReminder.label(m)).font(.hs(12, .semibold)).foregroundStyle(on ? .white : HS.text)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 10).fill(on ? sky : HS.overlay(0.06)))
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if minutes > 0 {
                D(tr("A reminder \(minutes % 60 == 0 ? "\(minutes / 60) hours" : "\(minutes / 60)½ hours") after each feed starts. Logging a feed moves it."))
                    .font(.hs(11)).foregroundStyle(HS.textMuted)
            }
        }
        .onChange(of: store.data.entries.count) { _, _ in BabyFeedReminder.reschedule(store.data.entries, baby: baby) }
    }
}

/// Safe sleep, when to call the doctor, and feeding basics: free for everyone.
struct BabySafetyGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            T("Safe sleep").font(.hs(17, .bold)).foregroundStyle(HS.text)
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(BabyGuide.safeSleep, id: \.self) { D("✓ " + tr($0)).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 6) {
                T("🚨 Call the doctor").font(.hs(15, .bold)).foregroundStyle(HS.text)
                ForEach(BabyGuide.callDoctor, id: \.self) { D("! " + tr($0)).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                NavigationLink { TemperatureView() } label: {
                    T("🌡️ Log a temperature and see what it means ›").font(.hs(13, .semibold)).foregroundStyle(HS.readable(0xEF4444)).padding(.vertical, 4)
                }
                .buttonStyle(.plain).padding(.top, 4)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0xEF4444).opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(hex: 0xEF4444).opacity(0.4), lineWidth: 1))
            T("Feeding").font(.hs(17, .bold)).foregroundStyle(HS.text)
            GlassCard {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(BabyGuide.feeding, id: \.self) { D("• " + tr($0)).font(.hs(13)).foregroundStyle(HS.textSecondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 6) {
                T("💛 How are you doing?").font(.hs(15, .bold)).foregroundStyle(HS.text)
                T("Caring for a baby is hard. A two-minute check on your own mood, for mothers, fathers and partners.").font(.hs(13)).foregroundStyle(HS.textSecondary)
                NavigationLink { PostpartumView() } label: {
                    T("New parents check-in").font(.hs(13, .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 9).background(Capsule().fill(Color(hex: 0xF472B6)))
                }
                .buttonStyle(.plain)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18).fill(Color(hex: 0xF472B6).opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(hex: 0xF472B6).opacity(0.4), lineWidth: 1))
        }
    }
}
