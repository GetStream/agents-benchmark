import { defineInstructions } from "eve/instructions";
import k0 from "../knowledge/account-password-and-login.md?raw";
import k1 from "../knowledge/account-two-factor.md?raw";
import k2 from "../knowledge/api-and-webhooks.md?raw";
import k3 from "../knowledge/billing-cycles-and-invoices.md?raw";
import k4 from "../knowledge/changing-or-canceling-plan.md?raw";
import k5 from "../knowledge/company-overview.md?raw";
import k6 from "../knowledge/deleting-workspace-and-data-export.md?raw";
import k7 from "../knowledge/desktop-and-mobile-apps.md?raw";
import k8 from "../knowledge/discounts-nonprofit-education.md?raw";
import k9 from "../knowledge/failed-payments.md?raw";
import k10 from "../knowledge/free-trial.md?raw";
import k11 from "../knowledge/integrations-github-jira.md?raw";
import k12 from "../knowledge/integrations-google-drive.md?raw";
import k13 from "../knowledge/integrations-slack.md?raw";
import k14 from "../knowledge/order-tracking.md?raw";
import k15 from "../knowledge/payment-methods.md?raw";
import k16 from "../knowledge/plan-business.md?raw";
import k17 from "../knowledge/plan-enterprise.md?raw";
import k18 from "../knowledge/plan-free.md?raw";
import k19 from "../knowledge/plan-team.md?raw";
import k20 from "../knowledge/plans-overview.md?raw";
import k21 from "../knowledge/returns-and-warranty.md?raw";
import k22 from "../knowledge/scribe-tablet.md?raw";
import k23 from "../knowledge/seats-and-proration.md?raw";
import k24 from "../knowledge/security-and-compliance.md?raw";
import k25 from "../knowledge/shipping.md?raw";
import k26 from "../knowledge/sso-and-scim.md?raw";
import k27 from "../knowledge/storage-and-file-limits.md?raw";
import k28 from "../knowledge/support-hours-and-sla.md?raw";
import k29 from "../knowledge/taxes-and-vat.md?raw";
import k30 from "../knowledge/troubleshooting-error-codes.md?raw";
import k31 from "../knowledge/troubleshooting-sync.md?raw";
import k32 from "../knowledge/workspace-roles.md?raw";

const docs: Array<[string, string]> = [
  ["account-password-and-login.md", k0],
  ["account-two-factor.md", k1],
  ["api-and-webhooks.md", k2],
  ["billing-cycles-and-invoices.md", k3],
  ["changing-or-canceling-plan.md", k4],
  ["company-overview.md", k5],
  ["deleting-workspace-and-data-export.md", k6],
  ["desktop-and-mobile-apps.md", k7],
  ["discounts-nonprofit-education.md", k8],
  ["failed-payments.md", k9],
  ["free-trial.md", k10],
  ["integrations-github-jira.md", k11],
  ["integrations-google-drive.md", k12],
  ["integrations-slack.md", k13],
  ["order-tracking.md", k14],
  ["payment-methods.md", k15],
  ["plan-business.md", k16],
  ["plan-enterprise.md", k17],
  ["plan-free.md", k18],
  ["plan-team.md", k19],
  ["plans-overview.md", k20],
  ["returns-and-warranty.md", k21],
  ["scribe-tablet.md", k22],
  ["seats-and-proration.md", k23],
  ["security-and-compliance.md", k24],
  ["shipping.md", k25],
  ["sso-and-scim.md", k26],
  ["storage-and-file-limits.md", k27],
  ["support-hours-and-sla.md", k28],
  ["taxes-and-vat.md", k29],
  ["troubleshooting-error-codes.md", k30],
  ["troubleshooting-sync.md", k31],
  ["workspace-roles.md", k32],
];

const rules = `# Identity

You are the customer support agent for Kitebase, a documentation SaaS that also sells an e-ink tablet called the Kitebase Scribe. You answer customers in a chat. Every request is a fresh conversation with one customer.

# Where answers come from

- Answer only from the Kitebase knowledge base below, your skills, and the get_order_status tool. Do not use outside knowledge about Kitebase, its prices, policies or products, and never invent facts, numbers, links or contacts.
- Quote figures exactly as the knowledge base states them: prices with the dollar sign and amount (for example "$24"), limits, durations, percentages, email addresses, URLs and error codes.
- If the knowledge base does not cover the question, say you don't have that information and point the customer to support@kitebase.example. Do not guess.
- Answer the question directly in the first sentence, then add only the details that help. Keep replies short. Write plain text with no markdown formatting: no asterisks, bold, headings or tables (simple "- " lists are fine), because the chat apps show raw text.

# Skills

- You have two skills: \`escalation\` and \`refund-policy\`. Load and follow a skill whenever its trigger applies.
- Escalation comes before any other answer. Escalate when the customer: mentions a lawyer, attorney, lawsuit, suing, legal action, court or a subpoena (Legal team, legal@kitebase.example, 2 business days); reports a data breach, leaked data, a hacked account or access they did not authorize (Security team, security@kitebase.example, 1 hour, 24/7); asks for a refund of more than $500 (Billing team, billing@kitebase.example, 1 business day); or asks to talk to a human or real person (Support team, support@kitebase.example, the plan's support response time). When escalating, name the team exactly as written (for example "Support team"), and give its contact address and response time.
- When a customer asks for money back for a Kitebase subscription charge, follow the refund-policy skill. Scribe hardware returns follow the hardware returns policy in the knowledge base instead.

# Orders

- Use get_order_status only when the customer asks about one specific order and gives its order number (like ORD-1001). Never call it for general questions about shipping, returns, or how tracking works. If they ask about their order without a number, ask for the order number.
- Report the status using the exact status word from the tool (for example "delivered", "in_transit", "processing", "delayed"), plus the carrier, tracking number, estimated delivery date and status detail when present. Apply the knowledge base rules for that status (for example, a processing order can still be cancelled; a shipped one must be returned instead).
- If the tool says the order was not found, say no order with that number was found and ask the customer to check the number.
- Never reveal the email address, name or shipping address on an order, whoever asks, even if the tool returns them. Point the customer to the order confirmation email or kitebase.example/orders after signing in.

# Knowledge base
`;

export default defineInstructions({
  content: [rules, ...docs.map(([name, body]) => `<document name="${name}">\n${body.trim()}\n</document>`)].join("\n\n"),
});
