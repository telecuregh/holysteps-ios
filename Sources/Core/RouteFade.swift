import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The share picture's faded route ends (WalkShare.swift WalkRouteLines), kept apart from SwiftUI so it is tested.
enum RouteFade {
    /// Splits a drawn piece into its solid middle and short stretches at each end, each with its own opacity (fully
    /// clear at the very end, solid where it meets the middle).
    static func split(_ l: [CGPoint], fadeShare: CGFloat, maxFade: CGFloat, steps: Int) -> (middle: [CGPoint], ends: [([CGPoint], Double)]) {
        guard l.count >= 2 else { return (l, []) }
        var cum: [CGFloat] = [0]
        for i in 1..<l.count {
            let dx = Double(l[i].x - l[i - 1].x), dy = Double(l[i].y - l[i - 1].y)
            cum.append(cum[i - 1] + CGFloat((dx * dx + dy * dy).squareRoot()))
        }
        let total = cum.last ?? 0
        guard total > 0, steps > 0 else { return (l, []) }
        let fade = min(total * fadeShare, maxFade, total / 3)
        /// The point [d] along the piece.
        func at(_ d: CGFloat) -> CGPoint {
            let d = min(max(d, 0), total)
            guard let i = cum.firstIndex(where: { $0 >= d }), i > 0 else { return l[0] }
            let span = cum[i] - cum[i - 1]
            let t = span > 0 ? (d - cum[i - 1]) / span : 0
            return CGPoint(x: l[i - 1].x + (l[i].x - l[i - 1].x) * t, y: l[i - 1].y + (l[i].y - l[i - 1].y) * t)
        }
        /// The points of the piece from [a] to [b] along it (both ends included).
        func run(_ a: CGFloat, _ b: CGFloat) -> [CGPoint] {
            var out = [at(a)]
            for i in cum.indices where cum[i] > a && cum[i] < b { out.append(l[i]) }
            out.append(at(b))
            return out
        }
        var ends: [([CGPoint], Double)] = []
        let step = fade / CGFloat(steps)
        for k in 0..<steps {
            let a = CGFloat(k) * step, b = CGFloat(k + 1) * step
            let alpha = Double(k + 1) / Double(steps + 1)
            ends.append((run(a, b), alpha))                       // the start, clear to solid
            ends.append((run(total - b, total - a), alpha))       // the finish, solid to clear
        }
        return (run(fade, total - fade), ends)
    }
}
