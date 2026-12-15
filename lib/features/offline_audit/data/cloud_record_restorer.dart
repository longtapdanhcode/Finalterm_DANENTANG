import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:isar_plus/isar_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:field_inventory_edge_ai/core/database/local_db_init.dart';
import 'package:field_inventory_edge_ai/core/network/supabase_provider.dart';
import 'package:field_inventory_edge_ai/features/cloud_console/data/cloud_console_data.dart';

import 'models/audit_record_model.dart';
import 'models/cloud_audit_record_model.dart';

/// Khoá nhận ra cùng một phiếu trên máy và trên đám mây: mã bề mặt và thời
/// điểm lập (tới giây, vì hai nơi lưu độ chính xác khác nhau).
String recordMatchKey(String? scanCode, DateTime? timestamp) =>
    '${scanCode ?? ''}|${timestamp == null ? '' : timestamp.toUtc().millisecondsSinceEpoch ~/ 1000}';

/// Chọn các phiếu trên đám mây chưa có trên máy.
List<CloudAuditRecordModel> missingCloudRecords(
  List<CloudAuditRecordModel> cloud,
  List<AuditRecordModel> local,
) {
  final keys = {for (final r in local) recordMatchKey(r.scanCode, r.timestamp)};
  return [
    for (final c in cloud)
      if (!keys.contains(
        recordMatchKey(c.scanCode, DateTime.tryParse(c.timestamp)),
      ))
        c,
  ];
}

/// Tải lại các phiếu của chính tài khoản đang đăng nhập từ đám mây về máy
/// (ví dụ sau khi cài lại app), để xem lại và tính vào Tổng quan/Báo cáo.
abstract class CloudRecordRestorer {
  /// Trả về số phiếu vừa thêm vào máy, hoặc `null` khi chưa đăng nhập.
  Future<int?> restoreOwnRecords();
}

/// Bản dùng Supabase. Phiếu tải về là phiếu đã ký, đã đồng bộ; ảnh minh chứng
/// là đường dẫn công khai.
class SupabaseCloudRecordRestorer implements CloudRecordRestorer {
  SupabaseCloudRecordRestorer(this._client, this._isar);

  final SupabaseClient _client;
  final Isar _isar;

  @override
  Future<int?> restoreOwnRecords() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return null;
    final rows = await _client
        .from('audit_records')
        .select()
        .eq('created_by', uid)
        .order('timestamp')
        .limit(2000);
    final cloud = [for (final r in rows) CloudAuditRecordModel.fromJson(r)];
    final local = _isar.auditRecordModels.where().findAll();
    final missing = [
      for (final c in missingCloudRecords(cloud, local))
        cloudToAuditRecord(c, 0),
    ];
    if (missing.isEmpty) return 0;
    await _isar.writeAsync((isar) {
      for (final r in missing) {
        isar.auditRecordModels.put(
          r.copyWithId(isar.auditRecordModels.autoIncrement()),
        );
      }
    });
    return missing.length;
  }
}

final cloudRecordRestorerProvider = Provider<CloudRecordRestorer>(
  (ref) => SupabaseCloudRecordRestorer(
    ref.watch(supabaseClientProvider),
    ref.watch(isarInstanceProvider),
  ),
);
