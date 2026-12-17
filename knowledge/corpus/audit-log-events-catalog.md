# Audit Log Events Catalog

Audit logs are available on the **Business** and **Enterprise** plans. Free and Team workspaces do not record or export audit events.

## Retention and SIEM Streaming

On Business, audit events are retained for 1 year and can be exported manually as CSV or JSON Lines from **Settings > Security > Audit log**. On Enterprise, retention is configurable from 1 year up to 7 years (default 3 years), and events can be streamed in near real time (under 60 seconds latency) to Datadog, Splunk HEC, Amazon S3, or Google Cloud Storage.

Every audit log record contains `event_id`, `occurred_at`, `actor_id`, `actor_email`, `actor_ip`, `action`, `target_type`, `target_id`, and `metadata`. Streaming deliveries are signed using the same HMAC-SHA256 mechanism as workspace webhooks (`Kitebase-Signature` header).

## Complete Event Reference

| Event Code | Category | Plan | Trigger Condition | Recorded Metadata |
| --- | --- | --- | --- | --- |
| `auth.login.succeeded` | Authentication | Business+ | User signed in via password, Google, Microsoft, or SAML SSO | `auth_method`, `mfa_used`, `user_agent` |
| `auth.login.failed` | Authentication | Business+ | Invalid credentials or locked account attempt | `reason`, `attempt_count`, `locked_until` |
| `auth.logout` | Authentication | Business+ | Explicit sign-out or session expiry | `session_id`, `initiator` |
| `auth.mfa.enabled` | Authentication | Business+ | Member enrolled TOTP authenticator or WebAuthn passkey | `factor_type`, `device_label` |
| `auth.mfa.disabled` | Authentication | Business+ | Member disabled 2FA or owner forced a reset | `reset_by_owner`, `owner_id` |
| `auth.mfa.recovery_used` | Authentication | Business+ | Member consumed one of their 10 recovery codes | `remaining_codes` |
| `auth.password.changed` | Authentication | Business+ | User updated password or completed reset link | `via_reset_link` |
| `auth.sso.configured` | Security | Business+ | Admin saved or modified SAML 2.0 metadata | `idp_vendor`, `domain`, `enforced` |
| `auth.sso.enforced` | Security | Business+ | Admin toggled mandatory SSO for verified domains | `domain`, `exempt_owners` |
| `auth.session.revoked` | Security | Business+ | Admin terminated active sessions for a member | `revoked_count`, `target_user_id` |
| `member.invited` | Membership | Business+ | Admin sent workspace invitation | `invitee_email`, `assigned_role` |
| `member.joined` | Membership | Business+ | Invitee accepted invitation or JIT-provisioned via SSO | `provisioning_source`, `role` |
| `member.role_changed` | Membership | Business+ | Owner or admin changed a member's workspace role | `old_role`, `new_role` |
| `member.deactivated` | Membership | Business+ | Member deactivated manually or via SCIM | `source`, `pages_retained` |
| `member.reactivated` | Membership | Business+ | Previously deactivated member restored | `restored_by` |
| `guest.added` | Membership | Business+ | Guest granted access to one or more pages or spaces | `guest_email`, `scope_ids` |
| `guest.removed` | Membership | Business+ | Guest revoked from workspace | `removed_by`, `reason` |
| `scim.token.created` | Provisioning | Enterprise | Admin generated a SCIM bearer token | `token_prefix`, `idp_hint` |
| `scim.token.rotated` | Provisioning | Enterprise | Admin rotated active SCIM directory token | `old_prefix`, `new_prefix` |
| `scim.group.synced` | Provisioning | Enterprise | Directory pushed group membership delta | `group_name`, `added`, `removed` |
| `scim.sync.failed` | Provisioning | Enterprise | SCIM payload rejected due to schema or seat limit | `error_code`, `external_id` |
| `space.created` | Content | Business+ | Member created a new space | `space_id`, `visibility` |
| `space.visibility_changed` | Content | Business+ | Space switched between open, closed, and secret | `old_visibility`, `new_visibility` |
| `space.archived` | Content | Business+ | Admin archived a space | `space_id`, `page_count` |
| `page.created` | Content | Business+ | Member created a new page | `page_id`, `space_id` |
| `page.deleted` | Content | Business+ | Page moved to trash | `page_id`, `purge_after_days` |
| `page.purged` | Content | Business+ | Page permanently erased from trash | `page_id`, `purged_by` |
| `page.restored` | Content | Business+ | Page restored from trash or prior revision | `page_id`, `revision_restored` |
| `page.public_link_enabled` | Sharing | Business+ | Member enabled public web link on a page | `page_id`, `expires_at`, `password_protected` |
| `page.public_link_revoked` | Sharing | Business+ | Member or admin disabled public sharing link | `page_id`, `revoked_by` |
| `page.permission_changed` | Sharing | Business+ | Page restriction list updated | `page_id`, `mode`, `principal_count` |
| `export.workspace_started` | Data | Business+ | Owner or admin initiated full workspace export | `format`, `include_attachments` |
| `export.workspace_downloaded` | Data | Business+ | Export zip archive downloaded from emailed link | `export_id`, `bytes` |
| `export.page_downloaded` | Data | Business+ | Single page exported as Markdown, HTML, or PDF | `page_id`, `format` |
| `api.token_created` | API | Business+ | Personal or service API token created | `token_type`, `scopes`, `expires_at` |
| `api.token_revoked` | API | Business+ | API token revoked by owner or admin | `token_prefix`, `revoked_by` |
| `webhook.created` | API | Business+ | Workspace webhook endpoint registered | `webhook_id`, `target_host`, `events` |
| `webhook.disabled` | API | Business+ | Webhook manually disabled or auto-paused after 100 consecutive failures | `webhook_id`, `reason` |
| `billing.plan_changed` | Billing | Business+ | Owner upgraded, downgraded, or canceled plan | `old_plan`, `new_plan`, `billing_cycle` |
| `billing.payment_method_updated` | Billing | Business+ | Owner or billing admin updated card or ACH mandate | `payment_type`, `last4` |
| `billing.invoice_paid` | Billing | Business+ | Invoice settled successfully | `invoice_id`, `amount_cents`, `currency` |
| `security.byok_rotated` | Security | Enterprise | Customer-managed KMS key rotated for workspace | `key_arn`, `rotation_version` |
| `security.ip_allowlist_updated` | Security | Enterprise | Admin modified workspace CIDR allowlist | `cidr_count`, `enforced_for_api` |
| `security.siem_configured` | Security | Enterprise | Admin connected or edited SIEM stream destination | `destination`, `format` |
| `workspace.deletion_requested` | Governance | Business+ | Owner scheduled workspace deletion (30-day grace) | `scheduled_purge_at`, `requested_by` |
| `workspace.deletion_canceled` | Governance | Business+ | Owner canceled pending workspace deletion | `canceled_by` |

## Filtering and Querying via API

Enterprise workspaces can query audit logs programmatically via `GET /v3/audit-logs` with filters `action`, `actor_email`, `from`, `to`, and `category`. Queries spanning more than 31 days must be split into 31-day windows or exported asynchronously via `POST /v3/audit-logs/exports`.
