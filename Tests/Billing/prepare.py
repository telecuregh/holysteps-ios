"""Use only in a disposable checkout for local StoreKit simulator tests."""
import os, pathlib
assert os.environ.get("GITHUB_ACTIONS") == "true" and os.environ["GITHUB_REF_NAME"].endswith("-billing")
main = pathlib.Path("Sources/Core/HolyStepsApp.swift")
source = main.read_text()
assert source.count("@main") == 1
main.write_text(source.replace("@main", """
#if DEBUG && targetEnvironment(simulator)
@main struct StoreKitTestHost: App {
    var body: some Scene { WindowGroup { Color.clear } }
}
#else
#error("Only for the isolated simulator")
#endif
"""))
project = pathlib.Path("project.yml")
text = project.read_text()
assert text.count("sources: [Tests/Unit]") == 1
project.write_text(text.replace("sources: [Tests/Unit]", """sources:
      - path: Tests/Billing/LocalPlanTests.swift
      - path: Tests/Billing/QAPlans.storekit
        buildPhase: resources"""))
