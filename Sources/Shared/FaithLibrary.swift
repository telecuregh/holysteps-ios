import Foundation

enum FaithLibrary {
    static let cards = [
        ["Psalm 46:10", "Be still, and know that I am God.", "Estad quietos, y conoced que yo soy Dios.", "Peace", "Stillness makes room for trust.", "Put the phone down for one quiet minute.", "God, quiet the noise in me.", "I can pause before I respond."],
        ["Proverbs 3:5", "Trust in the LORD with all thine heart; and lean not unto thine own understanding.", "Fíate de Jehová de todo tu corazón, y no estribes en tu prudencia.", "Trust", "Trust leaves room for what we cannot see.", "Name a decision and ask someone wise for counsel.", "Guide me beyond my own understanding.", "I can ask for help."],
        ["Isaiah 41:10", "Fear thou not; for I am with thee: be not dismayed; for I am thy God.", "No temas, que yo soy contigo; no desmayes, que yo soy tu Dios que te esfuerzo.", "Courage", "Courage grows from the promise of company.", "Start one conversation you have been avoiding.", "Stay near as I face what scares me.", "I can face this with God beside me."],
        ["Philippians 4:13", "I can do all things through Christ which strengtheneth me.", "Todo lo puedo en Cristo que me fortalece.", "Courage", "Paul found strength in plenty and in need.", "Choose one small task and give it ten minutes.", "Give me strength for what today requires.", "I have strength for the next step."],
        ["Psalm 23:1", "The LORD is my shepherd; I shall not want.", "Jehová es mi pastor; nada me faltará.", "Trust", "The shepherd knows what the flock needs.", "Write down one need that was met today.", "Shepherd, help me recognize your care.", "I can be grateful for enough."],
        ["Joshua 1:9", "Be strong and of a good courage; be not afraid, neither be thou dismayed.", "Mira que te mando que te esfuerces y seas valiente: no temas ni desmayes.", "Courage", "Joshua faced change with a promise of presence.", "Take the first step toward something unfamiliar.", "Walk with me into unfamiliar places.", "I can begin even while I feel unsure."],
        ["Matthew 11:28", "Come unto me, all ye that labour and are heavy laden, and I will give you rest.", "Venid á mí todos los que estáis trabajados y cargados, que yo os haré descansar.", "Peace", "Jesus welcomes tired people without asking them to earn rest.", "Set one burden aside until tomorrow.", "Jesus, help me receive rest.", "I am allowed to rest."],
        ["Romans 8:28", "And we know that all things work together for good to them that love God.", "Y sabemos que á los que á Dios aman, todas las cosas les ayudan á bien.", "Hope", "A painful chapter does not tell the whole story.", "Offer practical help to someone having a hard day.", "Help me hold on when I cannot see the good.", "My story is still unfolding."],
        ["Psalm 121:1-2", "I will lift up mine eyes unto the hills, from whence cometh my help. My help cometh from the LORD.", "Alzaré mis ojos á los montes, de donde vendrá mi socorro. Mi socorro viene de Jehová.", "Trust", "The hills turn the writer’s gaze toward the source of help.", "Look up from your work and name a worry.", "Lord, meet me where I need help.", "I can look beyond this moment."],
        ["Jeremiah 29:11", "For I know the thoughts that I think toward you, saith the LORD, thoughts of peace, and not of evil.", "Porque yo sé los pensamientos que tengo acerca de vosotros, dice Jehová, pensamientos de paz, y no de mal.", "Hope", "This promise came to people waiting far from home.", "Choose a small act that invests in tomorrow.", "Keep hope alive through the waiting.", "I can make plans with patience."],
        ["John 14:27", "Peace I leave with you, my peace I give unto you.", "La paz os dejo, mi paz os doy.", "Peace", "Peace is a gift Jesus offers in uncertain times.", "Leave a moment of quiet between activities.", "Let your peace shape my words today.", "I can bring calm to my next conversation."],
        ["Galatians 6:9", "And let us not be weary in well doing: for in due season we shall reap, if we faint not.", "No nos cansemos, pues, de hacer bien; que á su tiempo segaremos, si no hubiéremos desmayado.", "Hope", "Good work matters before the harvest is visible.", "Repeat one small kindness without waiting for thanks.", "Renew my patience in doing good.", "Small acts of care matter."]
    ]
}

