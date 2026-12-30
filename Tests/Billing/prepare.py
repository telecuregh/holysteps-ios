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
# The test host and the test bundle need the same fixture. Use identifiers
# that exist only in this checkout, so a missing StoreKit session fails closed.
import json
fixture = pathlib.Path("Tests/Billing/QAPlans.storekit")
catalog = json.loads(fixture.read_text())
manager, = pathlib.Path("Sources").rglob("StoreKitManager.swift")
code = manager.read_text()
for row in catalog["subscriptionGroups"][0]["subscriptions"]:
    sku = row["productID"]
    assert '"' + sku + '"' in code
    row["productID"] = "qa.local." + sku
    code = code.replace('"' + sku + '"', '"' + row["productID"] + '"')
# Restrict the isolated session to its two simulated products. Otherwise the
# receipt refresh also queries legacy product IDs absent from this catalog.
all_ids = "static let allProductIds = Array(itemIdByProductId.keys).sorted()"
assert code.count(all_ids) == 1
code = code.replace(all_ids, 'static let allProductIds = itemIdByProductId.keys.filter { $0.hasPrefix("qa.local.") }.sorted()')
manager.write_text(code)
fixture.write_text(json.dumps(catalog, indent=2))
text = project.read_text()
assert text.count("      - path: Sources\n") == 1
project.write_text(text.replace("      - path: Sources\n", """      - path: Sources
      - path: Tests/Billing/QAPlans.storekit
        buildPhase: resources
"""))

# Scope the local catalog to this generated, disposable simulator scheme.
text = project.read_text().replace("com.holysteps.app", "qa.local.com.holysteps.app")
assert text.count("    test:\n") == 1
project.write_text(text.replace("    test:\n", """    run:
      config: Debug
      storeKitConfiguration: Tests/Billing/QAPlans.storekit
    test:
"""))
