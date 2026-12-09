# GALMA Club Chat — server contract

This document defines the server boundary for the current HTML client. The browser prototype may use local storage as a fallback; production messages, presence, delivery and retention must be authoritative on the server.

## Message envelope

Every message has a stable, server-issued `messageId` and these fields:

- `channel`: `lobby` or `private`
- `authorId`: stable player ID (or the reserved system author `ari` / `morty`)
- `recipientId`: required for private messages
- `text`: plain text; render escaped on the client
- `createdAt`: server timestamp in milliseconds
- `expiresAt`: server-computed timestamp for private messages; null for lobby messages
- `mentions`: stable player IDs, never nicknames alone
- `kind`: `message`, `announcement`, `event`, or another server-approved kind
- `replyToId`: optional message ID
- `reactions`: server-owned reaction summary

## Retention

- Private conversations are retained for 30 days from each message's creation time. Incoming and outgoing messages follow the same rule.
- The server expires private messages for both participants; deleting a contact must not delete the conversation early.
- The club lobby is retained indefinitely unless an authorized moderator removes a message.

## Realtime events

Use an authenticated WebSocket (or equivalent realtime channel) for:

- `message.created`
- `message.mention`
- `message.read`
- `presence.changed` / heartbeat
- `typing.started` / `typing.stopped`
- `message.reaction`
- `message.pinned`

The server resolves `@nick` input to player IDs, validates that the sender may post to the channel, and delivers mention events only to the intended player. An online client shows an in-app alert; browser push is optional and requires the player's permission.

## Ari and Morty system authors

System announcements must be created by the server with `authorId: "ari"` or `authorId: "morty"`; clients cannot impersonate either author.

- Ari: sharp humour, teasing, challenge and playful provocation.
- Morty: concise, serious, procedural and matter-of-fact.

The client exposes `window.galmaClubAnnounce(author, text, kind)` for the prototype's announcement entry point and `window.galmaSetClubChatTransport(adapter)` as the transport injection point.

## Client adapter shape

The injected adapter must provide:

- `publish(message): Promise` — submit a message; server validates and assigns canonical timestamps/IDs.
- `subscribe(handler): unsubscribe` — deliver canonical incoming message events to the client.

The client receives canonical events through `window.galmaReceiveClubMessage(message)`. Production integration should also add authenticated history loading, read receipts, online presence, typing state and push registration without changing the message rendering layer.

## Security

- Authenticate every connection and bind author identity to the session; never trust a client-supplied `authorId`.
- Enforce rate limits, message length limits, mention resolution, contact/privacy rules and moderation server-side.
- Escape message text before rendering; never render user text as HTML.
- Use server time for ordering and expiration.
