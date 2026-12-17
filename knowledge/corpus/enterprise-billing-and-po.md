# Enterprise Billing, Purchase Orders, and Subsidiary Invoicing

This guide covers commercial invoicing options for Business annual contracts (25+ seats or $5,000+ annual spend) and Enterprise agreements (minimum 50 seats). Standard self-serve monthly plans pay by card or PayPal.

## Wire Transfers, ACH, and Net Payment Terms

Workspaces on an annual Enterprise plan or an annual Business plan with at least 25 paid seats may pay by invoice via ACH (US), SEPA bank transfer (EU), Faster Payments / BACS (UK), or international SWIFT wire. Standard payment terms are **Net 30** from the invoice issue date. Net 45 and Net 60 terms require Enterprise legal sign-off and an annual contract value above $50,000.

Invoices paid by bank transfer must include the 10-character invoice reference code (for example `INV-849201`) in the wire memo so automated reconciliation credits the workspace. Unmatched wires are held in suspense and take up to 5 business days for manual matching by accounts receivable (`ar@kitebase.example`).

Late invoices incur a 1.5% monthly finance charge after 15 days past due. Workspaces on invoiced contracts do not automatically enter read-only mode on day 8 like card subscriptions; instead, an account executive notifies the billing contact at 30 days overdue and service suspension requires written notice 10 business days in advance.

## Purchase Orders (PO)

Customers whose procurement process requires a Purchase Order number can attach a PO number under **Settings > Billing > Billing details** before renewal, or send the executed PDF PO to `billing@kitebase.example`.

- A PO number added before an invoice is generated prints in the upper-right header of the PDF invoice.
- Past invoices are never edited retroactively, even to add a missing PO number; if procurement rejects an invoice lacking a PO, accounts receivable issues a credit memo and a replacement invoice with a new invoice number.
- Blanket POs covering an entire fiscal year are supported; Kitebase draws down true-up seat invoices against the same PO reference until the ceiling is reached.

## Consolidated Invoicing Across Subsidiaries and Workspaces

Large organizations operating multiple business units, regional offices, or acquired subsidiaries often maintain separate Kitebase workspaces for data isolation while wanting a single bill.

Enterprise agreements support **Consolidated Organization Billing**:

- One designated **Parent Billing Entity** receives a single consolidated annual invoice and quarterly seat true-up statement covering all linked child workspaces.
- Each subsidiary workspace keeps its own spaces, SSO configuration, data residency region, and member directory, while seat counts roll up into the parent contract's volume discount tier.
- Cost-center breakdown: every consolidated invoice includes an attached CSV schedule grouping active seats by workspace ID, subsidiary legal entity, and optional department tag so finance teams can allocate internal chargebacks.
- Multi-currency restriction: all child workspaces rolled under one consolidated invoice must settle in the parent entity's contract currency (USD, EUR, or GBP). If a European subsidiary must be invoiced in EUR separately from a US parent billed in USD, it requires a separate order form under the same Master Services Agreement (MSA).

## Mid-Term Seat True-Ups

Enterprise contracts include an annual committed seat floor (minimum 50 seats). Workspaces can add members above the committed floor without blocking onboarding.

- Kitebase audits active paid seats at the end of each calendar quarter (March 31, June 30, September 30, December 31).
- Seats above the committed count are billed at the contracted unit rate, prorated for the remaining months of the annual term, on a quarterly true-up invoice with Net 30 terms.
- Once added via true-up, the new seat count becomes the floor for the remainder of the current annual term; seat reductions take effect only at the next annual renewal with 30 days written notice.
- Deactivated members stop counting toward the quarterly true-up immediately after deactivation, whereas guests never count as paid seats.

## W-9, W-8BEN-E, and Vendor Onboarding Forms

Kitebase, Inc. is a Delaware C-corporation headquartered in Portland, Oregon. Download our signed W-9, Certificate of Insurance (COI), and ACH/wire banking remittance letter directly from **Settings > Billing > Vendor documents** or request custom vendor portal registration (Ariba, Coupa, Tipalti) through your customer success manager.
