# Configuration

[Base.xcconfig](../Configuration/Base.xcconfig) loads Demo.xcconfig and then an optional ignored Local.xcconfig. The default ServiceURL is https://demo.invalid. The client creates a synthetic session on first launch. External links, media and university integrations may still use the network. Avoid entering real credentials into a test build.

All forks use the single service operated by the BonchHub project. Request a separate client key and the service address from the project owner. Copy Configuration/Local.xcconfig.example to Configuration/Local.xcconfig and set SERVICE_URL, SERVICE_HEADER_NAME and SERVICE_HEADER_VALUE locally. Use the escaped slash syntax shown in the example and an HTTPS origin without a trailing slash. Bundle values are public. Never put private credentials in build settings.

**Fork authors can read the university passwords that users enter in their builds and are responsible for protecting them.** Do not log passwords or send them to analytics or crash reporting services. Only install builds from authors you trust.

With a configured server, open Profile and sign in with university credentials using the login form. Check the server address in section 2 of the terms before submitting. The client posts login, password, device_label and platform to `/auth/lk/login`, without a bearer token. A successful response supplies the account ID and bearer session. The app saves the credentials in Keychain for direct university requests and clears them on logout. The server must also support `/auth/me`, `/auth/refresh` and `/auth/logout`. A 403 indicates that the server rejected the client configuration.

To install the demo on your iPhone, run `bash Scripts/device.sh com.example.bonchhub` with your own identifier. It signs a copy in `build/device` and leaves the repository unchanged.

To set up signing by hand, select your own development team and unique bundle IDs for all targets. Update the Watch companion identifier, group.org.bonchhub.community in entitlements and shared stores, and register the same App Group for the corresponding targets. Hotspot configuration and APNs require your own capabilities and provisioning. The app uses the bonchhub-demo URL scheme.
