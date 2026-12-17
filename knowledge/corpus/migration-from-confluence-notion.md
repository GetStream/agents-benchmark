# Migrating from Confluence, Notion, and Markdown Folders

Workspace owners and admins can perform a one-time import of existing documentation under **Settings > Import**. There is no continuous two-way sync with Confluence or Notion.

## Confluence Cloud and Data Center Imports

Export a space from Confluence as **HTML (Full Export ZIP)** or **XML Space Export** (Confluence Cloud and Confluence Server/Data Center 7.x and 8.x are supported). Upload the zip archive under **Settings > Import > Confluence**.

### Limits and Processing Times

- Maximum single zip upload size: **4 GB** on Business and Enterprise, **1 GB** on Team, and **250 MB** on Free.
- Maximum pages per import job: **10,000 pages** (split larger Confluence spaces into multiple exports by subtree).
- Typical import speed: roughly 150 pages per minute, including embedded image extraction and link rewriting. The admin receives an email summary with a downloadable CSV of skipped macros or broken attachments once complete.

### How Confluence Elements Map to Kitebase

| Confluence Feature | Kitebase Equivalent | Caveats |
| --- | --- | --- |
| Page hierarchy (parent/child) | Nested pages inside a new Space | Nesting deeper than 12 levels is flattened at level 12 |
| Info / Warning / Note panels | Callout blocks | Custom CSS colors map to nearest standard palette |
| Inline comments & page comments | Imported as resolved/open comments | Original commenter mapped by email; unknown emails attributed to "Imported User" |
| Jira Issue Macro | Live Jira issue embed (Team+) | Requires connecting Jira Cloud integration first |
| Gliffy / Draw.io diagrams | Static PNG image snapshots | Source diagram XML is attached as a downloadable file |
| Dynamic SQL / third-party marketplace macros | Skipped with placeholder banner | Listed in the post-import CSV report |
| Space permissions | Not imported automatically | Imported space starts as **Closed (Admins only)** until you review access |

## Notion Workspace Imports

Export your Notion workspace as **Markdown & CSV (Include subpages, Create folders for subpages)** and upload the resulting zip under **Settings > Import > Notion**.

- Notion's trailing 32-character hex UUID suffixes on filenames and internal links are automatically stripped and rewritten to clean Kitebase page slugs and cross-links.
- Notion databases exported as CSV files become static Markdown tables (up to 500 rows per table; larger CSVs are attached as downloadable `.csv` files alongside a preview table of the first 100 rows).
- Relation, rollup, and formula columns import their computed static display values at export time; live database formulas are not supported in Kitebase.
- Notion toggle lists import as collapsible toggle blocks; synced blocks are expanded inline as independent copies on each page.

## Bulk Markdown and Git Repository Imports

Upload a `.zip` of `.md` or `.mdx` files, or connect a GitHub repository for a one-time folder import.

- YAML frontmatter keys `title`, `tags`, and `updated_at` are preserved; custom frontmatter keys are stripped.
- Relative Markdown links (`../architecture/overview.md`) and local images (`./assets/diagram.png`) are automatically resolved and uploaded as Kitebase attachments if present inside the archive.
- Duplicate titles within the same folder receive a numeric suffix (`Overview (2)`) unless disambiguated by folder hierarchy.

## Troubleshooting Failed Imports

- **`IMP-413` (Archive too large):** Re-export without large video attachments, or split the Confluence export into subtrees under the 4 GB cap.
- **`IMP-422` (Corrupt zip or unsupported encoding):** Re-archive using standard UTF-8 filenames (`zip -r`) rather than legacy Windows codepage zip tools; macOS `__MACOSX` resource forks are ignored automatically.
- **`IMP-507` (Workspace storage exceeded mid-import):** Imports abort cleanly and roll back partial pages if remaining workspace storage cannot hold the unpacked attachments. Free up trash or upgrade your plan before retrying.
