import 'cloud_sync_service.dart';
import 'local_storage_service.dart';

/// Web build uses [FirebaseCloudSyncService] directly.
CloudSyncService createPlatformCloudSyncService({
  required LocalStorageService storage,
}) {
  return FirebaseCloudSyncService();
}
