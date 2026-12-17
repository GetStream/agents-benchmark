# Kitebase 2026 Release Notes

Chronological changelog of major Kitebase web, desktop, mobile, API, and Scribe firmware releases during 2026.

## v2026.11 — November 18, 2026

- **Granular Service Token Scopes (Business & Enterprise):** Admins can now restrict workspace service tokens to individual spaces instead of the entire workspace. Tokens created before November 18 retain workspace-wide access until rotated.
- **Scribe Firmware `v3.6`:** Adds split-screen side-by-side PDF annotation on `KS-200` (Gen 2) tablets and lowers pen-to-ink latency from 24 ms to 17 ms. Split-screen PDF annotation is not supported on `KS-100` (Gen 1) due to RAM constraints.
- **Audit Log SIEM Streaming to Google Cloud Storage:** Enterprise customers can now stream audit logs directly to a GCS bucket in addition to Datadog, Splunk HEC, and Amazon S3.

## v2026.10 — October 7, 2026

- **REST API v3 General Availability:** `/v3` endpoints are now generally available with prefixed ULID identifiers, CommonMark Markdown output, cursor pagination, and two-step multipart uploads up to 2 GB. API v2 remains supported until its June 30, 2027 shutdown.
- **Desktop Offline Pinning Expansion:** Raised the explicit offline pin ceiling on macOS and Windows desktop apps from 500 to **2,000 pages** (mobile remains at 1,000 pinned pages, plus the 500 automatically cached recent pages).
- **Bug Fix:** Fixed an issue where deleting a guest user did not immediately invalidate their active mobile push notification token (`KB-SEC-2026-09`).

## v2026.08 — August 19, 2026

- **BYOK (Bring Your Own Key) for AWS KMS (Enterprise):** Enterprise workspaces in both US-East (Virginia) and EU-Central (Frankfurt) can now wrap Data Encryption Keys with a customer-managed AWS KMS key.
- **Scribe Firmware `v3.5`:** Added WPA2-Enterprise (`EAP-TLS`) Wi-Fi support with client certificate upload over USB-C and improved battery standby drain by 18%.
- **Public Link Passwords and Expiration:** Business and Enterprise admins can now mandate an expiration date (maximum 90 days) and optional passphrase on every publicly shared page link.

## v2026.06 — June 10, 2026

- **Consolidated Organization Billing (Enterprise):** Multi-subsidiary organizations can now roll multiple isolated Kitebase workspaces under a single parent annual invoice with cost-center CSV breakdowns.
- **Microsoft Teams Rich Unfurling:** Pasting a Kitebase URL into a Teams channel now renders a permission-checked preview card with author, space name, and last-edited timestamp (Business and Enterprise).
- **Breaking Change (Webhooks):** Deprecated the legacy `X-Kitebase-Sig-V1` SHA-1 webhook signature header. All webhook consumers must verify HMAC-SHA256 via the `Kitebase-Signature` header (`t=<timestamp>,v1=<hex>`).

## v2026.04 — April 2, 2026

- **Scribe Gen 2 (`KS-200`) Launch:** Introduced the 300 PPI Carta 1300 tablet with adjustable warm/cool frontlight and 64 GB storage at $349. Discontinued new sales of Scribe Gen 1 (`KS-100`) while guaranteeing firmware updates through December 2028.
- **Scribe Firmware `v3.4`:** Added minimal captive-portal browser for hotel and airport Wi-Fi networks and improved handwriting search indexing speed by 2.5x on Team+ workspaces.
- **Confluence Importer v2:** Increased Business and Enterprise Confluence zip import limit from 1 GB to **4 GB** and added automatic inline comment author mapping by email address.

## v2026.02 — February 12, 2026

- **IP Allowlisting (Enterprise):** Admins can define up to 100 IPv4/IPv6 CIDR ranges under **Settings > Security > Network** to restrict interactive logins, REST API calls, and SCIM provisioning traffic.
- **Block-Level Conflict Reduction:** Upgraded offline sync reconciliation so edits to separate paragraphs on the same page merge automatically without triggering `KB-409`.
- **WebAuthn Passkeys for 2FA:** Added FIDO2/WebAuthn hardware keys and platform passkeys alongside TOTP authenticator apps on all plans, Free included.
