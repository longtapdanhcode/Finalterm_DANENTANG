import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../data/cloud_record_restorer.dart';
import '../../data/repositories/isar_audit_repository_impl.dart';
import '../../data/repositories/supabase_sync_repository_impl.dart';

part 'sync_controller.g.dart';

/// Controller quản lý luồng đồng bộ bản ghi kiểm kê ngoại tuyến lên Cloud Supabase.
///
/// Giữ sống suốt vòng đời app: đồng bộ có thể được gọi từ màn không theo dõi
/// provider này (ví dụ màn Tài sản), và một provider tự huỷ sẽ bị dọn ngay
/// giữa chừng, gây lỗi "Cannot use the Ref ... after it has been disposed".
@Riverpod(keepAlive: true)
class SyncController extends _$SyncController {
  @override
  FutureOr<void> build() {
    // Trạng thái ban đầu: idle
  }

  bool _restored = false;

  /// Lần đồng bộ đầu tiên trong phiên: tải về các phiếu của tài khoản đang có
  /// trên đám mây mà máy chưa có (cài lại app, đổi máy). Lỗi thì bỏ qua để
  /// lần sau thử lại, không chặn việc đẩy phiếu lên.
  Future<void> _restoreFromCloud() async {
    if (_restored) return;
    try {
      final added = await ref
          .read(cloudRecordRestorerProvider)
          .restoreOwnRecords();
      if (added == null) return; // chưa đăng nhập: thử lại lần sau
      _restored = true;
      if (added > 0) {
        debugPrint('[SyncController] Đã tải lại $added phiếu từ đám mây.');
      }
    } catch (e) {
      debugPrint('[SyncController] Chưa tải lại được phiếu từ đám mây: $e');
    }
  }

  /// Đồng bộ tất cả bản ghi chưa được đồng bộ (`isSynced == false`) lên Supabase.
  ///
  /// Trả về số lượng bản ghi đã đồng bộ thành công.
  ///
  /// [skipRecordsWithPhotos] để lại các phiếu có ảnh minh chứng trong hàng chờ
  /// (tự đồng bộ trên mạng di động khi bật "Chỉ tải ảnh qua Wi-Fi").
  Future<int> syncAll({bool skipRecordsWithPhotos = false}) async {
    state = const AsyncLoading();
    await _restoreFromCloud();

    try {
      final auditRepo = ref.read(isarAuditRepositoryProvider);
      final allRecords = await auditRepo.getAllRecords();
      final pendingRecords = allRecords
          .where((r) => !r.isSynced && !r.isDraft)
          .where((r) => !skipRecordsWithPhotos || !r.hasPhotos)
          .toList();

      if (pendingRecords.isEmpty) {
        state = const AsyncData(null);
        return 0;
      }

      final syncRepo = ref.read(syncRepositoryProvider);
      await syncRepo.syncPendingRecords(pendingRecords);

      final syncedCount = pendingRecords.where((r) => r.isSynced).length;
      state = const AsyncData(null);
      return syncedCount;
    } catch (e, stackTrace) {
      if (kDebugMode) {
        debugPrint(
          '[SyncController] Lỗi khi đồng bộ lên Supabase: $e\n$stackTrace',
        );
      }
      state = AsyncError(e, stackTrace);
      rethrow;
    }
  }
}
