# QuanPaste sandbox testing and Mac App Store submission

## Build the sandboxed app

On an Apple silicon Mac, run these commands from the repository root. If you have multiple Apple Development identities, set `SIGN_IDENTITY` to the one you want to use.

```sh
make build-sandbox
app="$(cat build/last-sandbox)/QuanPaste.app"
codesign --verify --deep --strict "$app"
codesign -d --entitlements - "$app"
```

**Do not upload this development build.** It uses a separate container and defaults to the bundle ID `com.bobmaster.quanpaste.sandbox`.

The sandbox build runs the Swift tests, then launches the signed app with `--sandbox-check`. This checks the container path, local communication, on-device OCR, a temporary history database, and PNG, JPEG, and WebP encoding and decoding. With screen recording access, it also captures its own test window and verifies the recognized text. A `SKIPPED` message means window capture still needs verification.

## Sign a Mac App Store build

The macOS record uses `com.bobmaster.quanpaste`. Before building a new upload, increment `QUANPASTE_BUILD` in `packaging/macos/version.sh`. Sign in to Xcode with an account that can use the team's distribution certificates. Replace `TEAMID` with the ten-character team ID.

```sh
MAS_TEAM_ID=TEAMID QUANPASTE_WEBSITE_URL=https://quanpaste.hibobmaster.com make build-mas
```

Xcode signs the SwiftPM product with automatic provisioning and exports a signed installer. This command can create signing assets for the selected team. It does not upload the build. The archive, debug symbols, and export options are under the directory recorded in `build/last-store`. Keep a copy of the archive before running `make clean`.

The automatic export also expands the installer and checks the signature on the installed app. The SwiftPM localization bundle contains only resources. Xcode leaves its contents untouched when it replaces the app's development signature. A separate development signature on that bundle can cause ITMS-90284 even when the main app passes verification. The packaging check verifies that the app's signature covers each localization file.

### Upload to TestFlight

After a successful automatic export, check the bundle ID, version, build number, and team in the archive before running the upload command.

```sh
store=$(cat build/last-store)
plutil -p "$store/QuanPaste.xcarchive/Info.plist"
```

```sh
xcodebuild -exportArchive -allowProvisioningUpdates \
  -archivePath "$store/QuanPaste.xcarchive" \
  -exportOptionsPlist "$store/upload.plist" -exportPath "$store/upload"
```

