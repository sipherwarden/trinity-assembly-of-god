# Trinity for iPhone

This is an unsigned SwiftUI project targeting iOS 17 and later. It includes a WidgetKit extension. The app uses the same daily selection as the Cloudflare site and bundles 190 devotionals and the 66-book KJV for offline use. Bible position, type size and scheduled reminders stay on the device. Sunday posts come from the public Cloudflare feed. Browser links open the existing online tools, which have separate sign-in and browser storage. iOS reminders are local notifications.

## Open in Xcode

Keep the ios and public folders side by side. Open Trinity.xcodeproj on a Mac, select the Trinity app target and run it on an iPhone simulator. For a device, choose your Apple team for both targets and register available bundle identifiers with the widget identifier prefixed by the app identifier. The included identifiers are proposals. Production signing, App Store Connect and TestFlight are still pending.

## Check before release

- Launch in airplane mode. Open Today and switch from Genesis to Revelation in Bible. Change chapters, search and increase the type size.
- Reconnect and refresh Sunday. Verify browser links, directions and the phone action. Check that dates agree with Johnson City time.
- Save a local reminder, allow notifications, verify receipt and cancel it. Check the denied permission state.
- Install medium and large widgets and verify the same daily passage as Today. Tap the widget to return to Today.
- Check VoiceOver, Dynamic Type and light and dark appearances on a real device.

The GitHub Actions workflow builds the simulator and unsigned device targets. It opens each of the four tabs on an iPhone simulator and checks the screenshots with local text recognition. The initial tab option is compiled only for the simulator. Confirm the system link prompt and widget on a device. Check the latest workflow result before distributing. Signing and physical-device tests are separate steps.

PrivacyInfo.xcprivacy declares app-only UserDefaults access for the selected book, chapter and larger-type preference. See [Apple’s accepted reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons). Review privacy disclosures and the production data flow before any App Store submission.

The KJV dataset license is in public/connect/LICENSE.txt. Additional credits are on the [Trinity sources page](https://trinity-assembly-jc.jctn.workers.dev/sources/).
