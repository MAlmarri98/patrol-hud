import 'app/app_model.dart';
import 'app/app_scope.dart';
import 'app/platform/android_services.dart';
import 'core/interfaces.dart';
import 'ui/kit/material.dart';
import 'ui/root_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final AppServices services = await buildAndroidServices();
  final AppSettings settings = await services.settings.load();
  runApp(
    AppScope(
      controller: AppModel(services, settings: settings),
      child: const RootView(),
    ),
  );
}
