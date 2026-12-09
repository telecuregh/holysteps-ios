import Foundation

/// A plain line for the day (no faith words), for the widgets in Wellness mode in place of the daily verse. English
/// and Spanish side by side, as DailyVerses keeps them; the lines are the app's own reflections (WellnessReflections).
struct DailyThought: Equatable {
    let text: String
    let es: String
}

enum DailyThoughts {
    static let all: [DailyThought] = [
        DailyThought(text: "A modest effort repeated daily outweighs a heroic one done rarely.",
                     es: "Un esfuerzo modesto repetido a diario pesa más que uno heroico que se hace rara vez."),
        DailyThought(text: "You can only take the next step. So take it.", es: "Solo puedes dar el siguiente paso. Así que dalo."),
        DailyThought(text: "Moving gently is still moving.", es: "Moverte con suavidad también es moverte."),
        DailyThought(text: "Rest is when your body does the building.", es: "Mientras descansas, tu cuerpo construye."),
        DailyThought(text: "Talk to yourself the way you'd talk to a friend.", es: "Háblate como le hablarías a un amigo."),
        DailyThought(text: "Good things grow slowly, and you're growing.", es: "Las cosas buenas crecen despacio, y tú estás creciendo."),
        DailyThought(text: "Every time you show up, you cast a vote for who you're becoming.",
                     es: "Cada vez que te presentas, votas por la persona en quien te estás convirtiendo."),
    ]

    /// The same line all day, a new one each day.
    static func forDay(_ date: Date = Date()) -> DailyThought {
        let day = Int(floor(date.timeIntervalSince1970 / 86_400))
        return all[((day % all.count) + all.count) % all.count]
    }
}
