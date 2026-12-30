import Foundation

/// The only payload is one byte for the adult's chosen tab. The account ID
/// binds it to that sign-in. No health records go into this preference.
enum WellnessPreference {
    static func encode(uid: String, code: String, gender: String) -> String? {
        let byte: UInt8
        switch gender {
        case "male": byte = 1
        case "female": byte = 2
        default: return nil
        }
        return Backup.seal(Backup.keys(code).key, Data([byte]), context: "holysteps-wellness-v1:" + uid)?.base64EncodedString()
    }

    static func decode(uid: String, code: String, box: String) -> String? {
        guard box.utf8.count == 44, let bytes = Data(base64Encoded: box), bytes.count == 33,
              let clear = Backup.open(Backup.keys(code).key, bytes, context: "holysteps-wellness-v1:" + uid),
              clear.count == 1 else { return nil }
        switch clear.first {
        case 1: return "male"
        case 2: return "female"
        default: return nil
        }
    }
}
