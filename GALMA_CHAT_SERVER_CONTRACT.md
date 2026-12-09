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


## Message interaction model (prepared for the next client iteration)

The message envelope may additionally contain:

- `replyToId`: stable ID of the message being replied to; null when not a reply.
- `reactions`: object keyed by approved reaction code. Each value contains a count and, when authorized, the stable player IDs who reacted. Clients must not trust client-supplied counts.
- `pinnedAt`: server timestamp when pinned; null when not pinned.
- `pinnedBy`: stable moderator/player ID authorized to pin; null when not pinned.
- `editedAt`: server timestamp for an edited message, if editing is enabled later.

The server must preserve these fields when returning history and when broadcasting `message.created` or `message.updated`.

## Additional realtime event payloads

- `message.reaction`: `{ messageId, reactionCode, actorId, active, counts }`. The server validates allowed reaction codes and calculates counts.
- `message.pinned`: `{ messageId, pinned, pinnedAt, pinnedBy }`. Only authorized roles may pin or unpin.
- `typing.started` / `typing.stopped`: `{ channel, conversationId?, playerId, expiresAt }`. Typing state is ephemeral, rate-limited, and must expire automatically even if a client disconnects.
- `message.read`: `{ channel, conversationId?, playerId, lastReadMessageId, readAt }`.
- `history.page`: server response containing ordered canonical messages and an opaque `nextCursor`; clients must not assume local storage is the complete history.
- `presence.changed`: `{ playerId, status, lastSeenAt }`; presence is server-derived from authenticated heartbeats, not a client assertion.

## Client operations to expose through the chat adapter

The existing `publish(message)` and `subscribe(handler)` methods remain required and backward-compatible. The production adapter should additionally implement:

- `loadHistory({ channel, conversationId?, before?, limit })`
- `setReaction({ messageId, reactionCode, active })`
- `setPinned({ messageId, pinned })`
- `setTyping({ channel, conversationId?, active })`
- `markRead({ channel, conversationId?, lastReadMessageId })`
- `searchMessages({ channel, conversationId?, query, before?, limit })`

These methods return server-confirmed results. The client may show optimistic feedback, but must reconcile it with the canonical response and roll back failed operations. Search must be scoped to conversations the authenticated player is allowed to read.

## UX behavior and acceptance criteria

- Reply: show a compact quoted preview linked to the original message; if the original is outside the loaded page, offer to load/jump to it.
- Reactions: use a small restrained set of reactions; one player's active reaction per code per message; allow toggling it off.
- Pinning: show one compact pinned-message strip above the conversation; only server-authorized roles see working pin controls.
- Search: search the server history, not only the messages currently loaded in the browser; highlight matches and support opening the matching message in context.
- Typing: show a short-lived “печатает…” indicator for other participants only; never persist typing events in message history.
- Mobile: all controls must remain usable in Safari without horizontal overflow; message actions should not cover the text or the composer.
- Offline/local prototype: local previews may be used for layout testing, but must be clearly treated as device-local and must not imply cross-player delivery.

## Privacy and abuse controls

- Enforce per-player rate limits for typing and reactions.
- Validate reply targets and pin permissions on the server.
- Search results must never cross private-conversation membership boundaries.
- Do not expose private message text in presence, typing, or push payloads.
- Keep the 30-day private-message retention rule authoritative on the server.
