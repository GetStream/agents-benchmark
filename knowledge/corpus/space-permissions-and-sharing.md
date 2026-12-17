# Space Permissions, Inheritance, and Public Sharing

Kitebase organizes pages inside **Spaces**. Access control follows a predictable inheritance model from workspace role down to space visibility and per-page restrictions.

## Space Visibility Levels

Every space has one of three visibility modes set by a Space Admin or Workspace Admin:

1. **Open space:** Visible and searchable by every workspace Member. Any Member can join and create or edit pages unless the space is marked read-only for non-admins. Guests never see Open spaces automatically.
2. **Closed space:** Space title and description appear in the Space Directory, and Members can click **Request access**, but pages inside are hidden from search and browsing until a Space Admin approves them.
3. **Secret space:** Completely hidden from the Space Directory, search, and API listings for anyone not explicitly added as a space member (including Workspace Admins unless they use Enterprise Compliance Audit Override, which logs an immutable `space.admin_override` audit event).

## Page-Level Restrictions and Inheritance

By default, every page inherits the permissions of its parent page or space. A Space Admin or page creator can narrow access on a specific page using **Share > Restrict page**:

- **Inherit from parent (default):** Everyone who can access the parent page gets the same access level (Viewer, Commenter, or Editor).
- **View-only lock:** Everyone in the space can still read and comment, but only explicitly listed editors or groups can modify the page.
- **Private / Restricted subtree:** Only explicitly listed members, guests, or synced groups can view or edit the page—**and all child pages beneath it automatically inherit the restriction**. A child page can further narrow access, but can never widen access beyond its parent page's restriction.

### Guests vs Members Permission Matrix

| Capability | Workspace Owner / Admin | Member | Guest |
| --- | --- | --- | --- |
| Browse Open spaces | Yes | Yes | No |
| Access explicitly shared pages/spaces | Yes | Yes | Yes |
| Edit pages where granted Editor access | Yes | Yes | Yes |
| Create new spaces | Yes | Yes (unless restricted by Admin) | No |
| Invite other members or guests | Yes | No | No |
| Mention users in comments (`@name`) | Anyone in workspace | Anyone in workspace | Only people who share the same space/page |
| Export full workspace | Yes | No | No |
| Export single accessible page | Yes | Yes | Yes (unless disabled on Business/Enterprise) |
| Counts as a paid seat | Yes | Yes | No (Free: 0, Team: 10, Business: 100, Enterprise: unlimited) |

## Public Web Links

Pages can be published as read-only web links (`kitebase.example/p/<slug>`) so external readers without a Kitebase account can view them.

- **Free and Team:** Public links are read-only, never indexed by search engines (`noindex, nofollow` meta tag), and have no expiration or password options. Workspace admins can disable public links globally under **Settings > Security > Sharing**.
- **Business and Enterprise:** Adds optional **link expiration** (1 day to 365 days; admins can enforce a mandatory ceiling such as 30 or 90 days), optional **passphrase protection**, and the option to **disable file downloads / single-page PDF export** for anonymous viewers and guests.
- **Subpage sharing:** Toggling **Include child pages** publishes the entire subtree under that link, automatically skipping any child page that has its own private restriction.
- Revoking a public link invalidates the URL immediately (within 30 seconds across CDN edge caches) and returns HTTP `404`.
