import 'package:flutter/material.dart';

import '../data/modules.dart';
import '../screens/account_360.dart';
import '../screens/admin.dart';
import '../screens/approvals.dart';
import '../screens/analytics.dart';
import '../screens/calendar.dart';
import '../screens/dashboard.dart';
import '../screens/dashboard_tabs.dart';
import '../screens/emails.dart';
import '../screens/hubs.dart';
import '../screens/list_screen.dart';
import '../screens/notifications.dart';
import '../screens/quick_create.dart';
import '../screens/record_detail.dart';
import '../screens/report_center.dart';
import '../screens/reports.dart';
import '../screens/sla.dart';
import '../widgets/empty_state.dart';
import 'sections.dart';

Widget screenFor(List<String> route) {
  final root = route.first;
  final id = route.length > 1 ? route[1] : null;
  return switch (root) {
    'dashboard' => const OverviewTab(),
    'performance' => const PerformanceTab(),
    'forecast' || 'revenue' => const ForecastTab(),
    'team' => const TeamTab(),
    // Agenda and reminders are part of My work now; old links still land there.
    'activities' || 'reminders' => const MyWorkScreen(),
    'calendar' => const CalendarScreen(),
    'emails' => const EmailsScreen(),
    'notifications' => const NotificationsScreen(),
    'pipeline' => const ListScreen(module: 'opportunities', board: true),
    'leadSources' || 'sourceReport' => const LeadSourcesTab(),
    'segments' => const SegmentsTab(),
    'serviceDesk' => const ServiceDeskScreen(),
    'serviceRequests' => const ServiceTab(kind: 'requests'),
    'interactions' => const ServiceTab(kind: 'interactions'),
    'serviceFollowUps' => const ServiceTab(kind: 'followups'),
    'funnel' => const FunnelReport(),
    'people' => const PeopleReport(),
    'lostDeals' => const LostReport(),
    'acquisition' => const AcquisitionReport(),
    'reports' => const ReportBuilder(),
    'report' => reportScreenFor(id),
    'approvals' when id == null => const ApprovalsScreen(),
    'admin' => AdminScreen(key: ValueKey('admin/$id'), tab: id),
    // An admin screen's own address opens Administration on that tab.
    _ when id == null && adminTabKeys.contains(root) => AdminScreen(key: ValueKey('admin/$root'), tab: root),
    'new' when moduleById.containsKey(id) => QuickCreate(module: id!),
    'accounts' when id != null => Account360(key: ValueKey(id), id: id),
    _ when moduleById.containsKey(root) => id == null ? ListScreen(key: ValueKey(root), module: root) : RecordDetail(key: ValueKey('$root/$id'), module: root, id: id),
    _ => const EmptyState(title: 'Page not found', message: 'Use the menu to continue.'),
  };
}