import SwiftUI

struct FaithArt: Codable, Equatable {
    static let topics = ["All","Peace","Trust","Hope","Courage","Favorites"]
    static let kinds = ["Verse","Prayer","Affirmation","Meaning","Devotion"]
    static let styles = ["Dusk","Forest","Ocean","Plum","Daylight"]
    var topic = "All", kind = "Verse", style = "Dusk"
    var photo: Data?
    var saved = Set<String>(), times = Set<Int>()
    var active = false, often = true
    var until: Double = 0
    var pool: [[String]] {
        FaithLibrary.cards.filter { topic == "All" || $0[3] == topic || (topic == "Favorites" && saved.contains($0[0])) }
    }
    func current(day: Int, slot: Int) -> [String] {
        let options = pool.isEmpty ? FaithLibrary.cards : pool
        let n = (often ? day * 3 + slot : day) % options.count
        return options[(n + options.count) % options.count]
    }
    func message(_ card: [String], spanish: Bool) -> String {
        switch kind {
        case "Prayer": return card[6]
        case "Meaning": return card[4]
        case "Devotion": return card[5]
        case "Affirmation": return card[7]
        default: return card[spanish ? 2 : 1]
        }
    }
    static var widget: FaithArt? {
        guard let data = SharedState.values()["w.art"] as? Data else { return nil }
        return try? PropertyListDecoder().decode(Self.self, from: data)
    }
}

struct FaithBackdrop: View {
    let art: FaithArt
    let slot: Int
    var colors: [Color] {
        switch art.style == "Daylight" ? FaithArt.styles[slot] : art.style {
        case "Forest": return [Color(red:0.15,green:0.40,blue:0.34), Color(red:0.06,green:0.16,blue:0.16)]
        case "Ocean": return [Color(red:0.09,green:0.28,blue:0.41), Color(red:0.02,green:0.13,blue:0.22)]
        case "Plum": return [Color(red:0.46,green:0.22,blue:0.46), Color(red:0.14,green:0.09,blue:0.19)]
        default: return [Color(red:0.60,green:0.32,blue:0.24), Color(red:0.15,green:0.10,blue:0.21)]
        }
    }
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            if let data = art.photo, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill().frame(width:w,height:h).clipped().overlay(Color.black.opacity(0.58))
            } else {
                LinearGradient(colors: colors, startPoint:.topLeading,endPoint:.bottom)
                Circle().fill(.yellow.opacity(0.23)).frame(width:h*0.18,height:h*0.18).position(x:w*0.8,y:h*0.14)
                Path { p in
                    p.move(to: CGPoint(x:0,y:h))
                    p.addLine(to: CGPoint(x:w*0.32,y:h*0.76))
                    p.addLine(to: CGPoint(x:w*0.67,y:h*0.9))
                    p.addLine(to: CGPoint(x:w,y:h*0.7))
                    p.addLine(to: CGPoint(x:w,y:h))
                    p.closeSubpath()
                }.fill(.black.opacity(0.18))
            }
        }
    }
}

struct FaithLettering: View {
    let kind: String, message: String, reference: String
    var body: some View {
        VStack(spacing: 6) {
            Text(kind.uppercased()).tracking(2).font(.caption2.bold()).foregroundStyle(.yellow)
            Text(message).font(.system(size:26,design:.serif)).foregroundStyle(.white)
                .minimumScaleFactor(0.38).multilineTextAlignment(.center).frame(maxHeight:.infinity)
            Text(reference).font(.caption.bold()).foregroundStyle(.white)
        }.padding(14).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
