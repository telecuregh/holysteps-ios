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
        ["Galatians 6:9", "And let us not be weary in well doing: for in due season we shall reap, if we faint not.", "No nos cansemos, pues, de hacer bien; que á su tiempo segaremos, si no hubiéremos desmayado.", "Hope", "Good work matters before the harvest is visible.", "Repeat one small kindness without waiting for thanks.", "Renew my patience in doing good.", "Small acts of care matter."],
        ["Psalm 107:1", "O give thanks unto the Lord, for he is good: for his mercy endureth for ever.", "Alabad a Jehová, porque es bueno; porque para siempre es su misericordia.", "Gratitude", "The psalm begins with a reason for gratitude that lasts beyond today.", "Remember a kind moment you nearly overlooked.", "Lord, help me notice goodness in ordinary places.", "I have time to notice what is good."],
        ["1 Thessalonians 5:18", "In every thing give thanks: for this is the will of God in Christ Jesus concerning you.", "Dad gracias en todo; porque esta es la voluntad de Dios para con vosotros en Cristo Jesús.", "Gratitude", "Giving thanks even in trouble leaves room for honest sorrow.", "Name a person who made a difficult day easier and thank them.", "Thank you for the people who stay close.", "I can feel grateful and sad at the same time."],
        ["Philippians 4:4", "Rejoice in the Lord alway: and again I say, Rejoice.", "Gozaos en el Señor siempre: otra vez digo: Que os gocéis.", "Gratitude", "Paul repeats his invitation to joy because we often need reminding.", "Share a small delight with a friend today.", "Let joy find a place in my day.", "A little joy is worth noticing."],
        ["Psalm 139:14", "I will praise thee; for I am fearfully and wonderfully made: marvellous are thy works.", "Te alabaré; porque formidables, maravillosas son tus obras.", "Self-worth", "The writer sees the work of the Creator in the person looking back.", "Thank your body for one thing it did today.", "Teach me to see myself with care.", "I was made with care."],
        ["Luke 12:7", "But even the very hairs of your head are all numbered. Fear not therefore: ye are of more value than many sparrows.", "Pues aun los cabellos de vuestra cabeza están todos contados. No temáis pues: de más estima sois que muchos pajarillos.", "Self-worth", "Jesus uses the smallest details to describe how closely we are known.", "Replace one harsh thought about yourself with a kinder sentence.", "Help me remember my worth when I feel invisible.", "I matter even when nobody notices."],
        ["2 Corinthians 12:9", "My grace is sufficient for thee: for my strength is made perfect in weakness.", "Bástate mi gracia; porque mi potencia en la flaqueza se perfecciona.", "Self-worth", "Grace meets Paul in the very weakness he wanted removed.", "Let someone help with a task you usually carry alone.", "Meet me in the places where I feel inadequate.", "My limitations do not define my value."],
        ["Matthew 5:4", "Blessed are they that mourn: for they shall be comforted.", "Bienaventurados los que lloran: porque ellos recibirán consolación.", "Grief", "Jesus makes a place for mourners among those he calls blessed.", "Speak a name or a memory you miss, if you feel ready.", "Comfort me as I remember.", "My grief deserves time."],
        ["Psalm 34:18", "The Lord is nigh unto them that are of a broken heart; and saveth such as be of a contrite spirit.", "Cercano está Jehová a los quebrantados de corazón; y salvará a los contritos de espíritu.", "Grief", "The psalm places God close to a broken heart.", "Tell someone you trust how today really feels.", "Stay near through this difficult hour.", "I am allowed to be honest about loss."],
        ["Psalm 147:3", "He healeth the broken in heart, and bindeth up their wounds.", "Él sana a los quebrantados de corazón, y liga sus heridas.", "Grief", "The image of binding wounds speaks of patient, tender care.", "Make time for something gentle after a hard moment.", "Tend to the hurt I cannot explain.", "I can take healing at my own pace."],
        ["James 1:5", "If any of you lack wisdom, let him ask of God, that giveth to all men liberally, and upbraideth not; and it shall be given him.", "Y si alguno de vosotros tiene falta de sabiduría, demándela a Dios, el cual da a todos abundantemente, y no zahiere; y le será dada.", "Wisdom", "James encourages an honest request for wisdom.", "Write down the question you most need help answering.", "Give me wisdom to choose well.", "I can learn what I do not yet know."],
        ["Psalm 119:105", "Thy word is a lamp unto my feet, and a light unto my path.", "Lámpara es á mis pies tu palabra, y lumbrera á mi camino.", "Wisdom", "A lamp lights the ground close enough for the next step.", "Read a verse slowly and choose one word to carry today.", "Light the next part of my path.", "I can move forward without seeing the whole road."],
        ["Psalm 32:8", "I will instruct thee and teach thee in the way which thou shalt go: I will guide thee with mine eye.", "Te haré entender, y te enseñaré el camino en que debes andar: sobre ti fijaré mis ojos.", "Wisdom", "Guidance is personal here, like a teacher watching a learner.", "Listen carefully before giving advice today.", "Make me willing to learn from others.", "I can change my mind when I learn something new."],
        ["Psalm 4:8", "I will both lay me down in peace, and sleep: for thou, Lord, only makest me dwell in safety.", "En paz me acostaré, y asimismo dormiré; porque solo tú, Jehová, me harás estar confiado.", "Rest", "The psalmist can sleep even while some troubles remain unresolved.", "Set aside your list until morning.", "Keep me through the night.", "I can let this day end."],
        ["Psalm 55:22", "Cast thy burden upon the Lord, and he shall sustain thee: he shall never suffer the righteous to be moved.", "Echa sobre Jehová tu carga, y él te sustentará; no dejará para siempre caído al justo.", "Rest", "The invitation is to hand over the weight we carry.", "Write down one burden and close the page.", "Carry what feels too heavy today.", "I do not need to carry every burden alone."],
        ["1 Peter 5:7", "Casting all your care upon him; for he careth for you.", "Echando toda vuestra solicitud en él, porque él tiene cuidado de vosotros.", "Rest", "Peter connects letting go with the assurance of being cared for.", "Take a quiet breath and tell God one concern.", "Help me release what I cannot control.", "I can rest in the knowledge that I am cared for."],
        ["Isaiah 40:29", "He giveth power to the faint; and to them that have no might he increaseth strength.", "Él da esfuerzo al cansado, y multiplica las fuerzas al que no tiene ningunas.", "Strength", "Isaiah speaks directly to people who have run out of energy.", "Give yourself a pause before starting your next task.", "Restore my strength for today.", "I can ask for strength when I am tired."],
        ["2 Timothy 1:7", "For God hath not given us the spirit of fear; but of power, and of love, and of a sound mind.", "Porque no nos ha dado Dios el espíritu de temor, sino el de fortaleza, y de amor, y de templanza.", "Strength", "Paul joins courage to love and clear judgment.", "Choose a firm but kind response to a challenge.", "Give me courage tempered by love.", "I can be strong and gentle together."],
        ["2 Corinthians 4:16", "For which cause we faint not; but though our outward man perish, yet the inward man is renewed day by day.", "Por tanto, no desmayamos; antes aunque este nuestro hombre exterior se va desgastando, el interior empero se renueva de día en día.", "Strength", "Paul sees renewal happening in small daily increments.", "Return to a practice that helps you feel renewed.", "Renew me from within today.", "I can start afresh today."]
    ]
}

import SwiftUI

struct FaithArt: Codable, Equatable {
    static let topics = ["All","Peace","Trust","Hope","Courage","Gratitude","Self-worth","Grief","Wisdom","Rest","Strength","Favorites"]
    static let kinds = ["Verse","Prayer","Affirmation","Meaning","Devotion"]
    static let styles = ["Dusk","Forest","Ocean","Plum","Daylight","Glow"]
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
                if art.style == "Glow" {
                    RadialGradient(colors:[Color.yellow.opacity(0.35),.clear],center:UnitPoint(x:[0.2,0.5,0.8][slot],y:0.14),startRadius:0,endRadius:w*0.42)
                        .animation(.easeInOut(duration:1.2),value:slot)
                }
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
