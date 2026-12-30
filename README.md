# Impacgo CRM (frontend prototype)

Flutter web + Riverpod, using the Impacgo HRMS theme and components. All data is mock data held in memory: a page reload resets it. There is no sign-in, backend or database.

**Live demo:** https://impacgo-solutions.github.io/crm-frontned/ (demo data only: nothing is saved, a refresh starts
over). To publish a new version: `bash scripts/deploy_pages.sh` (builds the web app and pushes it to the `gh-pages`
branch).

## Run

```bash
flutter pub get
flutter run -d chrome
# or
flutter build web --release --no-web-resources-cdn
python -m http.server 5599 --bind 127.0.0.1 --directory build/web
```

## Test

```bash
flutter test              # unit tests: duplicate matching, guarded stages, next step, lead heat, demo data
# server must be running for these:
python e2e/screens.py     # every route at desktop, tablet and mobile -> e2e/shots/
python e2e/workflows.py   # main workflows
```

## Layout

- `lib/routing/sections.dart`: sidebar entries and their tabs.
- `lib/data/modules.dart`: each module's fields; list, board, detail and form screens are generated from it.
- `lib/data/crm_service.dart`, `lib/data/erp_service.dart`: the data boundaries. Replace the mock classes with HTTP services later.
- `lib/data/insights.dart`: lead score, deal health and next-step rules.
- `lib/data/rules.dart`: duplicate matching, phone-or-email, guarded stages, call and WhatsApp links.
- `lib/screens/stage_change.dart`: every stage move, winning a deal, next step, follow-up and delete with Undo.
- `docs/product_strategy.md`: research, ERP data ownership, open decisions.

Shortcuts: Ctrl+K search, Esc close search, Alt+L new lead, Alt+O new deal.

## The daily loop

The sidebar has six entries (Home, Leads, Deals, Customers, My work, Reports). Campaigns, Customer Service and
Administration sit under "Manage" and appear only for the roles that use them.

Pages opened from a list (a record or a company view) take the full width: the sidebar is hidden, a "Back to
<list>" link sits at the top left of the page, and the logo in the top bar goes Home. A "new" form opens over its
list, so the sidebar stays. Administration is one page with a tab strip, laid out like HRMS's, in four groups split
by a divider: Users, Teams, Roles, Permissions, Portals, Sign-in Log | Pipeline Stages, Assignment Rules, Workflows,
Custom Fields | Email Accounts, Email Templates, PDF Templates, Lead Capture, Webhooks | General Settings,
Integrations, Currencies, Calendars, Scheduled Jobs. Each tab shows its content in place, and its address is
`admin/<tab>`; older addresses such as `#/settings` still open the right tab.

- **Capture:** a new lead asks for a name and a phone number or an email (company, source and value are optional).
  Status starts as New; the owner is left to the assignment rules (specific rules first, the catch-all last) and falls
  back to the signed-in user. Other fields wait under "More details". A likely duplicate can be opened instead.
- **Less typing:** "Paste details" on a new lead or contact reads a pasted email signature, business card or
  WhatsApp contact into name, phone, email, company and job title. A work email fills the company and website (a
  contact joins the matching company). A new deal for a company is named after it and gets its only contact. Phone
  numbers are saved one way (+91 98765 43210) and all-lower-case names get capitals. Enter saves.
- **Fewer mistakes:** a likely duplicate shows above the fields while typing, with "Open it". Closing a form with
  typed text (Cancel, the close button or Escape) asks before discarding. Sending an email to a New lead moves it to
  Contacted.
- **Convert:** one screen shows what it will create, links an existing company with the same name, and does it.
- **Deals:** every open deal carries a next step and a date. Moving a deal to another stage asks for it; a missing or
  overdue next step shows in My Day, on the board card and in deal health.
- **Guarded stages:** a lead becomes Converted only through Convert; a deal becomes Won only by creating its sales order.
- **My work:** tasks, follow-ups, calls, meetings and deal next steps in one list, with Mine / Everyone. Finishing
  work on an open deal asks straight away what happens next on it. "Start queue" goes through the list shown one item
  at a time (Done, Call, Tomorrow, Skip; keys D, T, S) and ends with a count of what was done.
- **Stale deals:** each stage has its own limit for days without activity (Prospecting 21, Proposal Sent 10,
  Negotiation 7; set under Administration > Pipeline Stages). A deal past it turns red on the board and counts
  against deal health.
- **Calls:** pressing Call dials and opens a one-step log: outcome (Connected, No answer, Left voicemail, Busy, Wrong
  number), a note, and a follow-up date (on a deal, its next step). A connected call moves a New lead to Contacted.
