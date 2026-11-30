"""Build a device IPA with App Group entitlements ready for developer re-signing."""

import plistlib
import re
import shutil
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory


GROUP_ENTITLEMENT = "com.apple.security.application-groups"
REPO = Path(__file__).resolve().parents[1]


def read_plist(path):
    with path.open("rb") as stream:
        return plistlib.load(stream)


def sign_template(bundle, source_entitlements, destination, group):
    entitlements = read_plist(REPO / source_entitlements)
    if entitlements.get(GROUP_ENTITLEMENT) != ["$(COUNTDOWN_APP_GROUP)"]:
        raise ValueError(f"{source_entitlements} must use the project App Group setting")
    entitlements[GROUP_ENTITLEMENT] = [group]
    destination.write_bytes(plistlib.dumps(entitlements))

    subprocess.run([
        "codesign", "--force", "--sign", "-", "--generate-entitlement-der",
        "--entitlements", str(destination), str(bundle),
    ], check=True)
    signed_entitlements = subprocess.check_output([
        "codesign", "--display", "--entitlements", "-", "--xml", str(bundle),
    ])
    if plistlib.loads(signed_entitlements).get(GROUP_ENTITLEMENT) != [group]:
        raise ValueError(f"{bundle.name} signature is missing the configured App Group")


def package(app_source, output):
    with TemporaryDirectory(prefix="countdown-ipa-") as directory:
        stage = Path(directory)
        payload = stage / "Payload"
        payload.mkdir()
        app = payload / "Countdown.app"
        subprocess.run(["ditto", str(app_source), str(app)], check=True)
        widget = app / "PlugIns" / "CountdownWidgets.appex"
        app_info = read_plist(app / "Info.plist")
        widget_info = read_plist(widget / "Info.plist")
        if app_info["CFBundleVersion"] != widget_info["CFBundleVersion"]:
            raise ValueError("The app and widget must use the same build number")
        group = app_info["CountdownAppGroup"]
        if not re.fullmatch(r"group\.[A-Za-z0-9.-]+", group) or group != widget_info["CountdownAppGroup"]:
            raise ValueError("The app and widget must use the same valid App Group")
        if any((bundle / "embedded.mobileprovision").exists() for bundle in (app, widget)):
            raise ValueError("Expected an unsigned input archive without provisioning profiles")

        sign_template(widget, "CountdownWidgets/CountdownWidgets.entitlements",
                      stage / "widget.entitlements", group)
        sign_template(app, "Countdown/Countdown.entitlements", stage / "app.entitlements", group)
        subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)

        ipa = stage / "Countdown.ipa"
        subprocess.run(["ditto", "-c", "-k", "--keepParent", str(payload), str(ipa)], check=True)
        output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ipa, output)
        print(f"Verified {group} in both signatures. IPA ready for developer re-signing: {output}")


if __name__ == "__main__":
    package(Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve())
