"""Package a universal Easy Currency build and stage a signed Sparkle feed."""
import argparse
import plistlib
import subprocess
import re
import tempfile
import xml.etree.ElementTree as ET
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path

namespace = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", namespace)
release = "https://github.com/w8y56f/easy-currency/releases"
tools = Path("build/SourcePackages/artifacts/sparkle/Sparkle/bin")
account = "easy-currency-release"


def run(tool, *args):
    return subprocess.check_output([tool, *args], text=True).strip()


def sign(*args):
    return run(tools / "sign_update", "--account", account, *args)


def prepare_channel(channel, version, build, replace):
    items = channel.findall("item")
    matching = [item for item in items if item.findtext(f"{{{namespace}}}shortVersionString") == version]
    if matching and not replace:
        raise ValueError("Version already published. Confirm replacement or choose a new version.")
    if any(int(item.findtext(f"{{{namespace}}}version")) >= build for item in items):
        raise ValueError("Increment CURRENT_PROJECT_VERSION before releasing.")
    for item in matching:
        channel.remove(item)


def validate_notes(notes):
    sections = re.split(r"^## (简体中文|English)[ \t]*$", notes, flags=re.MULTILINE)
    if len(sections) != 5 or sections[0].strip() or sections[1::2] != ["简体中文", "English"]:
        raise ValueError("Expected ## 简体中文 followed by ## English.")
    for body, pattern in zip(sections[2::2], (r"[\u4e00-\u9fff]", r"[a-zA-Z]{2,}")):
        prose = re.sub(r"^\s*#+.*$", "", body, flags=re.MULTILINE)
        if not re.search(pattern, prose):
            raise ValueError("Both release sections require body text.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("notes", type=Path)
    parser.add_argument("--replace-version", action="store_true",
                        help="Replace a confirmed same-version entry with a higher build.")
    parser.add_argument("--app", type=Path, default=Path("build/Build/Products/Release/Easy Currency.app"))
    parser.add_argument("--output", type=Path, default=Path("build/release"))
    args = parser.parse_args()
    info = plistlib.loads((args.app / "Contents/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    if not re.fullmatch(r"[0-9]+[.][0-9]+[.][0-9]+", version):
        parser.error("Expected a numeric major.minor.patch version.")
    build = int(info["CFBundleVersion"])
    notes = args.notes.read_text().strip()
    if not notes or info["CFBundleIdentifier"] != "com.stone.easycurrency":
        parser.error("Expected release notes and an Easy Currency application.")
    if run(tools / "generate_keys", "--account", account, "-p") != info["SUPublicEDKey"]:
        parser.error("Signing key does not match the app.")
    run("codesign", "--verify", "--deep", "--strict", args.app)
    run("lipo", args.app / "Contents/MacOS/Easy Currency", "-verify_arch", "arm64", "x86_64")
    sign("--verify", "appcast.xml")
    feed = ET.parse("appcast.xml")
    channel = feed.find("channel")
    try:
        validate_notes(notes)
        prepare_channel(channel, version, build, args.replace_version)
    except ValueError as error:
        parser.error(str(error))
    args.output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=args.output) as folder:
        staging = Path(folder) / "volume"
        staging.mkdir()
        run("ditto", args.app, staging / "Easy Currency.app")
        (staging / "Applications").symlink_to("/Applications")
        archive = Path(folder) / f"easy-currency-{version}-universal.dmg"
        run("hdiutil", "create", "-volname", "Easy Currency", "-srcfolder", staging,
            "-format", "UDZO", archive)
        run("hdiutil", "verify", archive)
        signature = sign("-p", archive)
        sign("--verify", archive, signature)
        item = ET.Element("item")
        channel.insert(next((i for i, child in enumerate(channel) if child.tag == "item"), len(channel)), item)
        ET.SubElement(item, "title").text = f"Easy Currency {version}"
        ET.SubElement(item, "link").text = f"{release}/tag/v{version}"
        ET.SubElement(item, "pubDate").text = format_datetime(datetime.now(timezone.utc))
        ET.SubElement(item, "description", {f"{{{namespace}}}format": "plain-text"}).text = notes
        for name, value in [("version", str(build)), ("shortVersionString", version),
                            ("minimumSystemVersion", info["LSMinimumSystemVersion"])]:
            ET.SubElement(item, f"{{{namespace}}}{name}").text = value
        ET.SubElement(item, "enclosure", {
            "url": f"{release}/download/v{version}/{archive.name}",
            "length": str(archive.stat().st_size),
            "type": "application/octet-stream",
            f"{{{namespace}}}edSignature": signature,
        })
        ET.indent(feed)
        output = Path(folder) / "appcast.xml"
        feed.write(output, encoding="utf-8", xml_declaration=True)
        sign(output)
        sign("--verify", output)
        archive.replace(args.output / archive.name)
        output.replace(args.output / output.name)


if __name__ == "__main__":
    main()
