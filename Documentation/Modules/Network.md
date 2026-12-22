# Network

`APIClient` signs requests, refreshes the session and decodes errors. Each `…Service` covers one area of the API.

- **Demo comes first in every service method.** Check `DemoModeStore.isEnabled` and return sample data before building a request. Newer features use a backend protocol with a factory instead; `Feed/FeedBackend.swift` is a good example.
- **Session refresh must stay in one task.** Refresh tokens are single use. Reading the token, calling the server and storing the new session all happen inside `TokenRefreshCoordinator`. Split them, and two screens can spend the same token and sign the user out.
- **Honour the server's wait time.** Rate limits and overload arrive as `RateLimitNotice` with `retryAt`. Do not add immediate retries.
- **The access token goes only to the service host.** Never attach it to university or media URLs.
- **Never log** passwords, tokens or bodies of sign-in requests.
- **`LKSignIn.swift` does not follow redirects.** The password must not travel to another host. `Tests/LKSignInChecks.swift` covers this file and runs without the simulator.
- **`LKDirect/` reads the university account from the phone.** `LKAccess` chooses between the server and the phone. An action that must not happen twice, such as a message to a teacher, is repeated only if the server certainly did not reach the university.
- **University file links need `RemoteFileLink`.** They can be relative, HTML-escaped or contain Cyrillic.
