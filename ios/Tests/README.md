# iPhone checks

From the repository root, run `python3 ios/Tests/preflight.py`. The portable checks use only the Python standard library. On a Mac with Xcode, the same command also runs the Swift tests and builds the app and both extensions without signing or installing them. It uses a temporary build directory.

- Use `--portable` to check the bundled caller list, directory metadata, project settings and the request and literal rules in [messages.json](messages.json). The Python check reads the Swift rule constants. It does not execute Swift, the learned message model, Apple link detection or Messages delivery.
- Use `--native` to require Xcode. This runs [main.swift](main.swift), including the shared messages and the full Swift filtering decision. It also checks extension identifiers and versions, privacy resources and the label list inside the unsigned build.
- Use `--bundle /path/to/Vigil.app` to inspect an existing local build instead. This compares the bundled records, directory list and privacy manifest against source and leaves the build unchanged.
- Run `python3 -B -m unittest discover -s ios/Tests -p 'test_*.py'` to exercise the archive checker with temporary test files, including invalid extension identifiers, version skew, mismatched assets and empty executables.

Each synthetic message records whether it contains a request and whether it should go to Junk. A request alone is insufficient. Include ordinary notices and examples where a genuine request follows protective wording. These cases catch regressions and cannot establish a population false positive rate.

Before distribution, verify the enabled extensions on an iPhone. Check unknown-sender SMS and MMS, Junk recovery, caller-label refresh and expiry, VoiceOver, large text, denied microphone access, cancellation during import, and the app switcher privacy cover. Use synthetic data. Keep the app and both extension versions together.

## Native iPhone UI

With Xcode 26, an installed iOS SDK and an installed iPhone simulator runtime for iOS 17 or later, run the following from the repository root.

~~~sh
python3 -B ios/Tests/preflight.py --native
python3 -B ios/Tests/native_ui.py --simulator --result "$PWD/VigilUI.xcresult"
~~~

The second command uses a newly created simulator, runs the shared Vigil scheme’s [VigilNativeChecks](NativeChecks.swift) target, then deletes that simulator. The runner checks the Xcode result for failures, skipped tests and missing cases. Omit `--result` for disposable results or choose a new local path each time. Keep bundles private because Xcode may capture screenshots and device identifiers. The iPhone checks workflow runs these checks without publishing results.

For a physical run, use only a dedicated, paired and unlocked test iPhone with Developer Mode enabled. The Mac must already have valid local signing and provisioning for a separate QA identifier ending in `.qa`, its `.Calls` and `.Messages` extensions and the UI test runner. With the test hardware UDID, development team and test identifier set in the local shell, run

~~~sh
python3 -B ios/Tests/native_ui.py --device "$IPHONE_UDID" --team "$APPLE_TEAM_ID" --bundle-id "$QA_BUNDLE_ID" --result "$PWD/VigilDevice.xcresult"
~~~

This installs or updates the QA app and test runner on that phone and leaves them installed. It does not request provisioning updates or submit a build. Use only synthetic data. The tests check receipt warnings and ordinary confirmations, hidden account digits and callback reset, session history after relaunch, and local email link warnings. They do not place calls, send messages, visit links or exercise live carrier delivery. Record the actual phone model, OS, installed build and which manual checks above were performed. Mark untested extension behavior as pending.
