# HolySteps handoff — 2026-12-20

See the Android repository handoff for the complete cross-platform status. iOS privacy cleanup and launch-notice changes are committed on `local-only` through `3f3a286`. iOS still requires a Mac/Xcode build, tests, signing, and a manual TestFlight upload. The existing App Store submission remains untouched.

## 21 December 2026 · 1.4.412 (1150)

[GitHub Xcode run 150](https://github.com/telecuregh/holysteps-ios/actions/runs/50741497499) archived and uploaded 224b25f. Apple reported the account connection error on iPad in 443. The old endpoint returned nil. The fix in 505fe1c reads the bundled Firebase settings. The signed archive checks from 519b2d0 verified the expected project, bundle identifier, API key presence and exclusion of Screen Time frameworks. The build separates basic account sync from optional private backups and excludes Choose 2 from new sales while keeping existing receipts valid.

The review login and account key passed live service checks. This does not establish that the installed app reaches Home or restores data. The regular simulator workflow removes the Firebase plist.

### TestFlight checks before resubmission

Use dedicated test devices with no irreplaceable local data. Run both paths on iPhone and iPad, including the reported iPad Air if available. Record OS, prior build, outcome and any error without credentials.

- [ ] iPhone upgrade from a prior installed build. Verify existing data, sign out, sign back in and reopen.
- [ ] iPad upgrade with the same checks.
- [ ] iPhone clean install. Complete age and legal prompts as an adult. Scroll below Faith and Wellness to “Have an account? Sign in”. Use the private review credentials. Confirm Home opens without QR pairing or repeated setup and stays open after relaunch.
- [ ] iPad clean install with the same checks.

Check restore separately with an account known to have a saved copy. Never replace existing user data with an empty profile. Confirm the 11 subscription items and group remain attached to the existing review submission.

TestFlight processed 1150 for Team. All 13 review items are Ready for Review with 1150 replacing 443. Final resubmission awaits the four device checks above.

## December 21 • Returning users go directly to Home

iOS 5b0a6e6 passed three simulator account tests (GitHub run 505). TestFlight run 152 uploaded 1.4.412 (1152). Apple finished processing and lists Team. The workflow rotated the oldest API-created development certificate. Android 0cc9590 (448) passed APK signature verification on Debug and 1,917 unit tests with one skipped. No new store submissions.

Before review, run the fresh install and upgrade checks on iPhone and iPad. Test live credentials on a second device with a known encrypted copy. Confirm direct Home with no setup flash, Duel invitation or backup sheet, correct restored data and persistence after relaunch. Repeat on Android before release. The simulator returning-profile test uses saved state and does not exercise production authentication or restore.

### Apple subscription pricing • December 21
Run 12 (https://github.com/telecuregh/holysteps-ios/actions/runs/50842918606) verified every target point in 175 storefronts per product after run 11 hit rate limits. US monthly/yearly USD for Faith, Cycle and Wellness 3/20.99, Fitness 3/22.99, Complete 10/66.99. Family yearly 119.99. Legacy products, Choose 2, Couple and availability unchanged. Seven server price tests passed. Check StoreKit display and checkout on device. Build 1152 uses StoreKit for purchases. The local fallback Cycle correction is in source for the next binary.

### Apple review resubmitted December 21
Samuel approved after testing login and prices. GitHub run 50851505464 attached 1.4.412 (1152) in place of 1150. Updated the private sign-in directions. Apple lists all 13 items as Waiting for Review, including 11 subscriptions and HolySteps Complete. Automatic release remains selected. Do not resubmit while queued. Separate iPad and full upgrade checks were not independently verified.

### Apple review • December 22
[Submission](https://appstoreconnect.apple.com/apps/6839025082/distribution/reviewsubmissions/details/e8074c91-1111-451c-9b8e-6c72acc8c177) rejected 1.4.412 (1152) under 2.1(b). Apple saw an error after Subscribe on iPhone 17 Pro Max and iPad Air 11-inch M3 running 27.3. No exact error text supplied. Paid Apps Agreement active. All 11 offered IDs match the Ready for Review subscriptions. Complete Monthly is available in all territories.

7ab5ce7 changes checkout presentation and handles partial product lists. [Xcode validation](https://github.com/telecuregh/holysteps-ios/actions/runs/51162574261) requested. No replacement submitted. Before resubmission verify the release in TestFlight on both devices. Test a fresh launch, interrupted network and retry, monthly and yearly prices, Apple sheet, cancellation, successful sandbox purchase, entitlement after restart and restore. Confirm a missing plan cannot start checkout and a repeat tap cannot launch a second payment. Keep the submitted subscriptions linked to the corrected build. Do not resubmit 1152.
