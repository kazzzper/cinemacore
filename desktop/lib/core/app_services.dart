import 'api_client.dart';
import 'download_manager.dart';
import 'settings.dart';
import 'sidecar_service.dart';

/// Shared services held by the widget tree.
class AppServices {
  AppServices({
    required this.sidecar,
    required this.api,
    required this.settings,
    required this.downloads,
  });

  final SidecarService sidecar;
  final CinemacoreApiClient api;
  final DesktopSettings settings;
  final DownloadManager downloads;

  Future<void> reconnect() async {
    await sidecar.stop();
    await sidecar.start();
    api.updateBaseUri(
      sidecar.baseUri ?? Uri.parse('http://127.0.0.1:8080'),
    );
  }
}
