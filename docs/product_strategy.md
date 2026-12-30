# CRM product strategy (frontend)

## What was taken from the market

Based on two quick web searches (2026-12-24). The results were mostly review and comparison blogs, so treat them as opinion, not benchmarks. Points marked "judgement" are design choices, not research findings.

| Idea | Seen in | Applied here |
|---|---|---|
| Visual pipeline with activity-based selling | Pipedrive, Close | Drag-and-drop board, follow-up reminders, agenda |
| Stale-deal warnings | Pipedrive | Deal health from inactivity, stage age and close date |
| Lead scoring to focus effort | Salesforce Einstein and general guides | Transparent rule-based score with reasons |
| Suggested next actions | Salesforce, HubSpot | "AI insights" card, clearly labelled as rules on mock data |
| Few menus, sibling tabs, one customer view | judgement | Eleven sidebar entries, Customer 360 tabs |

Sources: <https://clickup.com/blog/ai-crm-tools/>, <https://learn.g2.com/state-of-ai-in-crm>, <https://pipeline.zoominfo.com/sales/dynamics-365-vs-zoho-crm>, <https://www.g2.com/compare/odoo-crm-vs-zoho-crm>

## Data ownership found in the ERP repositories

| Record | Owner | CRM behaviour |
|---|---|---|
| Customer (`core_customers`), contacts (`core_contacts`) | Shared core | Reference; "Customer master code" on the account |
| Leads, opportunities (`scm_leads`, `scm_opportunities`) | Chain today, with its own CRM screen | CRM uses Chain's stage and status names |
| Quotations, sales orders | Chain | Requested from Chain (simulated) |
| Invoices, receipts | Finance | Requested or shown from Finance (simulated) |
| Projects, retail purchases, production, team hierarchy | Projects, Retail, Make, HRMS | Read-only (simulated) |

## Decisions needed before any backend

1. Does this CRM replace Chain's CRM screen and take over `scm_leads` and `scm_opportunities`? Two CRMs writing the same records should be avoided.
2. Retail has a separate lead workflow (`retail_leads`, franchise push). Should it stay separate?
3. The EspoCRM licence choice from the Phase 1 audit is still open. No EspoCRM code or assets are in this project.
