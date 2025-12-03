# GMSingular

Lightweight wrapper to initialize Singular SDK, manage a Going Merry app user, and persist identifiers via the keychain.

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

## Usage

### 1) Start Singular
Start the Singular SDK with your keys. `startSingularSession` mirrors the sample you shared (ATT wait, SKAdNetwork, conversion callbacks, `app_open` event).
```swift
import GMSingular
import Singular

func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
) -> Bool {
    GMSingularClient.shared.startSingularSession(
        singularApiKey: "<your-singular-api-key>",
        singularSecret: "<your-singular-secret>",
        userActivity: nil, // or from a scene connection / universal link
        customerUserId: currentUserId
    )
    // ...
    return true
}
```

### 2) Initialize the app user
Call after Singular is started so `Singular.singularID()` can be used if you do not have a cached or provided device id.
```swift
Task {
    _ = try? await GMSingularClient.shared.initialize(
        applicationId: "<gm-app-id>",
        customUserId: currentUserId,
    adaptyId: currentAdaptyId,
    deviceId: UIDevice.current.identifierForVendor?.uuidString ?? "",
    singularDeviceId: nil, // let the SDK value resolve
    appStoreCountry: Locale.current.region?.identifier,
    appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
    iosVersion: nil,
    forceRefresh: false
    )
}
```
- The `applicationId` you pass is sent as `Authorization: Bearer <id>`; it is no longer included in the JSON body.

### Start-order guidance
- Default: **start Singular first**, then call `initialize` so the Singular SDK can provide `singularID()`.
- If you already have a `singularDeviceId` (cached or provided), you can call `initialize` first and then `startSingularSession`; the start helper will still apply the stored `customUserId`.

### Reuse helpers
- `makeSingularConfig(...)` returns a configured `SingularConfig` if you want to start the SDK manually.
- `savedCustomUserId()`, `savedSingularDeviceId()`, `savedAdaptyId()` expose stored values.
- `clearStoredAppUser()` wipes cached/stored user data.

## Notes
- Keys are **not** hard-coded; always pass your Singular API key and secret from the app.
- A stub Singular implementation is included for macOS SwiftPM builds where the binary SDK is unavailable.
