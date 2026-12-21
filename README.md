# GMSingular

Lightweight wrapper to initialize Singular SDK, manage a Going Merry app user, and persist identifiers via the keychain.

## Implementation Steps

Follow these steps in order to properly integrate GMSingular into your app:

### Step 1: Configure Singular Session
Call `startSingularSession` early in your app's lifecycle (e.g., `didFinishLaunchingWithOptions`). This prepares the Singular configuration but does **not** start the SDK yet.

```swift
GMSingularClient.shared.startSingularSession(
    singularApiKey: "<your-singular-api-key>",
    singularSecret: "<your-singular-secret>",
    userActivity: nil,
    customerUserId: currentUserId,
    enableLogging: true
)
```

### Step 2: Request ATT and Start Singular
You **must** call `requestTrackingAuthorizationAndStartSingularSession()` to actually start Singular. This method:
- Prompts the user for App Tracking Transparency permission (iOS 14+)
- Starts the Singular SDK after ATT response
- Fires an `app_open` event

```swift
Task {
    let status = try await GMSingularClient.shared.requestTrackingAuthorizationAndStartSingularSession()
}
```

> **Important:** Do not call `initialize()` before this step completes, as `Singular.singularID()` will not be available until Singular has started.

### Step 3: Initialize the App User
After Singular has started, call `initialize()` to register/fetch the app user from the Going Merry backend.

```swift
Task {
    _ = try await GMSingularClient.shared.initialize(
        applicationId: "<gm-app-id>",
        customUserId: currentUserId,          // the ID you also give Adapty as customerUserId
        adaptyId: adaptyProfile.profileId,    // the Adapty profile ID, NOT the customer user ID
        deviceId: UIDevice.current.identifierForVendor?.uuidString ?? "",
        singularDeviceId: nil,
        appStoreCountry: Locale.current.region?.identifier,
        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
        iosVersion: nil,
        forceRefresh: false
    )
}
```

### Important: Which ID Goes Where

Two different identifiers are involved. Do not mix them up:

- **`customUserId`** is your app's own user identifier. Pass the **same value** to Singular
  (`startSingularSession(customerUserId:)`), to Adapty (`Adapty.activate(customerUserId:)` /
  `identify`) and to `initialize(customUserId:)`. This is what lets Going Merry correlate
  Singular attribution with Adapty subscription events.
- **`adaptyId`** is the **Adapty profile ID** (`AdaptyProfile.profileId`, from
  `Adapty.getProfile()`), the identifier Adapty generates for the device profile. It is
  **not** the customer user ID. The backend matches it against the `profile_id` in Adapty's
  webhooks.

```swift
let userId = "user_12345"                       // your ID, same for Singular and Adapty
let profile = try await Adapty.getProfile()     // after Adapty.activate(customerUserId: userId)

GMSingularClient.shared.startSingularSession(
    singularApiKey: "...",
    singularSecret: "...",
    userActivity: nil,
    customerUserId: userId,
    enableLogging: true
)

_ = try await GMSingularClient.shared.initialize(
    applicationId: "...",
    customUserId: userId,            // your ID
    adaptyId: profile.profileId,     // Adapty profile ID
    deviceId: "...",
    singularDeviceId: nil,
    ...
)
```

### Summary: Correct Initialization Order

1. **`startSingularSession(...)`** — Configure Singular (in `didFinishLaunchingWithOptions`)
2. **`requestTrackingAuthorizationAndStartSingularSession()`** — Prompt ATT & start Singular
3. **`initialize(...)`** — Register app user with Going Merry backend

## Privacy: "Do Not Sell or Share" (CCPA opt-out)

`GMPrivacy` stores the user's "Do Not Sell or Share My Personal Information" choice and the
ATT answer, and pushes both to the SDKs that must honor them. `GMPrivacyMeta` and
`GMPrivacyFirebase` are the Meta and Firebase adapters, shipped as separate products so an
app links only what it uses.

### What the app does

1. Info.plist: `FacebookAutoInitEnabled = false`.
2. In `didFinishLaunching`, after `FirebaseApp.configure()`, replace the Meta initialization
   with the two registrations below.
3. Guard every manual `AppEvents` call with `canSendEvents`.
4. Put the switch in Settings.
5. Only if the app asks for ATT itself, report the answer. GMSingular already does it inside
   `requestTrackingAuthorizationAndStartSingularSession()`.

```swift
import GMPrivacy
import GMPrivacyFirebase
import GMPrivacyMeta

// 2. AppDelegate, after FirebaseApp.configure()
GMPrivacy.meta.onStart = { sendInstallEvent() }   // runs right after Meta starts
GMPrivacy.register(.meta)
GMPrivacy.register(.firebase)

// 3. Every manual Meta event
guard GMPrivacy.meta.canSendEvents else { return }
AppEvents.shared.logPurchase(...)

// 4. Settings screen (or bind your own row to DoNotSellViewModel)
DoNotSellToggleRow(tint: .accentColor)

// 5. Only where the app calls requestTrackingAuthorization itself
GMPrivacy.reportATTStatus(status)
```

### What the package does

