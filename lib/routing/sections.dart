import 'package:flutter/material.dart';

import '../data/modules.dart';

/// One sidebar entry. Sibling screens are tabs, never extra menu items.
class Section {
  const Section(this.label, this.icon, this.tabs, {this.also = const {}});
  final String label;
  final IconData icon;

  /// route -> tab label; the first route is where the sidebar goes.
  final Map<String, String> tabs;

  /// Routes that belong to this entry without a tab of their own (list views reached from a link or a toggle).
  final Set<String> also;
  String get route => tabs.keys.first;
  bool owns(String route) => tabs.containsKey(route) || also.contains(route);
}

/// Six entries for the daily loop (capture, qualify, deal, follow up), then the ones only some roles need.
const navGroups = <String, List<Section>>{
  '': [
    Section('Home', Icons.space_dashboard_outlined, {'dashboard': 'Home'}),
    Section('Leads', Icons.person_add_alt_outlined, {'leads': 'Leads'}),
    Section('Deals', Icons.monetization_on_outlined, {'pipeline': 'Deals', 'products': 'Products', 'priceLists': 'Price Lists'}, also: {'opportunities'}),
    Section('Customers', Icons.apartment_outlined, {'accounts': 'Companies', 'contacts': 'Contacts'}),
    Section('My work', Icons.task_alt, {'activities': 'My Work', 'calendar': 'Calendar', 'emails': 'Email', 'approvals': 'Approvals'},
        also: {'tasks', 'meetings', 'calls', 'reminders', 'emailTemplates', 'documents'}),
    Section('Reports', Icons.insights_outlined, {'report': 'All Reports', 'forecast': 'Forecast', 'funnel': 'Funnel', 'lostDeals': 'Lost Deals', 'people': 'Salespeople', 'reports': 'Report Builder'},
        also: {'revenue', 'performance', 'team', 'sourceReport', 'acquisition'}),
  ],
  'Manage': [
    Section('Campaigns', Icons.campaign_outlined, {'campaigns': 'Campaigns', 'leadSources': 'Lead Sources', 'segments': 'Segments', 'targetLists': 'Target Lists', 'massEmails': 'Mass Email'}),
    Section('Customer Service', Icons.support_agent_outlined, {'cases': 'Cases', 'serviceDesk': 'Service Desk', 'articles': 'Knowledge Base'},
        // Service requests are a Type filter on Cases, follow-ups are on the Service desk; the old addresses still open.
        also: {'serviceRequests', 'interactions', 'serviceFollowUps'}),
    Section('Administration', Icons.settings_outlined, {'admin': 'Administration'}, also: {...adminTabKeys}),
  ],
};

/// Administration's tabs in their groups (the old page's sections); the tab strip puts a divider between groups.
const adminGroups = <String, Map<String, String>>{
  'Users and access': {
    'users': 'Users', 'teams': 'Teams', 'roles': 'Roles', 'permissions': 'Permissions', 'territories': 'Territories', 'portals': 'Portals',
    'authLog': 'Sign-in Log', 'auditLog': 'Audit Log',
  },
  'Sales process': {
    'pipeline-stages': 'Pipeline Stages', 'targets': 'Sales Targets', 'automation': 'Automation', 'customFields': 'Custom Fields',
  },
  'Customer service': {'slaPolicies': 'SLA Policies'},
  'Email and templates': {'emailAccounts': 'Email Accounts', 'emailTemplates': 'Email Templates', 'pdfTemplates': 'PDF Templates', 'leadCapture': 'Lead Capture', 'webhooks': 'Webhooks'},
  'System': {
    'settings': 'General Settings', 'integrations': 'Integrations', 'currencies': 'Currencies', 'calendars': 'Calendars', 'jobs': 'Scheduled Jobs',
    'recycleBin': 'Recycle Bin',
  },
};

/// Every Administration tab, in order: route -> label.
final adminTabs = {for (final g in adminGroups.values) ...g};

/// The three kinds of automation, shown together under one Automation tab ("admin/sequences" opens it on Sequences).
const automationParts = {'sequences': 'Sequences', 'assignmentRules': 'Assignment Rules', 'workflows': 'Workflows'};

/// Names of every Administration page, the Automation parts included.
final adminLabels = {...adminTabs, ...automationParts};

/// Admin routes owned by Administration (email templates also live under My work, which claims them first).
const adminTabKeys = {
  'users', 'teams', 'roles', 'permissions', 'pipeline-stages', 'assignmentRules', 'workflows', 'customFields', 'emailAccounts',
  'pdfTemplates', 'leadCapture', 'webhooks', 'settings', 'integrations', 'currencies', 'calendars', 'portals', 'jobs', 'authLog',
  'targets', 'sequences', 'slaPolicies', 'enrollments', 'automation', 'territories', 'auditLog', 'recycleBin',
};

/// A nested page: one record or a company view, opened from a list. It shows without the sidebar, with a way back to
/// its list. Administration's tabs ("admin/users") are not nested, and neither is "new/x": that is a form over the list.
bool isNested(List<String> route) => route.length > 1 && route.first != 'admin' && route.first != 'new';

/// Where Back goes from a nested page, and what to call it.
(String, String) parentOf(List<String> route) {
  final module = route.first;
  if (module == 'opportunities') return ('pipeline', 'Deals');
  if (adminTabKeys.contains(module)) return ('admin/$module', adminLabels[module] ?? moduleById[module]?.label ?? 'Administration');
  final section = sectionOf(module);
  return (module, section.tabs[module] ?? moduleById[module]?.label ?? section.label);
}

/// The section a route belongs to; anything unlisted is an admin screen.
Section sectionOf(String route) => navGroups.values.expand((s) => s).firstWhere((s) => s.owns(route), orElse: () => navGroups['Manage']!.last);
