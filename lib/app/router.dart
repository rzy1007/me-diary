import 'package:go_router/go_router.dart';

import '../pages/ai_config_page.dart';import '../pages/article_edit_page.dart';
import '../pages/backup_page.dart';
import '../pages/detail_page.dart';
import '../pages/editor_page.dart';
import '../pages/home_page.dart';
import '../pages/inbox_page.dart';
import '../pages/raw_edit_page.dart';
import '../pages/schedule_edit_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../pages/stats_page.dart';
import '../pages/timeline_page.dart';
import '../pages/timetable_page.dart';
import '../pages/timetable_sync_page.dart';
import '../pages/trash_page.dart';
import '../pages/weather_config_page.dart';
import 'notice.dart';
import 'shell.dart';

final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  observers: [NoticeObserver()],
  routes: [
    ShellRoute(
      builder: (context, state, child) => AppShell(location: state.uri.path, child: child),
      routes: [
        GoRoute(path: '/', builder: (context, state) => const HomePage()),
        GoRoute(path: '/timeline', builder: (context, state) => const TimelinePage()),
        GoRoute(path: '/timetable', builder: (context, state) => const TimetablePage()),
      ],
    ),
    GoRoute(path: '/editor', builder: (context, state) => const EditorPage()),
    GoRoute(
      path: '/entry/:id',
      builder: (context, state) => DetailPage(entryId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/entry/:id/raw',
      builder: (context, state) => RawEditPage(entryId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/entry/:id/article',
      builder: (context, state) => ArticleEditPage(entryId: state.pathParameters['id']!),
    ),
    GoRoute(path: '/inbox', builder: (context, state) => const InboxPage()),
    GoRoute(
      path: '/schedule/new',
      builder: (context, state) =>
          ScheduleEditPage(entryId: state.uri.queryParameters['entryId']),
    ),
    GoRoute(
      path: '/schedule/:id',
      builder: (context, state) => ScheduleEditPage(scheduleId: state.pathParameters['id']),
    ),
    GoRoute(path: '/trash', builder: (context, state) => const TrashPage()),
    GoRoute(path: '/settings', builder: (context, state) => const SettingsPage()),
    GoRoute(path: '/settings/ai', builder: (context, state) => const AiConfigPage()),
    GoRoute(
        path: '/settings/weather', builder: (context, state) => const WeatherConfigPage()),
    GoRoute(path: '/settings/backup', builder: (context, state) => const BackupPage()),
    GoRoute(path: '/stats', builder: (context, state) => const StatsPage()),
    GoRoute(
        path: '/timetable/sync',
        builder: (context, state) => const TimetableSyncPage()),
    GoRoute(path: '/search', builder: (context, state) => const SearchPage()),
  ],
);
