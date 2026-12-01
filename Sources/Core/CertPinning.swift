import Foundation
import CryptoKit

/// Certificate pinning for holysteps.org: without this, a device with a rogue CA installed and trusted locally — an
/// enterprise MITM proxy, a malicious configuration profile, some parental-control or "security" software that
/// intercepts TLS — can present a certificate that passes normal system trust evaluation (it's signed by a CA the
/// device trusts) while silently rewriting responses in transit, app-config (CertPinning's main reason for being
/// wired up at all — see PlanOverrides.sync()) included. Pinning says "trust this connection only if the
/// certificate is one of these specific ones," independent of which CAs the device trusts.
///
/// IMPORTANT — this ships inert (pinnedCertSHA256.isEmpty == true) and fails OPEN until real values are filled in:
/// I generated and verified the app-config *signing* half of this security fix (Ed25519, see appConfigSign.ts /
/// PlanOverrides.swift) end-to-end myself, but pinning needs the real production certificate's hash, and every
/// network path available to me here (shell, WebFetch) is intercepted by Anthropic's own sandbox egress proxy — an
/// `openssl s_client -connect holysteps.org:443` from inside this environment returns a `sandbox-egress-gateway`
/// certificate, never the real one holysteps.org's actual visitors and the app's actual users see. Pinning against
/// that would be worse than not pinning at all: every real connection would fail closed and the app would lose
/// server connectivity for everyone. Filling in the real hash safely requires running this from OUTSIDE this
/// sandbox, on a machine with a normal, unintercepted network path to holysteps.org:
///
///   openssl s_client -connect holysteps.org:443 -servername holysteps.org </dev/null 2>/dev/null \
///     | openssl x509 -outform der | openssl dgst -sha256
///
/// Put the resulting hex digest (uppercase or lowercase, either works) into `pinnedCertSHA256` below. Pin the
/// leaf certificate for the tightest protection, but it rotates on every renewal (~90 days on Let's Encrypt) —
/// pin the intermediate CA's certificate instead (one step up the chain from `s_client`'s output) for something
/// that changes far less often, or list both the current and next leaf hash during a planned rotation so there's
/// no gap where every request fails. Whatever's pinned, keep at least one backup hash ready before the active
/// one's certificate expires, and test a build against it before shipping — a wrong value here breaks the app
/// for every single user, not just an attacker.
enum CertPinning {
    /// SHA-256 hex digests of acceptable DER-encoded certificates (leaf and/or intermediate — see above). Empty
    /// means "not configured yet": every check below passes through to ordinary system trust evaluation, so this
    /// has zero effect on real traffic until real hashes are added.
    static let pinnedCertSHA256: Set<String> = []

    /// A URLSession that pins holysteps.org connections to `pinnedCertSHA256` once it's non-empty, and otherwise
    /// behaves exactly like URLSession.shared. Use this instead of URLSession.shared for requests to holysteps.org
    /// that decide something security-sensitive from the response — app-config (what's free vs. paid) is the one
    /// this was built for.
    static let session: URLSession = URLSession(configuration: .ephemeral, delegate: PinningDelegate(), delegateQueue: nil)

    fileprivate final class PinningDelegate: NSObject, URLSessionDelegate {
        func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                         completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
                  let trust = challenge.protectionSpace.serverTrust else {
                completionHandler(.performDefaultHandling, nil)
                return
            }
            guard !pinnedCertSHA256.isEmpty else {
                // Not configured: standard system trust evaluation only, same as every other request in the app
                // today. Not a behavior change — see the doc comment above for why this starts this way.
                completionHandler(.performDefaultHandling, nil)
                return
            }
            let pinned = Set(pinnedCertSHA256.map { $0.lowercased() })
            let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []
            let matches = chain.contains { cert in
                let der = SecCertificateCopyData(cert) as Data
                let hash = SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
                return pinned.contains(hash)
            }
            if matches {
                completionHandler(.useCredential, URLCredential(trust: trust))
            } else {
                completionHandler(.cancelAuthenticationChallenge, nil)
            }
        }
    }
}
