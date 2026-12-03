# API and webhooks

- The REST API is available on Team, Business and Enterprise. Free has no API access.
- Members create personal API tokens under Profile > API tokens. A token has the same access as its member.
- Rate limits per token: 100 requests per minute on Team, 600 on Business, 1,200 on Enterprise. Going over returns HTTP 429 with a `Retry-After` header.
- Webhooks: admins register up to 20 webhook URLs per workspace for page and comment events. Each delivery is signed with HMAC-SHA256 in the `Kitebase-Signature` header. A failed delivery is retried 5 times over 24 hours.
- API reference: developers.kitebase.example.
