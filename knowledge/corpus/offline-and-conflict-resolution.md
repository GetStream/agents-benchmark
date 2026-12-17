# Offline Mode, Local Caching, and Conflict Resolution

Kitebase's desktop (macOS, Windows) and mobile (iOS, Android) apps support full offline reading and editing so teams can work on flights, trains, or unreliable networks without losing changes. The web app requires an active connection for initial load and queues brief disconnects of up to 5 minutes in browser IndexedDB.

## How the Local Cache Works

On desktop and mobile, Kitebase maintains an encrypted local SQLite database containing:

- The **500 most recently opened pages** in your workspace, including inline images under 10 MB and comments.
- Any spaces or specific pages you explicitly pinned for offline access via **Page menu (...) > Make available offline** (up to 2,000 pinned pages on desktop and 1,000 on mobile).
- Search index tokens for cached pages so quick-switcher (`Cmd+K` / `Ctrl+K`) and full-text search continue working without internet access.

Large binary attachments (PDFs, videos, ZIP archives over 10 MB) are not pre-cached automatically unless you tap **Download for offline** on the attachment card.

When your workspace uses SAML SSO with a short session TTL (for example 8 hours), offline reading remains available while the app stays open, but queued edits cannot upload once the session expires until you sign back in online. Offline edits are never discarded on session expiry.

## Airplane and Disconnected Editing Workflow

When the app detects loss of connectivity, the status indicator in the bottom-left corner turns into a **grey cloud**. You can:

- Edit existing cached pages, reorder blocks, check off tasks, and draft new pages inside cached spaces.
- Add comments to cached pages (comments are queued and stamped with their local creation time, then ordered chronologically on sync).
- Attach local files (queued up to 250 MB total pending upload queue; larger files wait until you are back online).

Actions that require a live server and are disabled while disconnected: changing space permissions, inviting or removing workspace members, exporting a full workspace zip, running `/kitebase` Slack commands, and viewing page revision history older than the locally cached snapshot.

## Automatic Merge and `KB-409` Edit Conflicts

When connectivity returns, Kitebase replays queued operations in order.

- **Different paragraphs or blocks:** If Alice edited paragraph 1 while offline and Bob edited paragraph 4 online, Kitebase automatically merges both changes cleanly using block-level operational transforms without showing a conflict.
- **Same paragraph edited concurrently:** If two people modified the exact same paragraph or table cell while one or both were offline, Kitebase refuses to silently overwrite either person's work. Both versions are preserved on the page and the desktop or mobile app displays a yellow conflict banner labeled **`KB-409`**.

### Resolving a `KB-409` Conflict Banner

1. Open the flagged page; conflicted paragraphs appear side-by-side (desktop) or stacked (mobile) as **Your offline version** and **Latest server version**.
2. Choose **Keep mine**, **Keep server**, or **Keep both** (which inserts both paragraphs sequentially so you can combine sentences manually).
3. Click **Mark resolved**. Until resolved, the page remains readable and editable by everyone, and the unresolved conflict badge stays visible in the space sidebar.

## Recovering Stuck Sync Queues

If the bottom-left cloud turns **red**, the last sync attempt encountered a non-transient error (such as a revoked permission on a page you edited offline, a workspace storage limit `KB-507`, or a corrupted local write-ahead log).

1. Click the red cloud icon to inspect the pending mutation queue; each failed item lists the page title and exact error code.
2. For `KB-403` (lost access while offline), click **Save copy to My Private Space** to rescue your offline draft before dismissing the failed sync item.
3. For transient network stalls where the queue stays stuck in "Syncing...", use **Help > Force sync** on desktop or pull down twice on the space list on mobile.
4. Never reinstall the app or clear app data while the red cloud shows pending local edits—doing so erases the unuploaded SQLite mutation queue. Export your local drafts first via **Help > Export unsynced drafts (.md)**, then sign out and back in.
