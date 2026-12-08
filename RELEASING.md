# Release Memento for macOS

Use a clean checkout of the commit you intend to tag. Set the marketing version and increment the build number in `Resources/Info.plist` before the final CI run. Wait for **Build and test** to pass on that commit. Record its SHA, the macOS and Xcode versions, and `swift --version` with the release record. Use Xcode with Swift 6. Memento targets macOS 14 or later on Apple silicon and Intel.

## Build the public disk image

Run this from the repository root on a Mac. No Apple account or certificate is needed. Run one test suite at a time in each login session because the shortcut tests register system-wide keys.

```sh
bash scripts/release.sh --adhoc
```

The script runs the tests, builds both architectures, applies an ad hoc signature and creates a compressed read-only image. It mounts the image, checks the Applications link and Finder layout file, compares the bundled files with the originals and verifies the signature and both architectures. Use only the `assets/` directory printed after success.

The ad hoc signature provides no verified publisher identity or Apple notarization. State that in the release notes and link to the [first-open instructions](README.md#install). Managed Macs may prevent installation.

## Publish and test the download

1. Prepare a draft GitHub Release for `v<marketing-version>` at the tested SHA. Attach **Memento.dmg** and **Memento.dmg.sha256** from the same run. Keep these names stable for download links. Record the SHA-256 digest in the release notes. Disk image metadata can vary between builds. Keep this exact image through publication.
2. From the repository, use authenticated GitHub CLI access to download the draft to an empty directory. For example, run `gh release download v0.1.0 --pattern 'Memento.dmg*' --dir draft`. Inside that directory run `shasum -a 256 -c Memento.dmg.sha256`. Compare the digest with the original release record too. Stop on any mismatch.
3. On the available Mac, mount the downloaded image, copy Memento to a fresh install location, eject the image and launch that copy. Confirm the running path so an older installation cannot pass this check. Save a JavaScript snippet, check highlighting, search and copy it, then reopen the app and check persistence. For upgrades, check existing snippets survive replacement.
4. Publish the tested draft. Download both public assets without credentials via the release links into another empty directory. Repeat the digest and installation checks. Report the exact OS, architecture and scenarios tested, including any gaps for fresh Macs, managed devices and browser quarantine.
5. For additional first-launch coverage, download in a browser on a clean Mac, drag Memento to Applications in Finder and leave quarantine intact. Follow the [installation guide](README.md#install) if macOS asks for approval. A command-line download may omit quarantine and cannot establish this experience.

If a regression reaches users, restore the previous verified release as latest when available, warn affected users and ship a new version. Keep published files immutable.

## Exercise the installed build

Use disposable data. Keep a record of the OS, processor, build, results and any skipped cases. Run the keyboard checks in [Contributing](CONTRIBUTING.md) with the disk image ejected.

- Start with a fresh library. Find a starter by abbreviation, copy a numbered result, dismiss an empty search and fill a Remix field. Reopen the original and compare its text.
- Create a pinned JavaScript snippet with a nested folder, two tags and a unique note. Reopen the app, find it by the note and verify that copying excludes the note. Change the body, restore history and check the folder and tag filters.
- Import Markdown, code and plain text together. Export a file and compare bytes. Back up the library, merge it twice and check for duplicates. Reject malformed data without replacing the library.
- Open a standalone flowchart and a Markdown snippet with two Mermaid fences. Switch diagrams, zoom and fit. Follow a syntax error with valid input. Check visible labels and arrows in the installed app.
- Check shortcut reassignment and collision handling. Quit and reopen to verify registration. Check the menu bar and Settings.
- For live sync use an authorized, disposable GitHub repository. Check the destination warning, cancellation, a round trip, concurrent edits, interrupted writes, deletion review and disconnect. Record which visibility modes and devices you actually exercised. Never put personal data in a test repository.
- Check an upgrade separately. Keep the previous app and a backup until the existing library opens. Recheck Keychain access when the signing identity changes.

## Optional Developer ID and notarized ZIP

For a separate notarized ZIP, install the **Developer ID Application** certificate and private key in Keychain. Store credentials once per Mac with `xcrun notarytool store-credentials memento-notary`. Then run

```sh
export MEMENTO_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)'
bash scripts/release.sh
```

This path signs with hardened runtime and a secure timestamp. It waits for Apple to accept the submission, staples the ticket and checks the extracted final archive with Gatekeeper. Keep the receipt and review `notary-log.json` for warnings. If interrupted, check the submission before retrying.

```sh
xcrun notarytool history --keychain-profile memento-notary
xcrun notarytool log SUBMISSION_ID --keychain-profile memento-notary
```

Use only `assets/Memento.zip` and `assets/Memento.zip.sha256`. The submission archive predates stapling. Repeat the download checks with the ZIP filenames, extract with Archive Utility and confirm normal first launch. Label the ZIP separately. Its notarization does not cover the ad hoc DMG.

## Maintaining the Finder layout

The image uses `scripts/finder-layout.bin` as its hidden Finder settings file. This keeps desktop automation and Python dependencies out of release builds. To change the layout, run the following Python from the repository root in an isolated environment with `ds-store==1.3.2` and `mac-alias==2.2.4`, then check the resulting image in Finder.

```python
from ds_store import DSStore

with DSStore.open("scripts/finder-layout.bin", "w+") as layout:
    layout["."]["vSrn"] = ("long", 1)
    layout["."]["vstl"] = ("type", b"icnv")
    layout["."]["bwsp"] = dict(WindowBounds="{{220, 180}, {500, 220}}",
        ShowToolbar=False, ShowSidebar=False, ShowStatusBar=False, ShowPathbar=False)
    layout["."]["icvp"] = dict(viewOptionsVersion=1, arrangeBy="none", iconSize=100.0,
        textSize=14.0, labelOnBottom=True, showIconPreview=True, showItemInfo=False)
    layout["Memento.app"]["Iloc"] = (125, 92)
    layout["Applications"]["Iloc"] = (375, 92)
```
