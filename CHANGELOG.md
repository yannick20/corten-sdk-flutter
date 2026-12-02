## 0.1.0

- Initial release of `corten_sdk_flutter`:
  - `auth`: signup, login, refresh rotation, auto-refresh mutex on 401, logout / logoutAll, sessions, change/forgot/reset password, OAuth (Google, Apple, GitHub), `onAuthStateChange` stream
  - `db`: JSONB collection CRUD, chainable query builder (`eq`, `inList`, `lt`, `lte`, `gt`, `gte`, `contains`, `orderBy`, `limit`, `offset`), live `snapshots()` stream
  - `realtime`: multiplexed WebSocket with exponential backoff and auto re-subscribe, `presenceStream()`
  - `messaging`: conversations, messages, `markRead` / `listReceipts`, `presence`, live `conversationMessages()` and `conversationReceipts()` streams
  - `push`: `register`, `unregister`, `send` (Cloud / Enterprise)
  - `storage`: encrypted multipart upload, decrypted download (Bearer or signed HMAC token), `resolveSignedUrl`, `delete`