In [App Store Connect](https://appstoreconnect.apple.com/apps), open QuanPaste and select TestFlight to check the build's processing status. Assigning testers and submitting for App Review are separate steps.

An upload receipt only confirms delivery. If the build does not appear, check its delivery UUID in the Xcode distribution logs (`ContentDelivery.log`). With an existing App Store Connect API key configured for `altool`, check the processing result with the following command.

```sh
xcrun altool --build-status --delivery-id "$DELIVERY_UUID" \
  --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID"
```

Inspect the reported status and processing errors even if the command exits successfully. Resolve any failed processing checks before uploading again. Apple allows reuse of the build number after [failed processing](https://developer.apple.com/help/app-store-connect/reference/app-uploads/build-upload-statuses).

### Manual signing

If you manage local certificates and profiles yourself, leave `MAS_TEAM_ID` unset and run the following command.

```sh
MAS_APP_IDENTITY="Apple Distribution: Your Name (TEAMID)" \
MAS_INSTALLER_IDENTITY="3rd Party Mac Developer Installer: Your Name (TEAMID)" \
MAS_PROVISIONING_PROFILE="/path/to/QuanPaste_App_Store.provisionprofile" \
QUANPASTE_WEBSITE_URL="https://quanpaste.hibobmaster.com" \
make build-mas
```

`make build-mas` uses the registered bundle ID, keeps `QUAN_SANDBOX`, excludes `QUAN_SANDBOX_TEST`, embeds `PrivacyInfo.xcprivacy` and the provisioning profile, sets `LSApplicationCategoryType` and `ITSAppUsesNonExemptEncryption`, and outputs `build/QuanPaste-<version>-mas.pkg`.

## Check permissions

Quit any running copy of QuanPaste before testing to avoid shortcut conflicts and single-instance lock contention. Open the sandboxed app's settings with the following command.

```sh
open "$app" --args --settings
```

- **Screen recording** allows QuanPaste to capture other windows. Test a Finder launch as well, since permissions can differ when launching from Terminal.
- **Input Events** enables automatic scrolling and Super Capture gestures. The sandboxed app checks Core Graphics event-posting access independently of the Accessibility API and probes WindowServer live once permission is granted. Manual scrolling remains available without this permission.
- **Super Capture** is off by default. Enable it in the gesture settings, hold Option and Shift, and drag over a test page. Release the mouse button to inspect the selection in the editor. Press Escape to cancel.
- **Control selection** uses visible edges to locate buttons and text fields. Press Tab or use the scroll wheel to cycle through candidates. Borderless or low-contrast controls may require manual selection. The sandboxed app does not read other apps' accessibility hierarchies.

## Run the sandbox checks

Quit QuanPaste before each check. Run the commands in the same shell where you set `app`. The test entry points are excluded from the DMG builds.

### Manual scrolling and global shortcuts

```sh
bash packaging/macos/verify-sandbox-input.sh
```

Wait for the green outline and keep the test window in the foreground. Scroll slowly to row 40 and press Option-A, Option-S, Option-H, Option-C, and Option-R within three minutes. The test intercepts the shortcuts so their usual actions do not run. It checks delivery of all five shortcuts and the dimensions of the stitched image. The script prints the log directory.

### Automatic scrolling

```sh
bash packaging/macos/verify-sandbox-input.sh --auto
```

Keep the test window in the foreground and let QuanPaste scroll to row 40. The script checks the final scroll position and image dimensions. If a system prompt takes focus, handle the prompt and rerun the test.

### Input diagnostics

```sh
logs="$(mktemp -d)"
open -ngW --env QP_TEST_HOTKEYS=1 --stdout "$logs/keys" "$app"
open -ngW --env QP_TEST_INPUT=check --stdout "$logs/gesture" "$app"
cat "$logs/keys" "$logs/gesture"
```

The first check verifies shortcut registration and in-process Carbon event dispatch. Use the manual scrolling test to verify delivery from another app. The second checks event-posting permission, mouse event tap installation, and the editor selection produced by a simulated drag. It sends no system-wide mouse events.

### Export folder access after relaunch

1. Create a folder outside the app container whose name starts with `QP-Export-`.
2. Run `open -nW "$app" --args --sandbox-pick` and select that folder in the system picker.
3. Rename the folder, then run `open -nW "$app" --args --sandbox-reopen`.
4. Confirm that the renamed folder contains both PNG files.

Each process writes and decodes a PNG. The second process also checks that the saved path follows the renamed folder. The test uses isolated preferences and temporarily stores a security-scoped bookmark in the app container.

## Before submission

- [ ] Launch from Finder. Check that users can cancel when screen recording access is denied and capture a test window after granting access. Confirm that basic capture does not prompt for device control.
- [ ] Test global shortcuts, region selection, window snapping, color picking, annotation, pinning, copying, and both scrolling modes.
- [ ] Revoke export folder access and verify that the user can recover by selecting a folder again.
- [ ] Check history search and deletion, pin restoration, Apple Shortcuts, login items, external editors, and command-line file access. Arbitrary file paths do not automatically grant access.
- [ ] Decide how the store and DMG editions will coexist and how to migrate existing data. Verify the distribution signature, provisioning profile, app category, privacy manifest, and in-app privacy policy link.
- [ ] Complete availability, pricing, privacy disclosures, age rating, review contact details, and screenshots in App Store Connect. Test the distribution build through TestFlight before submitting it for review.

## Draft App Store listing

**QuanPaste**

Capture, annotate, and pin

Capture a region from the menu bar, add arrows or text, and copy the result into a document. Pin a screenshot above other windows to keep a reference in view while you work.

Turn a long page into one image with automatic or manual scrolling. Extract text from images on your Mac and find previous screenshots in your local history.

## Draft App Review notes

QuanPaste is a menu bar utility for Apple silicon Macs. No account is required. Click the menu bar icon to start a capture. Grant screen recording access to capture other windows and relaunch if prompted. Select a region, annotate it, then copy or save the result.

For scrolling capture, select a scrollable region and keep the target window in front. You can scroll manually without granting input access. Automatic scrolling uses Core Graphics to send scroll events to the selected foreground window. The optional Super Capture gesture uses a mouse event tap to start a selection when you hold the configured modifiers and drag. OCR runs on the device.

## Apple references

- [App Review Guidelines, section 2.4.5](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility)
- [Accessing files from the macOS App Sandbox](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)
