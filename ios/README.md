# Trinity for iPhone

Trinity is a SwiftUI app for iOS 17 and later with a WidgetKit extension. The offline library includes the 66-book KJV, 190 daily devotionals and 200 study lessons. The public Cloudflare site supplies online updates. Browser links use the website’s separate account and progress.

## Open in Xcode

Keep the ios and public folders side by side. Open Trinity.xcodeproj on a Mac, select the Trinity app target and run it on an iPhone simulator. For a device, choose your Apple team for both targets and register available bundle identifiers with the widget identifier prefixed by the app identifier. The included identifiers are proposals. Production signing, App Store Connect and TestFlight are still pending.

## Using the app

- In Today, open Bible study to search 200 lessons across 21 plans. Resume a lesson from My Trinity > Member dashboard. Read full chapter opens the local KJV with the selected verse highlighted. It leaves the Bible tab’s position alone.
- Today also has Bible journeys with 19 stops and Bible trivia with 120 five-question rounds. A score of four or five earns a star. Map lines connect approximate sites in reading order. The basemap needs network access.
- In Family center, read six stories and follow a 30-day devotional. This device and invited family plans have separate checkmarks. The sharing flow is for adults using iCloud. No child profiles are required.
- My Trinity opens the prayer journal with Face ID, Touch ID or the device passcode. Anyone able to unlock that phone may be able to open the journal. Entries use complete iOS file protection, are excluded from backups and are removed when the app is deleted. The journal locks on backgrounding. Save before leaving. This journal does not submit requests to staff.
- Sunday opens the bulletin, sermons and arrival planner. The bulletin advances when worship ends at 12:30 PM in Johnson City. Trinity’s public feeds supply programs, service changes, events and announcements. A fallback reflection appears without a program. Pull to refresh. Check with the church before traveling when updates are unavailable.
- Play published HTTPS audio and video files in Sermons. Hosted pages open on their original site. Bookmark to build a playlist. Four original written guides use the device’s speech voice and are labeled separately. No church recording is bundled.
- Use Apple Maps for directions or enter minutes by hand. Only the optional driving estimate asks for the current location. It uses Apple location and routing services. Trinity does not store the starting point. Departure alerts are one-time reminders. Remove or replace them if the schedule changes.
- Daily verse alerts use a rolling month of local reminders. Sunday alerts cover up to 24 services. Reopen the app to refresh schedules. Optional website checks depend on iOS background refresh. Check the bulletin directly for time-sensitive changes.

## Signing and service setup

1. Configure an Apple team and register both targets. Use the same app identifiers as the project or update the entitlement values, refresh task ID and CloudKit container reference in Family.swift as needed. Use a supported Xcode and SDK for distribution. The CI builds are unsigned.
2. Enable iCloud Key-value storage, CloudKit and Push Notifications on the app. Associate the proposed iCloud.org.trinityassemblyjc.Trinity container or its registered replacement. Configure the distribution profile for the target environment. Keep signing material outside the source tree.
3. In CloudKit development, test a private TrinityFamilyPlan record in a TrinityFamily custom zone with a completed string. Create a private, read-write invitation between two consenting adult test accounts. Verify that only the plan’s 30 checkmarks and the sharing identities are visible to participants. Test revocation and refresh. Native reading sync uses iCloud key-value storage for completion timestamps, separate from both family sharing and the website account. Turning sync off leaves earlier copies in iCloud.
4. To use remote announcements, create the public TrinityAnnouncement record type. Allow subscribers to read it. Restrict writes to authorized church administrators and verify the roles before deploying schema to production. Publish the matching bulletin on Trinity’s site first, then create a new record in CloudKit Console for each approved push. The website does not create CloudKit records automatically. The subscription sends a generic alert that opens Sunday. No sensitive information belongs in the public database.
5. Test the signed app on two iPhones before distribution. Confirm notification delivery and opt-out, location denial, Maps routing, family invitation acceptance, sync, biometric cancellation, passcode fallback and journal relocking. Use test entries. Verify actual recording playback after staff publish media. Review the website and App Store privacy disclosures before release.

See Apple’s [CloudKit sharing guide](https://developer.apple.com/documentation/cloudkit/sharing-cloudkit-data-with-other-icloud-users) and [query subscriptions](https://developer.apple.com/documentation/cloudkit/ckquerysubscription).

## Checks

The GitHub workflow runs the model tests in Tests/main.swift on macOS, builds simulator and unsigned device targets, checks the widget and inspects sixteen simulator screenshots with local text recognition. The simulator-only route switch is excluded from device builds. A screenshot confirms the visible screen. Physical interactions, Apple accounts and delivery still need device testing.

PrivacyInfo.xcprivacy declares app-only UserDefaults access for reading position, study progress, trivia scores, bookmarks and preferences. See [Apple’s accepted reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons). Review privacy disclosures and the production data flow before any App Store submission.

The KJV dataset license is in public/connect/LICENSE.txt. Additional credits are on the [Trinity sources page](https://trinity-assembly-jc.jctn.workers.dev/sources/).

Approximate journey sites use the Trinity atlas and [OpenBible.info Bible Geocoding](https://www.openbible.info/geo/) data, adapted into three reading sequences. See [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) and [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).

## Inbox and personal dashboard

Open Today for the inbox, seven-day activity chart, study goals, history and Spanish welcome guide. Inbox preferences and read markers stay on the device. Urgent updates remain visible. The chart counts the latest completion for each checked lesson, grouped by Johnson City date. Public photographs load from Trinity with a solid background offline. Staff use the Sunday publishing studio link under My Trinity. It opens the protected web workspace in the browser and requires the existing approved staff account. Spanish reflections are original summaries. The full KJV remains in English.
