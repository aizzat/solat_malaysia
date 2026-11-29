# iOS Setup Guide (Solat Malaysia)

## 1. Signing & Running on a Physical iPhone
1. Ensure Xcode has the iOS platform runtime installed (**Xcode > Settings > Components > iOS**).
2. Open `ios/Runner.xcworkspace` in Xcode.
3. Select the **Runner** target > **Signing & Capabilities**.
4. Choose your **Team** (Personal Team or Apple Developer account). If needed, change the Bundle Identifier from `my.i906.solat.solatMalaysia` to a unique reverse-DNS ID (e.g. `com.yourname.solatmalaysia`).
5. Run from Xcode or via `flutter run`.

## 2. Notification Sounds
- All 7 notification sounds (`beep.caf`, `chime.caf`, `voice_subuh.caf`, `voice_zohor.caf`, `voice_asar.caf`, `voice_maghrib.caf`, `voice_isyak.caf`) are bundled in `ios/Runner/Sounds/` and registered in `Runner.xcodeproj`.
- Foreground banners and custom sounds are enabled in `ios/Runner/AppDelegate.swift` via `UNUserNotificationCenter.current().delegate = self`.
- iOS allows up to 64 scheduled local notifications per app; `NotificationService` schedules up to 60 upcoming prayers (~12 days) at a time and refreshes whenever the app is opened.

## 3. Enabling the iOS Home Screen Widget (WidgetKit)
The Flutter side (`lib/providers/prayer_provider.dart`) already writes prayer schedule data to App Group `group.my.i906.solat.solatMalaysia`, and the SwiftUI widget implementation is provided at `ios/SolatWidget/SolatWidget.swift`.

To activate the Widget Extension in Xcode:
1. Open `ios/Runner.xcworkspace` in Xcode.
2. Go to **File > New > Target...** > **iOS > Widget Extension**.
3. Name the product `SolatWidget` (uncheck *Include Configuration App Intent* and *Include Live Activity*), set its Bundle Identifier to `<your-runner-bundle-id>.SolatWidget`, and click **Finish**.
4. Replace the generated `SolatWidget.swift` with the contents of `ios/SolatWidget/SolatWidget.swift` (and remove any extra boilerplate bundle file Xcode generated, since `SolatWidget.swift` already defines `@main`).
5. On **both** the `Runner` target and the `SolatWidget` target:
   - Go to **Signing & Capabilities > + Capability > App Groups**.
   - Add and check `group.my.i906.solat.solatMalaysia` (if you changed `appGroupId`, update it in both `ios/SolatWidget/SolatWidget.swift` and `lib/providers/prayer_provider.dart`).
6. Build and run `Runner` on your device or simulator, then add the **Solat Malaysia** widget from the iOS Home Screen.
