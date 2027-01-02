"""Add a UI test target to a temporary copy. The archive project never changes."""
from pathlib import Path
from shutil import copytree, copyfile
import sys
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[2]
scratch = Path(sys.argv[1]).resolve()
if scratch.exists() or root in scratch.parents:
    raise SystemExit("Use a fresh directory outside the checkout")
copytree(root / "ios", scratch)
copyfile(Path(__file__).with_name("Screens.swift"), scratch / "Screens.swift")
project = scratch / "Vigil.xcodeproj"
pbx = project / "project.pbxproj"
s = pbx.read_text()
app = "A00000000000000000000005"
tests = "B00000000000000000000005"
for old, new in [
    (f"{app}, ); }};", f"{app}, {tests}, ); }};"),
    ("A00000000000000000000003, A00000000000000000000004,", "B00000000000000000000011, A00000000000000000000003, A00000000000000000000004,"),
    ("A00000000000000000000008, ); name = Products;", "B00000000000000000000008, A00000000000000000000008, ); name = Products;"),
]:
    if s.count(old) != 1:
        raise SystemExit("Update the test project for the current Vigil targets")
    s = s.replace(old, new)
extra = """
  B00000000000000000000005 = { isa = PBXNativeTarget; buildConfigurationList = B00000000000000000000007; buildPhases = (B00000000000000000000030, B00000000000000000000031, ); buildRules = (); dependencies = (B00000000000000000000010, ); name = Screens; productName = Screens; productReference = B00000000000000000000008; productType = "com.apple.product-type.bundle.ui-testing"; };
  B00000000000000000000007 = { isa = XCConfigurationList; buildConfigurations = (B00000000000000000000070, B00000000000000000000071, ); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };
  B00000000000000000000008 = { isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = Screens.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
  B00000000000000000000009 = { isa = PBXContainerItemProxy; containerPortal = A00000000000000000000001; proxyType = 1; remoteGlobalIDString = A00000000000000000000005; remoteInfo = Vigil; };
  B00000000000000000000010 = { isa = PBXTargetDependency; target = A00000000000000000000005; targetProxy = B00000000000000000000009; };
  B00000000000000000000011 = { isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Screens.swift; sourceTree = "<group>"; };
  B00000000000000000000012 = { isa = PBXBuildFile; fileRef = B00000000000000000000011; };
  B00000000000000000000030 = { isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (B00000000000000000000012, ); runOnlyForDeploymentPostprocessing = 0; };
  B00000000000000000000031 = { isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };
"""
for i, config in enumerate(("Debug", "Release")):
    extra += f'  B0000000000000000000007{i} = {{ isa = XCBuildConfiguration; buildSettings = {{ TEST_TARGET_NAME = Vigil; GENERATE_INFOPLIST_FILE = YES; PRODUCT_NAME = Screens; PRODUCT_BUNDLE_IDENTIFIER = "app.vigil.security.screenTests"; TARGETED_DEVICE_FAMILY = 1; SUPPORTED_PLATFORMS = iphonesimulator; SWIFT_VERSION = "5.0"; }}; name = {config}; }};\n'
if s.count("}; rootObject =") != 1:
    raise SystemExit("Unexpected project terminator")
pbx.write_text(s.replace("}; rootObject =", extra + "}; rootObject ="))

scheme = project / "xcshareddata/xcschemes/Vigil.xcscheme"
tree = ET.parse(scheme)
build = ET.SubElement(tree.find("BuildAction/BuildActionEntries"), "BuildActionEntry",
                      buildForTesting="YES", buildForRunning="NO", buildForProfiling="NO",
                      buildForArchiving="NO", buildForAnalyzing="NO")
test = ET.SubElement(tree.find("TestAction/Testables"), "TestableReference", skipped="NO")
for parent in (build, test):
    ET.SubElement(parent, "BuildableReference", BuildableIdentifier="primary",
                  BlueprintIdentifier=tests, BuildableName="Screens.xctest",
                  BlueprintName="Screens", ReferencedContainer="container:Vigil.xcodeproj")
tree.write(scheme, encoding="UTF-8", xml_declaration=True)
