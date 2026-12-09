import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'browser/browser_shell.dart';
import 'ffi/native_bridge.dart';
import 'services/notification_service.dart';
import 'state/browser_store.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final support = await getApplicationSupportDirectory();
  final downloadDir = Directory('${support.path}/downloads');
  if (!await downloadDir.exists()) {
    await downloadDir.create(recursive: true);
  }

  await NativeBridge.instance.init(support.path);
  await NotificationService.instance.init();

  final store = BrowserStore(
    native: NativeBridge.instance,
    downloadsDir: downloadDir.path,
  );
  NotificationService.instance.onDownloadTap = (_) {
    store.setSection(AppSection.downloads);
  };
  await store.bootstrap();

  runApp(InfinityBrowserApp(store: store));
}

class InfinityBrowserApp extends StatelessWidget {
  const InfinityBrowserApp({super.key, required this.store});

  final BrowserStore store;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Infinity Browser',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: BrowserShell(store: store),
    );
  }
}
