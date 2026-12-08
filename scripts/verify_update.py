"""Check the signed release feed and its exact DMG before publication."""

import plistlib
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

tools = Path(__file__).resolve().parents[1] / ".build/artifacts/sparkle/Sparkle/bin"
account = ["--account", "io.github.excoriate.Memento"]
releases = "https://github.com/Excoriate/memento/releases"
sparkle = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"

info = plistlib.loads(Path(sys.argv[1]).read_bytes())
assets = Path(sys.argv[2]).resolve()
feed = assets / "appcast.xml"
image = assets / "Memento.dmg"
public_key = subprocess.check_output([tools / "generate_keys", *account, "-p"], text=True).strip()
if not public_key or public_key != info["SUPublicEDKey"]:
    sys.exit("The release key does not match the app's public key.")
if info["SUFeedURL"] != f"{releases}/latest/download/appcast.xml":
    sys.exit("The app points to the wrong update feed.")
if info["SURequireSignedFeed"] is not True or info["SUVerifyUpdateBeforeExtraction"] is not True:
    sys.exit("The app must verify both the feed and the download before extraction.")

expiry = info["SUSignedFeedFailureExpirationInterval"]
if type(expiry) not in (int, float) or expiry != 0:
    sys.exit("Signed feed enforcement must remain enabled after repeated failures.")

verify = [tools / "sign_update", *account, "--verify"]
subprocess.run([*verify, feed], check=True)
item, = ET.parse(feed).findall("./channel/item")
version = info["CFBundleShortVersionString"]
for field, expected in {
    "version": info["CFBundleVersion"],
    "shortVersionString": version,
    "minimumSystemVersion": info["LSMinimumSystemVersion"],
}.items():
    if item.findtext(sparkle + field) != expected:
        sys.exit(f"Feed {field} does not match the app.")
enclosure, = item.findall("enclosure")
if enclosure.get("url") != f"{releases}/download/v{version}/{image.name}":
    sys.exit("The feed must reference the versioned release image.")
if enclosure.get("length") != str(image.stat().st_size):
    sys.exit("The feed's download size does not match the image.")
subprocess.run([*verify, image, enclosure.attrib[sparkle + "edSignature"]], check=True)