Everything below is applied at launch and again whenever the switch or the ATT answer
changes, on the main thread.

- **Meta** starts once, after the ATT answer (any answer) and only with the switch off. If
  the user turns the switch on, the SDK is muted for the rest of the session (automatic
  events and IDFA off, event queue frozen, Limited Data Use for California) and is not
  started on the next launch.
- **Firebase** gets `allow_personalized_ads = true` only with the switch off and ATT
  authorized.
- **Singular** gets `limitDataSharing(true)` when the switch is on or ATT is not authorized,
  before `start` and on every change. Attribution for us continues; nothing goes to ad
  partners. Apps that call `Singular.start` themselves do this before each start:

  ```swift
  let status = TrackingAuthorizationStatus(from: GMPrivacy.attStatus)
  Singular.limitDataSharing(GMSingularClient.shouldLimitDataSharing(trackingStatus: status))
  ```

### If you need more

- `GMPrivacy.doNotSell`, `GMPrivacy.attStatus`, `PrivacyChoices.current` — read the state.
- `GMPrivacy.register(name:) { choices in ... }` — one-line participant for anything else
  (AdMob `gad_rdp`, AppLovin, a feature flag).
- Own adapter: conform to `PrivacyParticipant` (`apply(_:)`), or to `PrivacyGatedSDK`
  (`isStarted`, `start()`, `restrict()`) for an SDK that starts once and can only be
  restricted.
- `GMPrivacy.participantNames` — what is registered, for logs and audits.
- `GMPrivacy.meta.limitedDataUseRegion` — `.california` (default) or
  `.deviceLocation`.
- Low level: `GMPrivacy.observeDoNotSell { }` and `GMPrivacy.observeATTStatus { }`, additive,
  cancelled through the returned token.
- Log: every change of the switch and the ATT answer, and what each SDK did, as
  `[GMPrivacy] [Component] message`. Filter the Xcode console by `[GMPrivacy]`, or run
  `xcrun simctl spawn booted log stream --predicate 'subsystem == "gm.privacy"'`.
  `GMPrivacy.log("AdMob", "gad_rdp = true")` adds your own lines.

## Botsi (AI pricing)

`GMBotsi` asks Botsi which offer to show each user. It is a separate product and does not
know Adapty: the app writes the offer to the Adapty profile and loads the paywall.

```swift
import GMBotsi

let botsi = GMBotsiClient(publicKey: "<botsi-public-key>", placementId: "<botsi-placement-id>")

// Every launch. Only the first one calls Botsi.
try await botsi.createProfile(BotsiProfile(appUserId: userId, country: "US"))

// Onboarding answers and attribution, as they arrive.
try await botsi.setAttributes(["car_brand": "Toyota"])

// Before the paywall: write externalId to the Adapty attribute, then fetch the paywall.
let offer = try await botsi.fetchOffer()

// Once per paywall appearance.
try await botsi.reportPaywallShown(offer)
```

- Use the **public key** only. The secret key must never ship in an app.
- If `fetchOffer()` fails, show the current paywall.
- Purchases reach Botsi through the Adapty webhook, not through this module.

## Installation

Add the package to Xcode or SwiftPM:
```swift
.package(url: "https://github.com/goingmerry/GMSingular.git", from: "0.1.0")
```
Target dependency (add `GMPrivacy` too, plus `GMPrivacyMeta` / `GMPrivacyFirebase` where
the app uses Meta / Firebase):
```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "GMSingular", package: "GMSingular"),
        .product(name: "GMPrivacy", package: "GMSingular"),
        .product(name: "GMPrivacyMeta", package: "GMSingular"),
        .product(name: "GMPrivacyFirebase", package: "GMSingular")
    ]
)
```

## API Reference

### Helper Methods
- `makeSingularConfig(...)` — Returns a configured `SingularConfig` if you want to start the SDK manually.
- `savedCustomUserId()` — Returns the stored custom user ID.
- `savedSingularDeviceId()` — Returns the stored Singular device ID.
- `savedAdaptyId()` — Returns the stored Adapty profile ID.
- `clearStoredAppUser()` — Wipes cached/stored user data from keychain.
- `currentAppUser()` — Returns the current `AppUserResponse` if available.

### Parameters

| Parameter | Description |
|-----------|-------------|
| `applicationId` | Your Going Merry app ID (sent as `Authorization: Bearer <id>`) |
| `customUserId` | Your app's user identifier; the same value you pass to Singular and to Adapty as `customerUserId` |
| `adaptyId` | The Adapty **profile ID** (`AdaptyProfile.profileId`), not the customer user ID |
| `deviceId` | Device identifier (typically `identifierForVendor`) |
| `singularDeviceId` | Singular's device ID (auto-resolved from SDK if `nil`) |
| `forceRefresh` | Set to `true` to bypass cached data and fetch fresh from server |

### Alternative Flow
If you already have a `singularDeviceId` (cached or provided), you can call `initialize` before starting Singular; the helpers still apply the stored `customUserId`.

## Notes
- Keys are **not** hard-coded; always pass your Singular API key and secret from the app.
- A stub Singular implementation is included for macOS SwiftPM builds where the binary SDK is unavailable.
