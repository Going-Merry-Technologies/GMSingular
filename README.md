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
        customUserId: currentUserId,
        adaptyId: currentAdaptyId,
        deviceId: UIDevice.current.identifierForVendor?.uuidString ?? "",
        singularDeviceId: nil,
        appStoreCountry: Locale.current.region?.identifier,
        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
        iosVersion: nil,
        forceRefresh: false
    )
}
```

### Important: User ID Consistency

The `customUserId` passed to the SDK and the Adapty customer ID (`adaptyId`) **must be the same value** to ensure proper attribution and analytics tracking across systems. This allows Going Merry to correlate Singular attribution data with Adapty subscription events.

```swift
let userId = "user_12345"

// Use the same ID for both
GMSingularClient.shared.startSingularSession(
    singularApiKey: "...",
    singularSecret: "...",
    userActivity: nil,
    customerUserId: userId,  // Same as adaptyId
    enableLogging: true
)

_ = try await GMSingularClient.shared.initialize(
    applicationId: "...",
    customUserId: userId,    // Same ID
    adaptyId: userId,        // Same ID
    deviceId: "...",
    singularDeviceId: nil,
    ...
)
```

### Summary: Correct Initialization Order

1. **`startSingularSession(...)`** — Configure Singular (in `didFinishLaunchingWithOptions`)
2. **`requestTrackingAuthorizationAndStartSingularSession()`** — Prompt ATT & start Singular
3. **`initialize(...)`** — Register app user with Going Merry backend

## Installation

Add the package to Xcode or SwiftPM:
```swift
.package(url: "https://github.com/goingmerry/GMSingular.git", from: "0.1.0")
```
Target dependency:
```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "GMSingular", package: "GMSingular")
    ]
)
```

## API Reference

### Helper Methods
- `makeSingularConfig(...)` — Returns a configured `SingularConfig` if you want to start the SDK manually.
- `savedCustomUserId()` — Returns the stored custom user ID.
- `savedSingularDeviceId()` — Returns the stored Singular device ID.
- `savedAdaptyId()` — Returns the stored Adapty ID.
- `clearStoredAppUser()` — Wipes cached/stored user data from keychain.
- `currentAppUser()` — Returns the current `AppUserResponse` if available.

### Parameters

| Parameter | Description |
|-----------|-------------|
| `applicationId` | Your Going Merry app ID (sent as `Authorization: Bearer <id>`) |
| `customUserId` | Your app's user identifier (should match `adaptyId`) |
| `adaptyId` | The Adapty customer ID (should match `customUserId`) |
| `deviceId` | Device identifier (typically `identifierForVendor`) |
| `singularDeviceId` | Singular's device ID (auto-resolved from SDK if `nil`) |
| `forceRefresh` | Set to `true` to bypass cached data and fetch fresh from server |

### Alternative Flow
If you already have a `singularDeviceId` (cached or provided), you can call `initialize` before starting Singular; the helpers still apply the stored `customUserId`.

## Notes
- Keys are **not** hard-coded; always pass your Singular API key and secret from the app.
- A stub Singular implementation is included for macOS SwiftPM builds where the binary SDK is unavailable.
