# Enterprise Security and Compliance Whitepaper

This whitepaper details Kitebase's infrastructure controls, cryptographic architecture, third-party certifications, and data governance policies.

## Infrastructure and Network Isolation

Kitebase runs in two independent cloud regions: **US-East (Virginia)** and **EU-Central (Frankfurt)**. Workspaces are provisioned in the US region by default; Enterprise customers with the Data Residency add-on select the EU region at workspace creation so primary databases, search indexes, object storage, and encrypted backups remain inside Germany.

Production services operate inside isolated virtual private clouds with no public database endpoints. All internal service-to-service traffic uses mutual TLS (mTLS) with short-lived certificates rotated every 24 hours.

Enterprise workspaces can configure an **IP Allowlist** (up to 100 IPv4 or IPv6 CIDR blocks) under **Settings > Security > Network**. When enabled, web, desktop, and mobile logins outside the allowlist are blocked with HTTP `403`. Admins may optionally enforce the same CIDR allowlist on REST API and SCIM endpoints.

## Encryption and Customer-Managed Keys (BYOK)

- **In transit:** TLS 1.2 minimum (TLS 1.3 preferred) with ECDHE forward secrecy and HSTS preloading. Legacy TLS 1.0 and 1.1 connections are dropped at the edge load balancer.
- **At rest:** All relational databases, full-text search shards, uploaded attachments, and nightly snapshots are encrypted with AES-256-GCM using envelope encryption. Data Encryption Keys (DEKs) are wrapped by Key Encryption Keys (KEKs) stored in hardware security modules (HSMs).
- **Bring Your Own Key (BYOK):** Available exclusively on Enterprise. Customers provision an AWS KMS asymmetric or symmetric key in `us-east-1` or `eu-central-1` and grant Kitebase's IAM role `kms:Encrypt`, `kms:Decrypt`, and `kms:GenerateDataKey` permissions. If the customer revokes the KMS key policy, Kitebase flushes cached DEKs within 5 minutes and workspace content becomes cryptographically unreadable until access is restored.
- **Key rotation:** Kitebase rotates platform KEKs every 90 days automatically. BYOK customers control their own rotation cadence in AWS KMS, and each rotation emits a `security.byok_rotated` audit event.

## Independent Audits, Penetration Testing, and Certifications

| Assessment | Scope | Cadence | Availability |
| --- | --- | --- | --- |
| SOC 2 Type II | Security, Availability, Confidentiality trust criteria | Annual (October audit window) | Business and Enterprise under NDA |
| ISO/IEC 27001:2022 | Information Security Management System (ISMS) | Annual surveillance, 3-year recertification | Enterprise trust portal |
| External Grey-Box Penetration Test | Web app, REST API v3, mobile apps, Scribe sync API | Twice per year (Q1 and Q3) by CREST-accredited firm | Executive summary on Business+; full redacted findings on Enterprise |
| Continuous Bug Bounty | Production endpoints and desktop clients | Ongoing via HackerOne private program | Public disclosure policy at `kitebase.example/security` |

Critical vulnerabilities (CVSS 9.0–10.0) are patched within 24 hours; high vulnerabilities (CVSS 7.0–8.9) within 7 days; medium within 30 days.

## Sub-Processors and Data Retention

Kitebase maintains a public sub-processor register at `kitebase.example/subprocessors` with a 30-day advance email notification mechanism for Enterprise subscribers.

Core infrastructure sub-processors include Amazon Web Services (compute and storage in Virginia and Frankfurt), Cloudflare (DDoS mitigation and edge WAF), Stripe (card billing), and Postmark (transactional emails). None of Kitebase's sub-processors are permitted to train AI models on customer workspace content.

### Backup and Purge Timelines

- **Active workspace backups:** Continuous point-in-time recovery (PITR) for 35 days plus encrypted daily snapshots retained for 35 days in the same region.
- **Deleted pages:** Stay in workspace trash for 30 days, then are permanently deleted from primary storage within 24 hours.
- **Deleted workspaces:** Recoverable by an owner for 30 days. After day 30, primary records and object storage blobs are permanently erased, and all encrypted snapshots containing that workspace expire within a further 35 days (65 days maximum from deletion request to complete cryptographic erasure).

## Incident Response and Breach Notification

Kitebase operates a 24/7 on-call security incident response team. In the event of a confirmed unauthorized disclosure of customer data, Kitebase notifies affected workspace owners and designated security contacts within **48 hours** of confirmation (and within 72 hours for GDPR supervisory reporting), providing root-cause analysis, affected scope, and remediation steps.
