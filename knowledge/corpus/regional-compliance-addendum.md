# Regional Data Residency, Privacy Frameworks, and Cross-Border Logistics

This addendum summarizes regional legal frameworks, data hosting guarantees, and regional Scribe hardware logistics for customers outside the United States.

## EU Data Residency (Frankfurt Region)

Enterprise customers can opt into **EU Data Residency** (`eu-central-1`, Frankfurt, Germany) at workspace creation or via a scheduled region migration coordinated by their customer success manager.

What stays strictly inside the European Union for an EU-resident workspace:

- All primary PostgreSQL databases containing pages, comments, workspace settings, and user profiles.
- All full-text search indexes and Scribe handwriting recognition indexes.
- All uploaded file attachments, workspace exports, and Scribe notebook backups in object storage.
- All automated daily snapshots, point-in-time recovery logs, and audit log archives.

What may transit globally outside the EU:

- Billing metadata (company legal name, billing contact email, VAT ID, invoice totals) processed by Stripe in the US for subscription settlement.
- Transactional notification envelopes (email recipient address and subject line) routed via Postmark; workspace admins can enable **Minimal Email Notifications** under **Settings > Security** to omit page body snippets from emails so no page content leaves the EU.
- Support tickets voluntarily emailed by workspace members to `support@kitebase.example`.

## GDPR, UK GDPR, and Standard Contractual Clauses (SCCs)

Kitebase acts as a **Data Processor** under GDPR and UK GDPR; the customer workspace organization is the Data Controller.

- Execute Kitebase's pre-signed Data Processing Agreement (DPA)—incorporating the 2021 European Commission Standard Contractual Clauses (Module Two: Controller-to-Processor) and the UK International Data Transfer Addendum—online at `kitebase.example/dpa`.
- Kitebase is certified under the **EU-US Data Privacy Framework (DPF)**, the UK Extension to the EU-US DPF, and the Swiss-US DPF.
- Data Subject Access Requests (DSARs) and Right to Erasure requests can be fulfilled directly by a workspace owner using **Settings > Export** and member/workspace deletion without filing a support ticket.

## Canadian Privacy (PIPEDA) and Cross-Border Orders

Kitebase does not operate a Canadian cloud region; Canadian workspaces are hosted in US-East (Virginia) by default or EU-Central (Frankfurt) on Enterprise. Kitebase complies with PIPEDA accountability and safeguard principles through its DPA and SOC 2 Type II controls.

For Scribe hardware orders shipped to Canada:

- Shipped from the Reno, Nevada warehouse via UPS Standard ($15, 7–10 business days).
- Canadian orders are shipped **Delivered Duty Unpaid (DDU)**; customers are responsible for applicable GST/HST and brokerage fees assessed by CBSA/UPS at the border.
- Canadian hardware carries a **1-year limited warranty** (same as the US).

## European Union and United Kingdom Hardware Logistics

Scribe hardware orders to the EU and UK ship from Kitebase's fulfillment hub in **Venlo, Netherlands**:

- **European Union:** Free standard shipping via DPD on orders over EUR 100 (otherwise EUR 9), 3–5 business days. Because Venlo is inside the EU customs union, EU customers pay **zero import duties**; local VAT is collected at checkout (or reverse-charged for valid B2B EU VAT IDs).
- **United Kingdom:** GBP 12 flat-rate shipping via DHL (5–8 business days). UK orders above GBP 135 may incur UK import VAT and customs handling fees upon entry.
- **Statutory Warranty:** Both EU and UK customers receive a **2-year warranty** on Scribe hardware covering manufacturing defects (cracked glass and liquid damage remain excluded).
- Kitebase does **not** currently sell or ship Scribe hardware to Australia, Japan, Singapore, or Latin America.
