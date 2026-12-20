"""Build the beta.17 SDK from source with display transport logging only."""
from pathlib import Path
import re
import shutil
import subprocess

root = Path(__file__).resolve().parent
work = root / ".build/diagnostic"
work.mkdir(parents=True, exist_ok=True)
checkout = root / ".build/iOS/SourcePackages/checkouts/enterprise_sdk"
revision = "bda880daaff0297fb340735598f877127b04cd5f"
if not checkout.is_dir():
    checkout = root / ".build/checkouts/enterprise_sdk"
if subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=checkout, text=True).strip() != revision:
    raise RuntimeError("Resolve SDK beta.17 in Xcode first.")
sdk = work / "EvenDevicesSDK"
# SwiftPM makes its checkout read-only. Extract a writable, pinned copy.
import tarfile, io
archive = subprocess.check_output(["git", "archive", revision + ":native/ios"], cwd=checkout)
with tarfile.open(fileobj=io.BytesIO(archive)) as files:
    files.extractall(sdk, filter="data")
source = sdk / "Sources/EvenDevicesSDK/EvenDevicesG2SDK.swift"
text = source.read_text()
changes = [
    ('if error == nil {\n            Self.evenHubATTLog.debug', 'print("[Page ATT] " + entry)\n        if error == nil {\n            Self.evenHubATTLog.debug'),
    ('let trace = endpoint.command?.service == .deviceSettings ||', '''let trace = endpoint.command?.service == .deviceSettings ||
                endpoint.command?.service == .evenHub ||
                (data.count >= 8 && data[data.startIndex + 6] == G2BusinessService.evenHub.rawValue) ||'''),
]
for old, new in changes:
    if text.count(old) != 1:
        raise RuntimeError("Unexpected SDK source")
    text = text.replace(old, new)
source.write_text("// HomieG2 diagnostic build: trace Even Hub write and response metadata.\n" + text)
project = work / "HomieG2.xcodeproj"
shutil.copytree(root / project.name, project, dirs_exist_ok=True, ignore=shutil.ignore_patterns("project.xcworkspace", "xcuserdata"))
app = work / "HomieG2"
if not app.exists():
    app.symlink_to(root / "HomieG2", target_is_directory=True)
pbx = project / "project.pbxproj"
text = pbx.read_text().replace("XCRemoteSwiftPackageReference", "XCLocalSwiftPackageReference")
text, count = re.subn(r'repositoryURL = .*?requirement = \{.*?\};', 'relativePath = EvenDevicesSDK;', text)
if count != 1:
    raise RuntimeError("Unexpected package reference")
pbx.write_text(text)
subprocess.run(["xcodebuild", "-project", str(project), "-scheme", "HomieG2", "-configuration", "Debug",
                "-destination", "generic/platform=iOS", "-derivedDataPath", str(work / "DerivedData"), "build"], check=True)
