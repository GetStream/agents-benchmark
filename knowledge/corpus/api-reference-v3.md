# Kitebase REST API Reference (v3)

The Kitebase REST API v3 is served from `https://api.kitebase.example/v3`. It is available on the Team, Business, and Enterprise plans. Free workspaces receive HTTP `403` with error code `ERR_API_PLAN_REQUIRED` on all endpoints.

## Authentication and Personal Access Tokens

Authenticate every request with a bearer token created under **Profile > API tokens**. Workspace-wide service tokens are available on Business and Enterprise under **Settings > API > Service tokens**.

```bash
curl -H "Authorization: Bearer kb_live_9f8a7b6c5d4e" \
     -H "Kitebase-Version: 2026-09-01" \
     https://api.kitebase.example/v3/spaces
```

Service tokens can be scoped to read-only (`pages:read`, `spaces:read`, `audit:read`) or read-write (`pages:write`, `comments:write`, `members:manage`). Personal access tokens inherit the member's role and automatically expire after 90 days of inactivity unless an Enterprise admin sets a custom TTL between 7 and 365 days.

When a token is revoked, active requests fail immediately with HTTP `401` and `ERR_TOKEN_REVOKED`. Tokens cannot be rotated in place; generate a new token, update your integration, and then delete the old one.

## Pagination and Cursor Stability

List endpoints return at most 100 items per page (default 25) and use opaque cursor pagination via the `cursor` query parameter. Offset pagination was removed in v3 after being deprecated in v2.4.

```json
{
  "data": [
    {
      "id": "pg_01J9XK2M8P",
      "space_id": "sp_01H8TR4V2Q",
      "title": "Q4 Architecture Review",
      "updated_at": "2026-10-14T18:22:09Z",
      "revision": 42
    }
  ],
  "next_cursor": "eyJ2IjozLCJvZmZzZXQiOiIwMUo5WEsyTThQIn0",
  "has_more": true
}
```

Cursors remain valid for 15 minutes. If a cursor expires or points to a purged snapshot, the API responds with HTTP `410 Gone` and `ERR_CURSOR_EXPIRED`; restart traversal from the first page without a cursor.

To list only pages changed since your last sync, pass `updated_after` in RFC 3339 UTC format together with `sort=updated_at_asc`. Combining `updated_after` with `sort=title_asc` is rejected with HTTP `400` (`ERR_INVALID_SORT`).

## Rate Limits and Burst Quotas

Per-token sustained rate limits follow your workspace plan: 100 requests per minute on Team, 600 requests per minute on Business, and 1,200 requests per minute on Enterprise. In addition, every workspace shares a concurrency ceiling of 25 simultaneous in-flight write requests (`POST`, `PUT`, `PATCH`, `DELETE`) regardless of how many tokens are active.

Every response includes three rate-limit headers:

| Header | Description | Example |
| --- | --- | --- |
| `X-RateLimit-Limit` | Maximum requests allowed in the current 60-second sliding window | `600` |
| `X-RateLimit-Remaining` | Requests left before throttling starts | `412` |
| `X-RateLimit-Reset` | Unix epoch seconds when the oldest request leaves the window | `1765319420` |

Exceeding either the per-token rate limit or the workspace write concurrency ceiling returns HTTP `429` with a `Retry-After` header in integer seconds. Batch export endpoints (`/v3/exports`) have a separate limit of 5 concurrent jobs per workspace and 20 jobs per rolling 24-hour window.

## v2 to v3 Deprecations and Breaking Changes

API v2 enters maintenance mode on January 15, 2027 and will be permanently shut down on June 30, 2027. Key differences between v2 and v3:

- **Identifiers:** v2 used numeric integer page IDs (`10482`); v3 uses prefixed ULIDs (`pg_01J9XK2M8P`). Legacy numeric IDs can be resolved via `GET /v3/legacy-ids/{type}/{int_id}` until the v2 sunset date.
- **Rich text format:** v2 returned proprietary ProseMirror JSON by default. v3 returns standard CommonMark Markdown unless `Accept: application/vnd.kitebase.blocks+json` is requested.
- **Attachments:** Uploading files over 50 MB via `POST /v3/pages/{id}/attachments` now requires a two-step presigned multipart upload (`POST /v3/uploads/init` followed by `PUT` to the presigned S3/GCS URL and `POST /v3/uploads/{id}/complete`). Single-shot uploads remain capped at 50 MB even on Business and Enterprise plans, while multipart uploads support up to the 2 GB plan maximum.
- **Error envelope:** v3 replaces the top-level `error_msg` string from v2 with a structured object containing `code`, `message`, `request_id`, and `doc_url`.

## Idempotency and Optimistic Concurrency

All `POST` creation endpoints accept an `Idempotency-Key` header (up to 128 ASCII characters). Replaying the same key with an identical payload within 24 hours returns the original response with header `Idempotency-Replayed: true`. Reusing a key with a different body returns HTTP `422` (`ERR_IDEMPOTENCY_MISMATCH`).

Page updates (`PATCH /v3/pages/{id}`) support optimistic concurrency through the `If-Match` header carrying the quoted revision number (for example `If-Match: "42"`). If another collaborator saved a newer revision first, the server rejects the write with HTTP `412 Precondition Failed` (`ERR_REVISION_CONFLICT`) and includes the latest `revision` in the error details so the client can merge cleanly.
