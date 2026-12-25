"""Regression checks for the sign-in path, including the no-copy case."""
from pathlib import Path
root = Path(__file__).resolve().parents[1] / "Sources"
account = (root / "Account/UsernameAccount.swift").read_text()
screen = (root / "Screens/AccountScreen.swift").read_text()
login = account.split("private static func afterSignedIn", 1)[1].split("private static func fetchWebVault", 1)[0]
assert "refreshAccount()" not in login and "AccountPass.refresh" not in login
assert login.index("guard let code") < login.index("remember(username:") < login.index("PhoneProfiles.read") < login.index("fetchWebVault")
assert login.index("migration.cancel()") < login.index("await migration.value") < login.index("deadline.cancel()")
assert "guard ServerAccount.shared.uid == uid" in login.split("await migration.value")[1].split("await Backup.apply")[0]
assert 'if let err, !err.hasPrefix("No backup found")' in login
assert "openingHome" not in screen and "defer { busy = false }" in screen
handle = screen.split("private func handle(", 1)[1]
assert handle.index("guard Account.status.signedIn") < handle.index("done(true)") < handle.index("await AccountPass.refresh")
print("Login routing, owner checks, migration timeout and spinner regression checks passed")
gate = (root / "Screens/AgeGateView.swift").read_text()
assert "if phase == .checkingStore { phase = .asking }" in gate
assert "switch effective" in gate
assert "guard let (data, resp) = try? await loginSession.data(for: request), !Task.isCancelled" in account
assert "guard attempt == id, !Task.isCancelled" in screen
signup = account.split("static func create(usernameInput:",1)[1].split("// MARK: Sign in",1)[0]
assert "await AccountStore.shared.refreshAccount()" not in signup
assert signup.index("remember(username:") < signup.index("Task { @MainActor") < signup.index("await Backup.backUpNow()")
assert login.count("Backup.apply(copy, signingIn: true)") == 2
aftercare = (root / "Core/RestoreAftercare.swift").read_text()
route = aftercare.split("static func didRestore",1)[1].split("static func launch",1)[0]
assert route.index("if signingIn") < route.index("return") < route.index("PlanClaim.shared.begin") < route.index("RestartCover.show()")
assert "await AccountStore.shared.refreshAccount()" in handle
print("Account login bypasses plan transfer and restart while refreshing current access")
