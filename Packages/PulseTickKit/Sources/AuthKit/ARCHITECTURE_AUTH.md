# AuthKit Architecture

This document explains the architecture of the `AuthKit` module in `PulseTickKit`.

## Goals

- Provide a **single source of truth** for authentication state (user + tokens).
- Encapsulate all token logic (storage, refresh, expiration) behind a small, testable API.
- Allow the rest of the app to remain agnostic of Keychain and HTTP details.

## Public Surface

- `AuthTokens`
  - Codable, Sendable, Equatable value type containing `accessToken`, `refreshToken`, `expiresAt`.
  - Provides `isExpiredSoon` to refresh *before* the exact expiry boundary.

- `AuthUser`
  - Public user model used by the app.
  - Decoupled from wire-format DTOs.

- `TokenStore`
  - Protocol abstracting token persistence.
  - Methods: `read()`, `save(_:)`, `clear()`.

- `KeychainTokenStore`
  - Concrete `TokenStore` implementation backed by iOS Keychain.
  - Handles upsert and deletion using Security framework.

- `AuthCoordinator` (actor)
  - Central coordinator for:
    - `login(username:password:)` → returns user, persists tokens.
    - `logout()` → clears tokens (in-memory + Keychain).
    - `getTokens()` → returns current tokens snapshot.
    - `validAccessToken()` → returns a non-expired access token, performing refresh if needed.
    - `refreshAccessTokenAfterUnauthorized()` → forces refresh after a 401 from the server.

## Refresh Strategy

1. **Actor-based state**
   - `AuthCoordinator` is a Swift `actor`, so all token state is mutated on a single concurrency domain.

2. **Coalesced refresh**
   - `refreshTask: Task<Tokens, Error>?` holds the current in-flight refresh if any.
   - Multiple concurrent callers awaiting a token will:
     - return immediately if the token is still valid,
     - otherwise, await the same `refreshTask`, preventing duplicate refresh calls.

3. **Grace period**
   - `AuthTokens.isExpiredSoon` uses a small negative offset before `expiresAt` to proactively refresh.
   - This avoids race conditions around exact expiry on the server side.

4. **Persistence sync**
   - On successful refresh:
     - in-memory `tokens` is updated,
     - new tokens are saved to the `TokenStore` (Keychain).
   - On refresh failure:
     - `tokens` is cleared,
     - `TokenStore` is cleared, so the UI can redirect to login.

## Login and Bootstrap Flow

1. **Login**
   - `login(username:password:)`:
     - encodes credentials into a `LoginRequest`,
     - POSTs to `/auth/login`,
     - decodes `LoginResponse` (tokens + user),
     - constructs `AuthTokens` and saves them via `TokenStore`.

2. **Bootstrap (app launch)**
   - `AuthCoordinator` reads tokens from `TokenStore` during initialization.
   - `AppSession.bootstrap()`:
     - if no tokens → show login,
     - if tokens exist → calls `validAccessToken()`:
       - success → go to main screen,
       - failure → `logout()` and route to login.

## Usage Guidelines

- **Do not** access Keychain or tokens directly in UI or network clients.
- Always go through `AuthCoordinator` for:
  - login/logout,
  - reading tokens,
  - obtaining a valid access token.
- Keep DTOs (`AuthUserDTO`, login/refresh requests) internal to `AuthKit` to avoid leaking wire formats.

