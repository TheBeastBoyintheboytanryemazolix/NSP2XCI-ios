# NSP2XCI — SwiftUI template

An iOS app (SwiftUI) that repackages an NSP (PFS0) container into an XCI (HFS0) layout, built on a small, tested Swift package.

> **Scope:** container-level conversion only. NCAs are copied as-is — there is no decryption, no key handling, and no ticket (`.tik`) conversion, and the gamecard header is unsigned. Use it with dumps of games you own.

## Use this template
1. Click **Use this template** on GitHub (the repo owner must enable *Settings → General → Template repository*).
2. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
3. Edit `project.yml`: set `bundleIdPrefix`, `PRODUCT_BUNDLE_IDENTIFIER`, `DEVELOPMENT_TEAM`.
4. Edit the copyright name in `LICENSE`.
5. `xcodegen generate && open NSP2XCI.xcodeproj`

## Layout
```
Sources/NSP2XCICore/   converter library (PFS0 parse, HFS0 build, XCI writer)
Sources/App/           SwiftUI app (picker, progress, share)
Tests/                 unit tests for the core (run on macOS, no simulator)
project.yml            XcodeGen spec (Info.plist keys included)
.github/workflows/     ci.yml (tests + simulator build), build-ipa.yml (unsigned IPA)
```

## Develop
```sh
swift test                      # core tests
xcodegen generate               # (re)create the Xcode project
```

Output is written to the app's Documents folder (visible in Files → On My iPhone → NSP2XCI) and can be shared from the app.

## Build an IPA
The `Build IPA` workflow (`.github/workflows/build-ipa.yml`) produces an **unsigned** `NSP2XCI.ipa`:
- Run it from **Actions → Build IPA → Run workflow**, or push a tag like `v1.0.0` to also attach the IPA to a GitHub Release.
- Download the `NSP2XCI-ipa` artifact and install it with a sideloading tool that re-signs it with your own Apple ID or certificate (e.g. AltStore, Sideloadly).
- For a signed/TestFlight build you'd add your certificate and provisioning profile as repository secrets and switch to `xcodebuild archive` + `-exportArchive`.

## Known gaps / ideas
- Verify header constants (RomAreaStartPage, ROM size byte) against a real XCI dump.
- Ticket/titlekey → standard-crypto conversion (needs your own keys; intentionally not included).
- Batch conversion, file-size preflight, background processing.

## License
MIT
