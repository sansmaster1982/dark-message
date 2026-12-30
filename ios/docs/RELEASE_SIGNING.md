# iOS release signing with the Share Extension

The app now contains two signed targets. Simulator CI does not need developer
certificates, provisioning profiles or App Store Connect access. The release
workflow needs a profile for each target and fails before archive if either
profile is missing or lacks the App Group.

## Apple Developer configuration

In the existing Apple Developer team:

1. Keep the existing explicit App ID `com.darkmessage.ios`.
2. Register the explicit extension App ID `com.darkmessage.ios.share`.
3. Register App Group `group.com.darkmessage.ios` and enable it for **both** App IDs.
4. Regenerate the application's App Store distribution profile after enabling
   that capability. Its old profile will not contain the new entitlement.
5. Create an App Store distribution profile for the extension. Select the same
   valid Apple Distribution certificate used for the application.
6. Keep both targets in the same development team. The extension is embedded in
   Dark Message; it is not a separate App Store product or app listing.

The project already declares the App Group entitlement for both targets. A
successful simulator test does not establish that these account capabilities
or production profiles have been configured.

## GitHub Actions secrets

Only one additional secret name is required:

| Secret | Value to configure through the existing secret-management UI |
| --- | --- |
| `SHARE_PROVISION_PROFILE_BASE64` | Base64 of the extension's App Store distribution `.mobileprovision` |

Update the existing `BUILD_PROVISION_PROFILE_BASE64` with the regenerated
application profile containing the App Group. Keep the existing certificate,
certificate password, temporary-keychain password, development-team and App Store
Connect API secret names. Their values must never be committed or copied into
documentation, logs, screenshots or chat.

The workflow validates profile type, expiry, explicit bundle ID, team, App Group
and a common distribution certificate. The actual signing step also checks that
the imported certificate can sign the archive. Profile UUIDs are derived at run
time and masked; they are not configuration values to paste into this file.

## Per-target signing and release gates

Release configurations select the application and extension profiles through
`DM_APP_PROFILE_UUID` and `DM_SHARE_PROFILE_UUID`. Do not pass a global
`PRODUCT_BUNDLE_IDENTIFIER` or `PROVISIONING_PROFILE_SPECIFIER` to `xcodebuild`:
that would incorrectly give both targets the same identity/profile.

The release workflow:

- waits for all simulator unit and UI tests, including compilation and embedding
  of the Share Extension;
- preflights and installs the two profiles, then imports the existing signing
  certificate;
- uses one build number for the application and extension and verifies both
  archived bundle IDs and matching version strings;
- exports with a `provisioningProfiles` mapping containing **both** bundle IDs;
- removes temporary certificate/profile material from the runner afterwards.

`verify-client-changes.yml` is the development workflow: push the feature branch
or open a PR to run simulator/debug checks without signing secrets or store
uploads. The existing release workflow still responds to matching pushes to
`main`. Its manual `upload=false` option or `[no-upload]` commit marker suppresses
the upload but still requires release signing for the archive. Do not merge to
`main` merely to obtain a test build.

Before distribution, verify the Share Extension on an actual device with these
capabilities: Photos/Files → Share → Dark Message → reopen/unlock the app → choose
the imported file. Also verify that updating the existing app keeps its chats
and keys. These checks were not replaced by simulator compilation.

## Apple documentation

- [Configuring app groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)
- [Create an App Store Connect provisioning profile](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/)
- [Sharing data with the containing app](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionScenarios.html)
