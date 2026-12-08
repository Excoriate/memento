# Release Memento for macOS

Use a clean checkout of the exact commit you intend to tag. Check that CI passed, set the marketing version and increment the build number in `Resources/Info.plist` before tagging. Record the commit, Xcode and Swift versions with your release notes. The app targets macOS 14 or later on Apple silicon and Intel.

## Set up the release Mac

Install Xcode with a Swift 6 toolchain and select it for command-line builds. Install the **Developer ID Application** certificate and its private key in Keychain. Once per release Mac, save your Apple notarization credentials using the interactive prompts.

```sh
xcrun notarytool store-credentials memento-notary
```

## Build and wait for Apple

Run this from the repository root with your certificate's full name. This command runs the tests, builds both architectures, signs with hardened runtime and a secure timestamp, and uploads a ZIP to Apple.

```sh
export MEMENTO_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)'
bash scripts/release.sh
```

The script prints a unique workspace under `.build/`. Wait for it to finish successfully. Apple must return `Accepted` before the script staples the ticket to the app. It creates a fresh ZIP, extracts it, checks both architectures, verifies the signature and ticket, and runs Gatekeeper and distribution checks.

Keep the submission receipt, log and hashes with the release record. Review any warnings in `notary-log.json`. If submission is interrupted, check Apple's history before retrying. Use the submission ID to retrieve details.

```sh
xcrun notarytool history --keychain-profile memento-notary
xcrun notarytool log SUBMISSION_ID --keychain-profile memento-notary
```

## Publish the verified download

Create a draft GitHub Release tagged `v<marketing-version>` at the tested commit. Attach exactly **Memento.zip** and **Memento.zip.sha256** from that run's `assets/` directory. Keep these names stable for the latest-release download link. The submission ZIP predates stapling.

Download both draft assets in a browser on a clean Mac. Keep the ZIP intact for the checksum comparison. In the download directory run

```sh
shasum -a 256 -c Memento.zip.sha256
```

Compare the digest with your local release record. Extract with Archive Utility, drag Memento to Applications and open it normally with quarantine intact. Save, search and copy a snippet, then reopen the app and check persistence. Record the OS and architecture tested, including macOS 14 and both architectures where available. For upgrades, check existing snippets survive replacement.

Publish the same draft once the checks pass. If a check fails, hold publication and diagnose that exact archive. For a regression after publication, mark the previous verified release as latest and ship the fix under a new version.
