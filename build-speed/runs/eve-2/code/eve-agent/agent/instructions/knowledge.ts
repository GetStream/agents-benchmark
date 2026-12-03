import { defineInstructions } from "eve/instructions";
import doc0 from "../../knowledge/account-password-and-login.md?raw";
import doc1 from "../../knowledge/account-two-factor.md?raw";
import doc2 from "../../knowledge/api-and-webhooks.md?raw";
import doc3 from "../../knowledge/billing-cycles-and-invoices.md?raw";
import doc4 from "../../knowledge/changing-or-canceling-plan.md?raw";
import doc5 from "../../knowledge/company-overview.md?raw";
import doc6 from "../../knowledge/deleting-workspace-and-data-export.md?raw";
import doc7 from "../../knowledge/desktop-and-mobile-apps.md?raw";
import doc8 from "../../knowledge/discounts-nonprofit-education.md?raw";
import doc9 from "../../knowledge/failed-payments.md?raw";
import doc10 from "../../knowledge/free-trial.md?raw";
import doc11 from "../../knowledge/integrations-github-jira.md?raw";
import doc12 from "../../knowledge/integrations-google-drive.md?raw";
import doc13 from "../../knowledge/integrations-slack.md?raw";
import doc14 from "../../knowledge/order-tracking.md?raw";
import doc15 from "../../knowledge/payment-methods.md?raw";
import doc16 from "../../knowledge/plan-business.md?raw";
import doc17 from "../../knowledge/plan-enterprise.md?raw";
import doc18 from "../../knowledge/plan-free.md?raw";
import doc19 from "../../knowledge/plan-team.md?raw";
import doc20 from "../../knowledge/plans-overview.md?raw";
import doc21 from "../../knowledge/returns-and-warranty.md?raw";
import doc22 from "../../knowledge/scribe-tablet.md?raw";
import doc23 from "../../knowledge/seats-and-proration.md?raw";
import doc24 from "../../knowledge/security-and-compliance.md?raw";
import doc25 from "../../knowledge/shipping.md?raw";
import doc26 from "../../knowledge/sso-and-scim.md?raw";
import doc27 from "../../knowledge/storage-and-file-limits.md?raw";
import doc28 from "../../knowledge/support-hours-and-sla.md?raw";
import doc29 from "../../knowledge/taxes-and-vat.md?raw";
import doc30 from "../../knowledge/troubleshooting-error-codes.md?raw";
import doc31 from "../../knowledge/troubleshooting-sync.md?raw";
import doc32 from "../../knowledge/workspace-roles.md?raw";

const docs: Array<[string, string]> = [
  ["account-password-and-login.md", doc0],
  ["account-two-factor.md", doc1],
  ["api-and-webhooks.md", doc2],
  ["billing-cycles-and-invoices.md", doc3],
  ["changing-or-canceling-plan.md", doc4],
  ["company-overview.md", doc5],
  ["deleting-workspace-and-data-export.md", doc6],
  ["desktop-and-mobile-apps.md", doc7],
  ["discounts-nonprofit-education.md", doc8],
  ["failed-payments.md", doc9],
  ["free-trial.md", doc10],
  ["integrations-github-jira.md", doc11],
  ["integrations-google-drive.md", doc12],
  ["integrations-slack.md", doc13],
  ["order-tracking.md", doc14],
  ["payment-methods.md", doc15],
  ["plan-business.md", doc16],
  ["plan-enterprise.md", doc17],
  ["plan-free.md", doc18],
  ["plan-team.md", doc19],
  ["plans-overview.md", doc20],
  ["returns-and-warranty.md", doc21],
  ["scribe-tablet.md", doc22],
  ["seats-and-proration.md", doc23],
  ["security-and-compliance.md", doc24],
  ["shipping.md", doc25],
  ["sso-and-scim.md", doc26],
  ["storage-and-file-limits.md", doc27],
  ["support-hours-and-sla.md", doc28],
  ["taxes-and-vat.md", doc29],
  ["troubleshooting-error-codes.md", doc30],
  ["troubleshooting-sync.md", doc31],
  ["workspace-roles.md", doc32],
];

export default defineInstructions({
  content: [
    "# Knowledge base",
    "",
    "These are Kitebase's support documents. They are the only source of facts for your answers.",
    "",
    ...docs.map(([name, body]) => `<document name="${name}">\n${body.trim()}\n</document>\n`),
  ].join("\n"),
});
