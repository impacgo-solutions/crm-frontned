import 'package:flutter/material.dart';

import '../models/module.dart';

const _t = FieldType.text;
const _ch = FieldType.choice;
const _ln = FieldType.link;

const industries = ['Software', 'Finance', 'Healthcare', 'Manufacturing', 'Retail', 'Education', 'Energy', 'Real Estate', 'Telecommunications', 'Consulting'];
// IndiaMART, JustDial and WhatsApp bring many of an Indian seller's enquiries, so they are sources of their own.
const sources = ['Web Site', 'Call', 'Email', 'WhatsApp', 'IndiaMART', 'JustDial', 'Partner', 'Existing Customer', 'Public Relations', 'Campaign', 'Other'];
const priorities = ['Low', 'Normal', 'High', 'Urgent'];
// Stage and lead status names follow the Chain module's existing CRM screens.
const stageProbability = {'Prospecting': 10, 'Proposal Sent': 50, 'Negotiation': 80, 'Won': 100, 'Lost': 0};

/// Days without activity before an open deal in a stage goes stale ("rotting" in Pipedrive). Later stages go stale
/// sooner: a deal in negotiation that nobody touched for a week is slipping. Stages not listed use [defaultRotDays].
const stageRotDays = {'Prospecting': 21, 'Proposal Sent': 10, 'Negotiation': 7};
const defaultRotDays = 14;
const satisfactionLevels = ['Satisfied', 'Neutral', 'Unhappy'];
const lostReasons = ['Price', 'Competitor', 'No budget', 'No decision', 'Missing feature', 'Timing'];

const _owner = FieldDef('ownerId', 'Assigned to', _ln, link: 'users', list: true, filter: true);
const _desc = FieldDef('description', 'Description', FieldType.multiline);
const _account = FieldDef('accountId', 'Company', _ln, link: 'accounts', list: true);
const _contact = FieldDef('contactId', 'Contact', _ln, link: 'contacts');
// Tasks made from a lead or a deal ("Follow up", "Next step") keep that link.
const _lead = FieldDef('leadId', 'Lead', _ln, link: 'leads');
const _deal = FieldDef('opportunityId', 'Deal', _ln, link: 'opportunities');
// Set from the city when left empty (see CrmStore.save).
const _territory = FieldDef('territoryId', 'Territory', _ln, link: 'territories', filter: true);
// Consent to be contacted, kept with the person for the Digital Personal Data Protection Act.
const consentSources = ['Web form', 'Phone call', 'Email', 'WhatsApp', 'In person', 'Imported'];
const _consent = [
  FieldDef('emailOptIn', 'Email consent', FieldType.toggle),
  FieldDef('whatsappOptIn', 'WhatsApp consent', FieldType.toggle),
  FieldDef('consentDate', 'Consent recorded on', FieldType.date),
  FieldDef('consentSource', 'Consent source', _ch, options: consentSources),
];
const productCategories = ['Software licence', 'Subscription', 'Hardware', 'Implementation', 'Training', 'Support'];
const gstRates = ['0%', '5%', '12%', '18%', '28%'];

/// Fields a new record asks for first; the rest wait under "More details".
/// Required fields are always shown.
const essentialFields = <String, List<String>>{
  'leads': ['name', 'phone', 'email', 'accountName', 'source', 'amount'],
  'contacts': ['name', 'phone', 'email', 'accountId', 'title'],
  'accounts': ['name', 'phone', 'email', 'industry', 'type'],
  'opportunities': ['name', 'accountId', 'amount', 'closeDate', 'stage', 'nextStep', 'nextStepDate'],
  'tasks': ['name', 'date', 'priority', 'accountId'],
  'meetings': ['name', 'date', 'duration', 'accountId', 'contactId'],
  'calls': ['name', 'date', 'direction', 'accountId', 'contactId'],
  'cases': ['name', 'priority', 'accountId', 'contactId', 'description'],
};

/// Modules where a phone number or an email is enough to reach the person.
const phoneOrEmailModules = {'leads', 'contacts'};
const _address = [
  FieldDef('street', 'Street', _t),
  FieldDef('city', 'City', _t),
  FieldDef('country', 'Country', _t),
];

