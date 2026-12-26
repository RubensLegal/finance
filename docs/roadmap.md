
<!-- roadmap:v1

# Finance roadmap

This file is the curation and triage source for the public roadmap page. Keep
phases and items in the order they should appear publicly. Changes to this file
are reviewed through pull requests.

The website reads this deliberately small format:

- Each phase starts with `## Phase: Name`, followed by one `Description:` line.
- Each item starts with `### Item: Name`, followed by `Status:` and
  `Description:` lines.
- Status must be one of `In progress`, `Planned`, or `Exploring`.
- GitHub issue and PR links are intentionally omitted for now.

-->

## Phase: Short term

Description: Harden security, privacy compliance, brand consistency, and mobile-first core reliability before opening a closed pilot.

### Item: Tenant isolation and credential security
Status: In progress
Description: Remove API keys from report export URLs, isolate private accounts from family-wide exports and shared surfaces, block guest write escalation, unify member offboarding with account reassignment and token revocation, and tighten OAuth token lifetimes.

### Item: LGPD and ANPD readiness
Status: In progress
Description: Publish definitive privacy policy and terms, add signup privacy transparency, enable individual user data portability and self-service admin departure, enforce short-lived storage URLs and debug log redaction/TTL, eliminate unauthenticated post-deletion retention, anonymize Sentry/PostHog telemetry, restrict Langfuse tracing to metadata in production, and maintain a 3-business-day incident response playbook.

### Item: AGPLv3 and Finance brand consistency
Status: In progress
Description: Expose a prominent AGPLv3 license and exact source-code repository/commit link in SaaS mode and replace residual Sure references across UI copy, MCP server metadata, TOTP issuer, iCal feeds, Docker configs, and tests.

### Item: SaaS infrastructure and streaming reliability
Status: Planned
Description: Enforce external object storage (S3/R2), mandatory ALLOWED_HOSTS, streaming ZIP/NDJSON generation for large exports, background worker health alerts, and tested automated backups on managed hosting.

### Item: Mobile-first web UX/UI polish
Status: Planned
Description: Refine 360px-390px layouts across transactions (classic and compact), reports, and settings, add thumb-friendly bottom sheets and 1-tap expense/receipt capture, eliminate hardcoded English notices, and keep Turbo transitions fluid.

### Item: AI controls and transparency
Status: Planned
Description: Record auditable user and family consent before sending financial context or PDFs to external AI providers and give people clear controls and visibility over AI behavior.

### Item: Documentation, onboarding, and release cadence
Status: Planned
Description: Align documentation with the Finance repository, streamline self-hosted and SaaS onboarding, and maintain a predictable test-gated release cadence.

## Phase: Medium term

Description: Scale personal-finance capabilities for Brazil and multi-user households.

### Item: Brazil localization and financial formats
Status: Planned
Description: Deliver seamless mobile OFX/CSV/PDF statement import, complete pt-BR copy coverage, Brazilian currency/date defaults, and evaluate regulated Open Finance Brasil aggregation.

### Item: Transaction intelligence and automation
Status: Planned
Description: Turn transaction data into smarter categorization, recurring bill detection, and account-scoped automation rules without leaking private household activity.

### Item: Savings, retirement, and investments
Status: Planned
Description: Support more of the financial picture beyond day-to-day budgeting, including goal funding and investment analytics.

### Item: Scenario simulation
Status: Exploring
Description: Help people understand the possible outcomes of financial choices before they make them.

### Item: Themes and customization
Status: Planned
Description: Let people shape their financial workspace to fit the way they think and work across desktop and mobile.

## Phase: Long term

Description: Expand the mobile ecosystem and open the platform carefully.

### Item: Polished mobile and PWA ecosystem
Status: Planned
Description: Grow mobile into a complete, reliable part of the Finance experience across installable PWA and native clients with short-lived OAuth PKCE sessions.

### Item: External-agent integration and execution
Status: Exploring
Description: Create safe, permissioned, and auditable ways for outside agents to work with Finance via MCP and APIs.

### Item: Agent-assisted cleanup and memory
Status: Exploring
Description: Use agents to reduce financial-data maintenance while keeping people in control.

### Item: Improved desktop and business finance workflows
Status: Exploring
Description: Refine desktop ergonomics and carefully evaluate controlled support for independent professional and small-business finances.
