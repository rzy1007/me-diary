import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app/notice.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'data/ai.dart';
import 'data/media.dart';
import 'data/store.dart';
import 'data/weather.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppDb.instance.ensureOpen();
  await AiQueue.i.boot();
  await WeatherService.i.boot();
  runApp(const DiaryApp());
  // 启动自检：回收站超期清理 + 草稿遗留图片，不阻塞首帧
  Future.microtask(() async {
    try {
      final expired = await Repo.i.purgeExpiredTrash();
      for (final a in expired) {
        await MediaService.i.deleteFile(a);
      }
      await MediaService.i.cleanupOrphans();
    } catch (_) {}
  });
}

class DiaryApp extends StatelessWidget {
  const DiaryApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Me',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ThemeMode.system,
      routerConfig: appRouter,
      scaffoldMessengerKey: Notice.key,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
