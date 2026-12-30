# iOS client update — implementation and release gates

## Implemented in this branch

- Graphite / warm paper / copper semantic palette, light and dark variants, Onest headings bundled under OFL, native system controls and Dynamic Type. Primary buttons have a small raised edge and a short press; reduced motion is respected.
- Optional app access lock: LocalAuthentication `deviceOwnerAuthentication` (Face ID, Touch ID or the device passcode). Enabling and disabling require confirmation. Cancellation stays on the lock screen; it does not automatically restart authentication. Backgrounding locks protected content; a separate privacy window also covers modal presentations in the app switcher.
- QR image sharing: PNG, black on white, integer module scaling and an explicit quiet zone. The existing QR payload is unchanged. No PIN is placed in the image, filename or share text. The UI explains that an exported image is not revoked by the on-screen visibility timer and that its PIN is sent separately.
- A real `DarkMessageShareExtension` for Photos / Files and other providers. It copies file representations while their provider URL remains valid, uses the shared App Group, coordinates writes, stages atomically and preserves original bytes. No key store is exposed to the extension.
- Incoming-file queue: choose Encrypt or Decrypt, then choose a chat. Original queue entries are consumed after successful processing. Background locking returns selected, unfinished imports to the queue. Async completions are tied to the operation's captured file URL and generation.

## File and protocol behavior

`Crypto`, `PayloadCodec`, `KeyDeriver` and QR codec files are unchanged. Photos received through the new share extension are treated as documents: their bytes and filename are preserved rather than transcoded. Existing in-app photo selection still uses its existing image payload type.

New share imports: up to 8 files, 64 MiB total and 64 MiB per transport file. Selecting a source for **encryption** has a separate 32 MiB limit. The extra transport allowance admits the unchanged encryption header/document-name overhead. An oversized source remains in the queue and can be removed or decrypted; it is never silently truncated.

The older `Open in Dark Message` file-URL path keeps its previous size behavior. It is copied using 64 KiB streaming I/O to a separate app-private queue without the new share-feature size cap. The security-scoped grant is retained for copying. This preserves the ability to open previously produced larger encrypted files.

Staged imports use complete file protection, are excluded from backups, and are cleaned up after 24 hours on the next queue access. Selected working copies and QR exports are also temporary. Cleanup cannot retract a copy deliberately shared to another app.

## iOS share-sheet handoff

The extension says **Add files → Open Dark Message**. The containing app presents the inbox after any required unlock. The implementation does not use private APIs or responder-chain tricks to force the containing app to the foreground. This means there is one explicit app-opening step on iOS. The extension does not send plaintext to a messenger automatically.

## Signing before a device/TestFlight build

1. Register the App Group `group.com.darkmessage.ios` in the existing developer team.
2. Enable that group for the existing app ID `com.darkmessage.ios` and the new extension ID `com.darkmessage.ios.share`.
3. Create or regenerate provisioning profiles for **both** IDs. The extension must use the same signing team. Update CI to map each target to its own profile; do not apply the application's bundle ID/profile globally to every target.
4. Keep app and extension marketing/build versions in sync. Both use the existing project version values until release numbering is explicitly selected.
5. Run XcodeGen, build and test the simulator product, then install the signed build on a device and verify that Dark Message appears under Share in Photos and Files.

No Developer portal capability, certificate, profile, store listing or release has been changed by this code update.

## Validation

Unit tests cover input byte/name preservation, duplicate names, queue limits, oversized input rollback, filename bounds, symbolic-link/directory rejection, source-envelope overhead, preservation of the older large-file route, QR PNG decode back to the exact payload, and opt-in lock startup state. Existing payload/Android compatibility tests remain in the same test scheme.

Hardware checks still required: real Face ID / Touch ID / passcode, cancel and lockout behavior, background snapshot while a sheet is open, share-extension App Group access under distribution signing, gallery/files providers including cloud-backed files, choosing a new incoming file while another operation is running, Dynamic Type and VoiceOver on a small iPhone and iPad, and Android ↔ iOS ↔ Windows transfer of the same fixtures. Simulator compilation alone does not establish those checks.

## Implementation references

- [Apple: deviceOwnerAuthentication](https://developer.apple.com/documentation/LocalAuthentication/LAPolicy/deviceOwnerAuthentication)
- [Apple: configuring App Groups](https://developer.apple.com/documentation/xcode/configuring-app-groups)
- [Apple: Share extensions](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Share.html)
- [Apple: NSItemProvider file representation](https://developer.apple.com/documentation/foundation/nsitemprovider/loadfilerepresentation(fortypeidentifier:completionhandler:))
- [Apple: shared data and coordination](https://developer.apple.com/documentation/technologyoverviews/shared-data)

Design review used the installed task copy of **UI/UX Pro Max** (`swiftui` stack: Dynamic Type, native forms/navigation), its native app checklist and its critical accessibility/interaction/performance rules. Recommendations were adapted to this app, not used as a generic marketing-page template.
