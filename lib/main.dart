import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'src/lume_app.dart';
import 'src/sharing/shared_album_config.dart';
import 'src/sharing/shared_albums_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  final sharedConfig = SharedAlbumConfig.fromEnvironment();
  if (sharedConfig.isEnabled) {
    await Supabase.initialize(
      url: sharedConfig.projectUrl.toString(),
      publishableKey: sharedConfig.publishableKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );
  }
  runApp(LumeApp(sharedAlbums: SharedAlbumsController(config: sharedConfig)));
}
