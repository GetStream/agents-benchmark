# SCIM Provisioning Runbook (Enterprise)

SCIM 2.0 user and group provisioning is available exclusively on the **Enterprise** plan and supports **Okta** and **Microsoft Entra ID** (formerly Azure AD). Workspaces must first verify at least one email domain and enable SAML SSO before activating SCIM.

## Initial Configuration

1. Open **Settings > Security > SCIM Provisioning** as a workspace owner or admin.
2. Click **Generate SCIM Token**. Copy the bearer token immediately; Kitebase displays it only once and stores a SHA-256 hash.
3. Copy your workspace's base URL: `https://api.kitebase.example/scim/v2/<workspace_id>`.
4. In Okta (**Applications > Kitebase > Provisioning > Integration**) or Entra ID (**Enterprise Applications > Kitebase > Provisioning**), paste the tenant URL and secret token, then click **Test Connection**.

SCIM bearer tokens do not expire automatically, but Kitebase recommends rotating them every 180 days. During rotation, **Generate Secondary Token** allows both the old and new tokens to remain valid concurrently for up to 7 days so directory syncs never drop.

## Supported SCIM Operations and Attribute Mapping

Kitebase implements RFC 7643/7644 `/Users` and `/Groups` endpoints:

| SCIM Attribute | Kitebase Field | Behavior |
| --- | --- | --- |
| `userName` | Primary login email | Must belong to a verified SSO domain; changing it updates the member's login email without sending a confirmation email |
| `name.givenName` / `name.familyName` | Display name | Overwrites user-edited profile name on every sync cycle |
| `active` | Member status | Setting `active: false` immediately revokes all web/desktop/mobile sessions, personal API tokens, and Scribe pairings |
| `urn:ietf:params:scim:schemas:extension:enterprise:2.0:User:department` | Cost-center / department tag | Used in Consolidated Organization Billing CSV chargeback reports |
| `groups` | Kitebase Teams / Space access groups | Synced groups can be assigned to Spaces with Viewer, Editor, or Space Admin permissions |

### Deprovisioning and Page Ownership

When a user is unassigned in Okta or Entra ID (`PATCH /Users/{id}` with `active: false`), Kitebase deactivates the member within seconds:

- Active browser, desktop, mobile, and Scribe tablet sessions are terminated immediately.
- Personal API tokens created by that member stop working immediately (`ERR_TOKEN_REVOKED`).
- All pages, spaces, and comments created by the deactivated user **remain intact**; nothing is deleted.
- The user's seat stops counting toward the next quarterly Enterprise seat true-up.
- If the user is later re-assigned in the IdP (`active: true`), their original account and authorship history are restored automatically without creating a duplicate profile.

Note that SCIM never creates or removes **Owner** roles automatically to prevent accidental lockout. Owners must still be promoted or demoted manually inside Kitebase under **Settings > Members**.

## Group Push and Nested Groups

- Okta Push Groups and Entra ID Security Groups map 1:1 to Kitebase Groups under **Settings > Groups**.
- Maximum synced groups per workspace: **500 groups**, up to **10,000 members** per group.
- Nested groups are flattened by Entra ID before delivery; Okta Push Groups do not support nested groups natively, so push leaf groups directly.
- Renaming a group in the IdP updates its name in Kitebase while preserving all Space permission assignments.

## SCIM Error Codes and Troubleshooting

| Error Code | HTTP Status | Cause | Resolution |
| --- | --- | --- | --- |
| `ERR_SCIM_401` | 401 | Invalid, revoked, or malformed SCIM bearer token | Verify token has no trailing whitespace or rotate token in Settings > Security > SCIM |
| `ERR_SCIM_403_IP` | 403 | IdP outbound IP not in workspace IP Allowlist | Add Okta or Microsoft Entra ID published provisioning CIDR ranges to Settings > Security > Network |
| `ERR_SCIM_409_DOMAIN` | 409 | User's `userName` email domain is not verified for this workspace | Verify the domain via DNS TXT record under Settings > Security > SSO first |
| `ERR_SCIM_412` | 412 | Attempted to deactivate the sole remaining workspace Owner | Promote another member to Owner in Kitebase before deprovisioning this user in the IdP |
| `ERR_SCIM_422_EMAIL` | 422 | Email address already belongs to a Guest or deactivated conflict with different `externalId` | Convert or remove the existing guest account first, or reconcile `externalId` via Support |
| `ERR_SCIM_429` | 429 | Exceeded SCIM provisioning rate limit (300 requests/minute per workspace) | IdP retries automatically with exponential backoff; stagger initial bulk imports above 5,000 users |
