# Webhooks Delivery, Verification, and Payload Guide

Workspace admins on **Team**, **Business**, and **Enterprise** plans can register up to **20 webhook endpoints** under **Settings > Integrations > Webhooks** (or via `POST /v3/webhooks`) to receive real-time HTTP `POST` notifications when content or membership changes.

## Subscribable Event Types

- `page.created`, `page.updated`, `page.deleted`, `page.restored`
- `comment.created`, `comment.resolved`, `comment.deleted`
- `space.created`, `space.archived`
- `member.joined`, `member.deactivated` (Business and Enterprise only)

High-frequency typing edits on a page are debounced into a single `page.updated` event emitted 30 seconds after the last keystroke, or immediately when a user clicks **Publish changes**.

## Request Headers and HMAC-SHA256 Verification

Every webhook delivery uses HTTPS (`TLS 1.2+` with a valid public CA certificate; self-signed certificates and private RFC 1918 IP addresses are rejected) and includes these headers:

- `Kitebase-Event`: Event type name, e.g. `page.updated`
- `Kitebase-Delivery-Id`: Unique ULID for idempotent deduplication (stays identical across retries of the same event)
- `Kitebase-Signature`: Timestamped HMAC-SHA256 signature in the format `t=<unix_seconds>,v1=<hex_digest>`

Compute the expected signature over the exact raw UTF-8 request body concatenated with the timestamp (`<t>.<raw_body>`) using your endpoint's signing secret (`whsec_...`):

```go
func verifySignature(secret, header string, rawBody []byte, now time.Time) bool {
    parts := parseHeader(header) // extracts t and v1
    ts, err := strconv.ParseInt(parts["t"], 10, 64)
    if err != nil || abs(now.Unix()-ts) > 300 {
        return false // reject replays older than 5 minutes
    }
    mac := hmac.New(sha256.New, []byte(secret))
    mac.Write([]byte(parts["t"] + "."))
    mac.Write(rawBody)
    expected := hex.EncodeToString(mac.Sum(nil))
    return hmac.Equal([]byte(expected), []byte(parts["v1"]))
}
```

Reject any request whose timestamp `t` differs from your server clock by more than **300 seconds (5 minutes)** to prevent replay attacks. The legacy `X-Kitebase-Sig-V1` SHA-1 header was deprecated in June 2026 and is no longer sent to newly registered webhooks.

## Timeouts, Retries, and Automatic Pausing

Your endpoint must return any HTTP `2xx` status code within **10 seconds** (connect timeout 3 seconds, total read timeout 10 seconds). Redirects (`301`, `302`, `307`) are not followed and count as delivery failures.

Failed deliveries (network errors, timeouts, or non-2xx responses) are retried **5 times over 24 hours** using exponential backoff:

| Attempt | Delay After Previous Failure | Cumulative Elapsed Time |
| --- | --- | --- |
| Retry 1 | 1 minute | 1 minute |
| Retry 2 | 15 minutes | 16 minutes |
| Retry 3 | 1 hour | 1 hour 16 minutes |
| Retry 4 | 6 hours | 7 hours 16 minutes |
| Retry 5 | 16 hours 44 minutes | 24 hours |

If an endpoint logs **100 consecutive failed deliveries** (across any mix of events) without a single `2xx` response, Kitebase automatically pauses the webhook, emails all workspace admins, and records a `webhook.disabled` audit event. Admins can inspect the last 50 delivery logs (status code, latency, truncated response body) and re-enable the endpoint after fixing the receiver.

## Webhook Delivery Error Codes

| Delivery Error | Meaning | Recommended Action |
| --- | --- | --- |
| `ERR_HOOK_400` | Receiver returned 4xx (except 429) | Check payload schema handling and `Kitebase-Signature` verification |
| `ERR_HOOK_429` | Receiver rate-limited Kitebase delivery worker | Return 200 immediately and enqueue event processing asynchronously |
| `ERR_HOOK_502` | Receiver returned 5xx or upstream gateway error | Retried automatically across the 5-attempt schedule |
| `ERR_HOOK_TIMEOUT` | Endpoint did not return response headers within 10 seconds | Offload work to a background queue before replying `202 Accepted` |
| `ERR_HOOK_TLS` | Invalid, expired, or self-signed TLS certificate | Install a valid certificate from a public CA (Let's Encrypt, DigiCert, etc.) |
| `ERR_HOOK_SSRF` | Destination hostname resolved to a private/loopback IP range | Host webhook receiver on a public internet-routable address |