const modules = <ModuleDef>[
  ModuleDef(
    id: 'accounts', label: 'Companies', singular: 'Company', icon: Icons.apartment_outlined, group: 'Sales',
    help: 'Companies you sell to or work with. Open one to see its contacts, deals, cases and activity.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('type', 'Type', _ch, options: ['Customer', 'Investor', 'Partner', 'Reseller'], list: true, filter: true),
      FieldDef('industry', 'Industry', _ch, options: industries, list: true, filter: true),
      FieldDef('website', 'Website', FieldType.url),
      FieldDef('email', 'Email', FieldType.email, list: true),
      FieldDef('phone', 'Phone', FieldType.phone),
      FieldDef('sicCode', 'SIC code', _t),
      FieldDef('segment', 'Segment', _ch, options: ['Enterprise', 'Mid-market', 'Small business'], list: true, filter: true),
      FieldDef('customerCode', 'Customer master code', _t),
      ..._address, _territory, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'contacts', label: 'Contacts', singular: 'Contact', icon: Icons.contacts_outlined, group: 'Sales',
    help: 'People at the companies you work with. Link a contact to their company so their history stays together.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('salutation', 'Salutation', _ch, options: ['Mr.', 'Ms.', 'Mrs.', 'Dr.']),
      _account,
      FieldDef('title', 'Job title', _t, list: true),
      FieldDef('role', 'Deal role', _ch, options: ['Decision Maker', 'Evaluator', 'Influencer'], filter: true),
      FieldDef('email', 'Email', FieldType.email, list: true),
      FieldDef('phone', 'Phone', FieldType.phone, list: true),
      FieldDef('doNotCall', 'Do not call', FieldType.toggle),
      ..._consent,
      ..._address, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'leads', label: 'Leads', singular: 'Lead', icon: Icons.person_add_alt_outlined, group: 'Sales', statusField: 'status',
    help: 'People who might buy. A name and a phone number or email is enough; use Convert when they are ready, to create the customer, contact and deal in one step.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('accountName', 'Company', _t, list: true),
      FieldDef('title', 'Job title', _t),
      FieldDef('status', 'Status', _ch, options: ['New', 'Contacted', 'Qualified', 'Unqualified', 'Converted', 'Lost'], required: true, list: true, filter: true),
      FieldDef('source', 'Source', _ch, options: sources, list: true, filter: true),
      FieldDef('industry', 'Industry', _ch, options: industries),
      FieldDef('amount', 'Expected value', FieldType.money, list: true),
      FieldDef('phone', 'Phone', FieldType.phone),
      FieldDef('email', 'Email', FieldType.email),
      FieldDef('website', 'Website', FieldType.url),
      FieldDef('doNotCall', 'Do not call', FieldType.toggle),
      ..._consent,
      ..._address, _territory, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'opportunities', label: 'Deals', singular: 'Deal', icon: Icons.monetization_on_outlined, group: 'Sales', statusField: 'stage',
    help: 'Deals in progress. Every open deal carries a next step with a date. Drag cards between stages; a deal is won by creating its sales order.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      _account, _contact,
      FieldDef('stage', 'Stage', _ch, options: ['Prospecting', 'Proposal Sent', 'Negotiation', 'Won', 'Lost'], required: true, list: true, filter: true),
      FieldDef('amount', 'Amount', FieldType.money, required: true, list: true),
      // Set from the stage; kept for the forecast, not shown or asked for.
      FieldDef('probability', 'Probability', FieldType.percent),
      FieldDef('closeDate', 'Close date', FieldType.date, required: true, list: true),
      FieldDef('nextStep', 'Next step', _t, list: true),
      FieldDef('nextStepDate', 'Next step date', FieldType.date),
      FieldDef('source', 'Lead source', _ch, options: sources, filter: true),
      FieldDef('lostReason', 'Lost reason', _ch, options: lostReasons),
      _lead, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'tasks', label: 'Tasks', singular: 'Task', icon: Icons.check_circle_outline, group: 'Work', statusField: 'status',
    help: 'Things to do. Overdue tasks are counted on the dashboard.',
    fields: [
      FieldDef('name', 'Subject', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Not Started', 'Started', 'Completed', 'Canceled', 'Deferred'], required: true, list: true, filter: true),
      FieldDef('priority', 'Priority', _ch, options: priorities, list: true, filter: true),
      FieldDef('date', 'Due date', FieldType.date, list: true),
      _account, _contact, _lead, _deal, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'meetings', label: 'Meetings', singular: 'Meeting', icon: Icons.groups_outlined, group: 'Work', statusField: 'status',
    help: 'Scheduled meetings. They also appear on the calendar.',
    fields: [
      FieldDef('name', 'Subject', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Planned', 'Held', 'Not Held'], required: true, list: true, filter: true),
      FieldDef('date', 'Starts', FieldType.dateTime, required: true, list: true),
      FieldDef('duration', 'Duration (minutes)', FieldType.number, list: true),
      FieldDef('joinUrl', 'Join link', FieldType.url),
      FieldDef('allDay', 'All day', FieldType.toggle),
      _account, _contact, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'calls', label: 'Calls', singular: 'Call', icon: Icons.call_outlined, group: 'Work', statusField: 'status',
    help: 'Planned and logged calls.',
    fields: [
      FieldDef('name', 'Subject', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Planned', 'Held', 'Not Held'], required: true, list: true, filter: true),
      FieldDef('outcome', 'Outcome', _ch, options: ['Connected', 'No answer', 'Left voicemail', 'Busy', 'Wrong number'], list: true, filter: true),
      FieldDef('direction', 'Direction', _ch, options: ['Outbound', 'Inbound'], list: true, filter: true),
      FieldDef('date', 'Starts', FieldType.dateTime, required: true, list: true),
      FieldDef('duration', 'Duration (minutes)', FieldType.number),
      _account, _contact, _lead, _deal, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'cases', label: 'Cases', singular: 'Case', icon: Icons.support_agent_outlined, group: 'Work', statusField: 'status',
    help: 'Customer issues and requests, tracked to closure.',
    fields: [
      FieldDef('name', 'Subject', _t, required: true, list: true),
      FieldDef('number', 'Number', _t, list: true),
      FieldDef('status', 'Status', _ch, options: ['New', 'Assigned', 'Pending', 'Closed', 'Rejected', 'Duplicate'], required: true, list: true, filter: true),
      FieldDef('priority', 'Priority', _ch, options: priorities, list: true, filter: true),
      FieldDef('type', 'Type', _ch, options: ['Question', 'Incident', 'Problem', 'Service Request'], filter: true),
      _account, _contact,
      FieldDef('internal', 'Internal', FieldType.toggle),
      _owner, _desc,
      // Filled by the CRM: the SLA clocks read them, and closing the case asks for the resolution.
      FieldDef('respondedAt', 'First response', FieldType.dateTime),
      FieldDef('resolvedAt', 'Resolved', FieldType.dateTime),
      FieldDef('resolution', 'Resolution', FieldType.multiline),
      FieldDef('satisfaction', 'Customer satisfaction', _ch, options: satisfactionLevels, filter: true),
    ],
  ),
  ModuleDef(
    id: 'documents', label: 'Documents', singular: 'Document', icon: Icons.description_outlined, group: 'Work',
    help: 'Contracts, NDAs and other files with publish and expiry dates.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('file', 'File name', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Draft', 'Active', 'Canceled', 'Expired'], required: true, list: true, filter: true),
      FieldDef('type', 'Type', _ch, options: ['Contract', 'NDA', 'EULA', 'License Agreement'], list: true, filter: true),
      FieldDef('folder', 'Folder', _ch, options: ['Sales', 'Legal', 'Marketing', 'Support'], list: true, filter: true),
      FieldDef('date', 'Publish date', FieldType.date, required: true, list: true),
      FieldDef('expiry', 'Expiry date', FieldType.date),
      _account, _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'articles', label: 'Knowledge Base', singular: 'Article', icon: Icons.menu_book_outlined, group: 'Work', statusField: 'status',
    help: 'Answers your team reuses when handling cases.',
    fields: [
      FieldDef('name', 'Title', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Draft', 'In Review', 'Published', 'Archived'], required: true, list: true, filter: true),
      FieldDef('category', 'Category', _ch, options: ['Getting started', 'Billing', 'Technical', 'Policies'], list: true, filter: true),
      FieldDef('date', 'Publish date', FieldType.date, list: true),
      _owner,
      FieldDef('body', 'Body', FieldType.multiline, required: true),
    ],
  ),
  ModuleDef(
    id: 'campaigns', label: 'Campaigns', singular: 'Campaign', icon: Icons.campaign_outlined, group: 'Marketing', statusField: 'status',
    help: 'Marketing efforts with budget, revenue and delivery statistics.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Planning', 'Active', 'Inactive', 'Complete'], required: true, list: true, filter: true),
      FieldDef('type', 'Type', _ch, options: ['Email', 'Newsletter', 'Informational Email', 'Web', 'Television', 'Radio', 'Mail'], list: true, filter: true),
      FieldDef('date', 'Start date', FieldType.date, list: true),
      FieldDef('endDate', 'End date', FieldType.date),
      FieldDef('budget', 'Budget', FieldType.money, list: true),
      FieldDef('revenue', 'Revenue', FieldType.money, list: true),
      FieldDef('sent', 'Sent', FieldType.number),
      FieldDef('opened', 'Opened', FieldType.number),
      FieldDef('clicked', 'Clicked', FieldType.number),
      FieldDef('optedOut', 'Opted out', FieldType.number),
      FieldDef('bounced', 'Bounced', FieldType.number),
      FieldDef('leadsCreated', 'Leads created', FieldType.number),
      _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'targetLists', label: 'Target Lists', singular: 'Target List', icon: Icons.list_alt_outlined, group: 'Marketing',
    help: 'Recipient lists for campaigns and mass email.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('category', 'Category', _ch, options: ['Customers', 'Prospects', 'Events'], list: true, filter: true),
      FieldDef('entries', 'Entries', FieldType.number, list: true),
      FieldDef('optedOut', 'Opted out', FieldType.number, list: true),
      FieldDef('campaignId', 'Source campaign', _ln, link: 'campaigns', list: true),
      _owner, _desc,
    ],
  ),
  ModuleDef(
    id: 'massEmails', label: 'Mass Email', singular: 'Mass Email', icon: Icons.forward_to_inbox_outlined, group: 'Marketing', statusField: 'status',
    help: 'Bulk sends tied to a campaign, template and target list. Nothing is really sent in this preview.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Draft', 'Pending', 'In Process', 'Complete', 'Failed'], required: true, list: true, filter: true),
      FieldDef('campaignId', 'Campaign', _ln, link: 'campaigns', list: true),
      FieldDef('templateId', 'Email template', _ln, link: 'emailTemplates', required: true, list: true),
      FieldDef('targetListId', 'Target list', _ln, link: 'targetLists', required: true),
      FieldDef('date', 'Start at', FieldType.dateTime, required: true, list: true),
      FieldDef('fromName', 'From name', _t),
      FieldDef('fromAddress', 'From address', FieldType.email),
      FieldDef('optOutLink', 'Include opt-out link', FieldType.toggle),
    ],
  ),
  ModuleDef(
    id: 'emailTemplates', label: 'Email Templates', singular: 'Email Template', icon: Icons.drafts_outlined, group: 'Marketing',
    help: 'Reusable subject and body text. Pick one when composing an email.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('subject', 'Subject', _t, required: true, list: true),
      FieldDef('category', 'Category', _ch, options: ['Sales', 'Marketing', 'Support'], list: true, filter: true),
      FieldDef('body', 'Body', FieldType.multiline, required: true),
    ],
  ),
  ModuleDef(
    id: 'users', label: 'Users', singular: 'User', icon: Icons.manage_accounts_outlined, group: 'Admin',
    help: 'People who can sign in. Roles decide what they can see and change.',
    fields: [
      FieldDef('name', 'Full name', _t, required: true, list: true),
      FieldDef('userName', 'Username', _t, required: true, list: true),
      FieldDef('email', 'Email', FieldType.email, required: true, list: true),
      FieldDef('type', 'User type', _ch, options: ['Admin', 'Regular', 'Portal', 'API'], required: true, list: true, filter: true),
      FieldDef('roleId', 'Role', _ln, link: 'roles', list: true, filter: true),
      FieldDef('teamId', 'Team', _ln, link: 'teams', list: true, filter: true),
      FieldDef('title', 'Job title', _t),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
      FieldDef('twoFactor', 'Two-factor sign-in', FieldType.toggle),
    ],
  ),
  // Administration records, reached from the Administration screen.
  ModuleDef(
    id: 'teams', label: 'Teams', singular: 'Team', icon: Icons.group_work_outlined, group: 'Admin', nav: false,
    help: 'Teams share records between their members.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('position', 'Positions', _t, list: true),
      _desc,
    ],
  ),
  ModuleDef(
    id: 'roles', label: 'Roles', singular: 'Role', icon: Icons.admin_panel_settings_outlined, group: 'Admin', nav: false,
    help: 'Named sets of permissions. Edit the matrix under Administration > Permissions.',
    fields: [FieldDef('name', 'Name', _t, required: true, list: true), _desc],
  ),
  ModuleDef(
    id: 'portals', label: 'Portals', singular: 'Portal', icon: Icons.public_outlined, group: 'Admin', nav: false,
    help: 'Customer-facing sites with their own users and roles.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('url', 'URL', FieldType.url, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'emailAccounts', label: 'Email Accounts', singular: 'Email Account', icon: Icons.alternate_email, group: 'Admin', nav: false,
    help: 'Personal and group mailboxes. No connection is made in this preview.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('email', 'Address', FieldType.email, required: true, list: true),
      FieldDef('type', 'Type', _ch, options: ['Personal', 'Group (inbound)', 'Group folder'], list: true, filter: true),
      FieldDef('host', 'IMAP host', _t, list: true),
      FieldDef('smtpHost', 'SMTP host', _t),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'leadCapture', label: 'Lead Capture', singular: 'Entry Point', icon: Icons.input_outlined, group: 'Admin', nav: false,
    help: 'Web-form entry points that create leads.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('source', 'Lead source', _ch, options: sources, list: true),
      FieldDef('targetListId', 'Target list', _ln, link: 'targetLists', list: true),
      FieldDef('optIn', 'Require opt-in', FieldType.toggle, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'webhooks', label: 'Webhooks', singular: 'Webhook', icon: Icons.webhook_outlined, group: 'Admin', nav: false,
    help: 'Notify another system when a record changes.',
    fields: [
      FieldDef('name', 'Event', _t, required: true, list: true),
      FieldDef('url', 'Target URL', FieldType.url, required: true, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'jobs', label: 'Scheduled Jobs', singular: 'Scheduled Job', icon: Icons.schedule_outlined, group: 'Admin', nav: false,
    help: 'Background tasks and how often they run.',
    fields: [
      FieldDef('name', 'Job', _t, required: true, list: true),
      FieldDef('schedule', 'Schedule (cron)', _t, required: true, list: true),
      FieldDef('status', 'Status', _ch, options: ['Active', 'Inactive'], required: true, list: true, filter: true),
      FieldDef('date', 'Last run', FieldType.dateTime, list: true),
    ],
  ),
  ModuleDef(
    id: 'customFields', label: 'Custom Fields', singular: 'Custom Field', icon: Icons.tune_outlined, group: 'Admin', nav: false,
    help: 'Extra fields on CRM records. New fields appear on that module\'s forms immediately.',
    fields: [
      FieldDef('name', 'Label', _t, required: true, list: true),
      FieldDef('module', 'Module', _ch, options: ['accounts', 'contacts', 'leads', 'opportunities', 'cases', 'tasks'], required: true, list: true, filter: true),
      FieldDef('type', 'Field type', _ch, options: ['Text', 'Number', 'Date', 'Yes/No', 'Long text'], required: true, list: true),
      FieldDef('required', 'Required', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'currencies', label: 'Currencies', singular: 'Currency', icon: Icons.currency_exchange, group: 'Admin', nav: false,
    help: 'Currencies and their rate against the base currency.',
    fields: [
      FieldDef('name', 'Code', _t, required: true, list: true),
      FieldDef('rate', 'Rate', FieldType.number, required: true, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'calendars', label: 'Working Calendars', singular: 'Working Calendar', icon: Icons.event_available_outlined, group: 'Admin', nav: false,
    help: 'Working days and hours used for availability.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('days', 'Working days', _t, required: true, list: true),
      FieldDef('hours', 'Working hours', _t, required: true, list: true),
      FieldDef('timeZone', 'Time zone', _t, list: true),
    ],
  ),
  ModuleDef(
    id: 'pdfTemplates', label: 'PDF Templates', singular: 'PDF Template', icon: Icons.picture_as_pdf_outlined, group: 'Admin', nav: false,
    help: 'Layouts used to print records.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('module', 'Module', _ch, options: ['accounts', 'contacts', 'opportunities', 'cases'], required: true, list: true, filter: true),
      FieldDef('body', 'Body', FieldType.multiline),
    ],
  ),
  ModuleDef(
    id: 'assignmentRules', label: 'Assignment Rules', singular: 'Rule', icon: Icons.alt_route, group: 'Admin', nav: false,
    help: 'New leads without an owner are assigned by the first active rule that matches.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('source', 'When lead source is', _ch, options: sources, list: true),
      FieldDef('industry', 'and industry is', _ch, options: industries, list: true),
      FieldDef('assigneeId', 'Assign to', _ln, link: 'users', required: true, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'workflows', label: 'Workflows', singular: 'Workflow', icon: Icons.account_tree_outlined, group: 'Admin', nav: false,
    help: 'When something happens, create a follow-up task. Lead creation and stage changes run in this preview.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('trigger', 'When', _ch, options: ['Lead created', 'Deal stage changes'], required: true, list: true),
      FieldDef('subject', 'Create task', _t, required: true, list: true),
      FieldDef('days', 'Due in (days)', FieldType.number, required: true, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'slaPolicies', label: 'SLA Policies', singular: 'SLA Policy', icon: Icons.timer_outlined, group: 'Admin', nav: false,
    help: 'How fast a case must get its first reply and be resolved, by priority. Business hours follow the India office calendar (Mon to Fri, 09:30 to 18:30); time waiting on the customer (Pending) does not count.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('priority', 'Priority', _ch, options: priorities, required: true, list: true, filter: true),
      FieldDef('responseHours', 'First response within (hours)', FieldType.number, required: true, list: true),
      FieldDef('resolveHours', 'Resolve within (hours)', FieldType.number, required: true, list: true),
      FieldDef('businessHours', 'Business hours only', FieldType.toggle, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  // Kept by the CRM, edited through their own screens (Sequences, Salespeople report).
  ModuleDef(
    id: 'sequences', label: 'Sequences', singular: 'Sequence', icon: Icons.playlist_play, group: 'Admin', nav: false,
    help: 'Follow-up plans: a few calls, emails and WhatsApp messages spread over days. Each step lands in My work when it is due, and the sequence stops by itself when the person replies or the lead or deal closes.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('module', 'Runs on', _ch, options: ['leads', 'contacts', 'opportunities'], required: true, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
    ],
  ),
  ModuleDef(
    id: 'enrollments', label: 'Sequence Runs', singular: 'Sequence run', icon: Icons.playlist_add_check, group: 'Admin', nav: false,
    help: 'Who is in which sequence.',
    fields: [
      FieldDef('name', 'Name', _t, list: true),
      FieldDef('sequenceId', 'Sequence', _ln, link: 'sequences', list: true),
      FieldDef('status', 'Status', _ch, options: ['Active', 'Completed', 'Stopped'], list: true, filter: true),
      FieldDef('ownerId', 'Assigned to', _ln, link: 'users', list: true),
    ],
  ),
  ModuleDef(
    id: 'targets', label: 'Targets', singular: 'Target', icon: Icons.flag_circle_outlined, group: 'Admin', nav: false,
    help: 'Monthly sales targets per salesperson.',
    fields: [
      FieldDef('name', 'Name', _t, list: true),
      FieldDef('userId', 'Salesperson', _ln, link: 'users', list: true),
      FieldDef('revenue', 'Revenue won per month', FieldType.money, list: true),
      FieldDef('activities', 'Calls and meetings per month', FieldType.number, list: true),
    ],
  ),
  ModuleDef(
    id: 'authLog', label: 'Sign-in Log', singular: 'Sign-in', icon: Icons.history_outlined, group: 'Admin', nav: false,
    help: 'Recent sign-in attempts.',
    fields: [
      FieldDef('name', 'Username', _t, list: true),
      FieldDef('ip', 'IP address', _t, list: true),
      FieldDef('status', 'Result', _ch, options: ['Success', 'Denied'], list: true, filter: true),
      FieldDef('date', 'When', FieldType.dateTime, list: true),
    ],
  ),
  ModuleDef(
    id: 'products', label: 'Products', singular: 'Product', icon: Icons.inventory_2_outlined, group: 'Sales',
    help: 'What you sell, with its list price and GST. Add products to a deal to build its quotation; the deal amount then follows them.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('code', 'Product code', _t, list: true),
      FieldDef('category', 'Category', _ch, options: productCategories, list: true, filter: true),
      FieldDef('unit', 'Unit', _ch, options: ['Each', 'User per month', 'User per year', 'Hour', 'Day', 'Year'], list: true),
      FieldDef('price', 'List price', FieldType.money, required: true, list: true),
      FieldDef('tax', 'GST', _ch, options: gstRates, required: true, list: true),
      FieldDef('hsn', 'HSN/SAC code', _t),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
      _desc,
    ],
  ),
  ModuleDef(
    id: 'priceLists', label: 'Price Lists', singular: 'Price List', icon: Icons.sell_outlined, group: 'Sales',
    help: 'Prices for a kind of customer, as a change to the list price: -15 means 15% below list. A deal uses the list for its company type unless you pick another.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('adjustment', 'Change to list price (%)', FieldType.number, required: true, list: true),
      FieldDef('appliesTo', 'Used for company type', _ch, options: ['All', 'Customer', 'Partner', 'Reseller', 'Investor'], list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
      _desc,
    ],
  ),
  ModuleDef(
    id: 'approvals', label: 'Approvals', singular: 'Approval', icon: Icons.fact_check_outlined, group: 'Sales', nav: false,
    help: 'A discount above the limit in General Settings waits for a manager before the quotation can go out.',
    fields: [
      FieldDef('name', 'Request', _t, required: true, list: true),
      FieldDef('opportunityId', 'Deal', _ln, link: 'opportunities', list: true),
      FieldDef('discount', 'Discount asked (%)', FieldType.number, list: true),
      FieldDef('amount', 'Deal value after discount', FieldType.money, list: true),
      FieldDef('requestedBy', 'Requested by', _ln, link: 'users', list: true, filter: true),
      FieldDef('approverId', 'Approver', _ln, link: 'users'),
      FieldDef('status', 'Status', _ch, options: ['Pending', 'Approved', 'Rejected'], list: true, filter: true),
      FieldDef('reason', 'Reason', FieldType.multiline),
      FieldDef('decidedAt', 'Decided on', FieldType.dateTime),
      FieldDef('comment', 'Manager comment', FieldType.multiline),
    ],
  ),
  ModuleDef(
    id: 'territories', label: 'Territories', singular: 'Territory', icon: Icons.map_outlined, group: 'Admin', nav: false,
    help: 'Sales regions. A new company or lead whose city is listed joins that territory by itself; lists and reports filter by territory.',
    fields: [
      FieldDef('name', 'Name', _t, required: true, list: true),
      FieldDef('cities', 'Cities (comma separated)', _t, list: true),
      FieldDef('ownerId', 'Territory manager', _ln, link: 'users', list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
      _desc,
    ],
  ),
  ModuleDef(
    id: 'reportSchedules', label: 'Scheduled Reports', singular: 'Scheduled Report', icon: Icons.schedule_send_outlined, group: 'Admin', nav: false,
    help: 'Reports emailed on a schedule, as a CSV file.',
    fields: [
      FieldDef('name', 'Report', _t, required: true, list: true),
      FieldDef('reportId', 'Report type', _t),
      FieldDef('frequency', 'How often', _ch, options: ['Daily', 'Weekly', 'Monthly'], list: true),
      FieldDef('day', 'Day', _t, list: true),
      FieldDef('time', 'Time', _t, list: true),
      FieldDef('period', 'Period', _t),
      FieldDef('recipients', 'Send to', _t, list: true),
      FieldDef('active', 'Active', FieldType.toggle, list: true),
      FieldDef('lastSent', 'Last sent', FieldType.dateTime),
      FieldDef('ownerId', 'Set up by', _ln, link: 'users'),
    ],
  ),
];

final moduleById = {for (final m in modules) m.id: m};