- **Merge:** on a lead, contact or company, More actions > "Merge a duplicate…" lists likely duplicates first. The kept
  record fills its gaps from the duplicate, and activities, deals, notes and files move across. It can be undone.
- **Undo:** stage moves, field edits, task completion and deletes can be undone from the confirmation.
- Values on a record page can be clicked to edit in place; empty fields are hidden until "Show all fields".
- Light and dark follow the suite-wide `impacgo_theme` cookie shared with the other Impacgo apps.

## Kept simple

- **Home** starts with My Day (what to do now), then my target and four numbers (open deals, expected revenue, won,
  overdue work). Charts and lists wait under "Show charts and lists"; the choice is remembered in this browser.
- **One overdue count**: the My work badge, its Overdue filter and Home count the same things (open tasks, calls and
  meetings dated before today, and deal next steps past their date).
- **My work is always mine.** Managers switch to Team to see everyone's; Home's Mine / Team switch is for managers too.
- **Customer Service** has three tabs: Cases (service requests are its Type filter), Service desk and Knowledge base.
- **Administration > Automation** holds Sequences, Assignment Rules and Workflows, with a line on when to use each.
- **Plain words**: Companies (not Accounts), "Not a fit" for the Unqualified status (stored value unchanged), Expected
  revenue; a deal's probability follows its stage and is no longer asked for.
- **Labelled actions** on records (Call, WhatsApp, Email, Follow up), so they read the same on a phone.
- **Tips show once**: a screen's tip is hidden from the next visit on; Help shows them all again.

## Targets, SLAs and sequences

- **Sales targets.** Each salesperson has a monthly target for revenue won and for calls and meetings held (a quarter
  is three months). Home shows "My target" (or the team's on Everyone): won so far, On track / Behind / Achieved
  against the calendar, what is still needed and whether the deals due to close cover it. Managers change targets
  under Reports > Salespeople or Administration > Sales Targets ("same for everyone" is one tick).
- **Case SLAs.** Administration > SLA Policies sets, per priority, how fast a case must get its first reply and be
  resolved, round the clock or in business hours (Mon to Fri, 09:30 to 18:30). Every open case shows its clock
  ("Reply in 40m", "Resolve overdue 3h"); Pending (waiting on the customer) pauses it. Replying from the case counts as
  the first response, closing asks how it was resolved and offers a satisfaction survey, and a case at risk can be
  escalated (priority up, note, manager notified). Customer Service > Service desk shows overdue and at-risk cases,
  SLA met in the last 30 days and customer satisfaction; My Day lists my cases about to break their SLA.
- **Follow-up sequences.** Administration > Sequences holds short plans of calls, emails, WhatsApp messages and tasks
  spread over days. Start one from a lead, contact or deal; each step lands in My work on its day, the card on the
  record does the step in one click (call, write the email, open WhatsApp) and the next step follows when it is done.
  It stops by itself when the lead converts or closes, the deal is won or lost, or an email arrives from the person;
  "They replied" stops it by hand. A leads sequence can start by itself for every new lead.
- **Lead sources** include IndiaMART, JustDial and WhatsApp.

## Demo features (mock only)

- Role preview: profile menu. It shapes the UI only and enforces nothing.
- Attachments: file names and sizes are held in memory; nothing is uploaded.
- Print preview: record "More actions"; uses the browser print dialog.
- Customer view: account "More actions"; shows orders, invoices, non-internal cases and shared files.

## Productivity

- "My Day" on Home: due tasks, deals without a next step, at-risk deals and hot leads, each with its action.
- Ctrl+K also lists recent records and quick actions.
- "Log call" and "Schedule meeting" on accounts, contacts and deals.
- A warning appears before creating a lead or contact with the same email or phone number (any format), or a company
  with the same name (ignoring case and endings such as "Pvt Ltd").
- Call and WhatsApp buttons on leads and contacts that have a phone number.
- App switcher in the top bar shows what CRM shares with each ERP module (simulated).

## Simulated or not included

- Email, mass email, webhooks, scheduled jobs, integrations, sign-in and all other ERP modules are simulated. "AI insights" are fixed rules.
- Workflows run only two triggers (lead created, stage changed). Permissions are editable but not enforced.
- The signed-in user is the first demo user until the portal sign-in is connected.
- Real file upload, a customer portal sign-in, formula scripting, layout editor and entity builder are not built.
- Currency, language and records-per-page settings save but change nothing.
