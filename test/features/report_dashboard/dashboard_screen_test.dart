import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/evidence_fakes.dart';

import 'package:field_inventory_edge_ai/features/offline_audit/data/cloud_record_restorer.dart';
import 'package:field_inventory_edge_ai/core/network/connectivity_provider.dart';
import 'package:field_inventory_edge_ai/features/asset_catalog/data/models/asset_model.dart';
import 'package:field_inventory_edge_ai/features/asset_catalog/domain/repositories/asset_catalog_repository.dart';
import 'package:field_inventory_edge_ai/features/asset_catalog/presentation/controllers/asset_catalog_providers.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/models/audit_record_model.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/repositories/isar_audit_repository_impl.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/repositories/supabase_sync_repository_impl.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/data/sync_settings_store.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/domain/repositories/audit_repository.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/domain/repositories/sync_repository.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/controllers/audit_records_provider.dart';
import 'package:field_inventory_edge_ai/features/offline_audit/presentation/screens/sync_screen.dart';
import 'package:field_inventory_edge_ai/features/report_dashboard/presentation/screens/dashboard_screen.dart';
import 'package:field_inventory_edge_ai/features/report_dashboard/presentation/screens/reports_screen.dart';
import 'package:field_inventory_edge_ai/features/auth/presentation/auth_providers.dart';

import '../../helpers/auth_fakes.dart';

class MockAuditRepository implements AuditRepository {
  @override
  Future<void> deleteRecord(int id) async {}

  bool exportCalled = false;
  List<AuditRecordModel> records = [];

  @override
  Future<void> saveRecord(AuditRecordModel record) async {
    records.add(record);
  }

  @override
  Future<List<AuditRecordModel>> getAllRecords() async {
    return records;
  }

  @override
  Future<Uint8List> exportPdfReport() async {
    exportCalled = true;
    return Uint8List.fromList([37, 80, 68, 70, 45]); // %PDF-
  }
}

class MockSyncRepository implements SyncRepository {
  @override
  Future<String> uploadEvidencePhoto(List<int> bytes) async =>
      'https://example.test/evidence.jpg';

  bool syncCalled = false;

  @override
  Future<String?> uploadSignature(List<int> bytes) async => null;

  @override
  Future<void> syncPendingRecords(List<AuditRecordModel> records) async {
    syncCalled = true;
    for (final r in records) {
      r.isSynced = true;
    }
  }
}

class MemorySyncSettingsStore implements SyncSettingsStore {
  SyncSettings saved = const SyncSettings();

  @override
  Future<SyncSettings> load() async => saved;

  @override
  Future<void> save(SyncSettings settings) async => saved = settings;
}

class FakeAssetCatalogRepository implements AssetCatalogRepository {
  @override
  Future<void> resolveConflict(
    String code,
    Set<String> useRemoteFields,
  ) async {}

  int syncCalls = 0;

  @override
  Stream<List<AssetModel>> watchAll() => Stream.value(const []);

  @override
  Future<AssetModel?> findByCode(String code) async => null;

  @override
  Future<void> save(AssetModel asset) async {}

  @override
  Future<CatalogSyncResult> sync() async {
    syncCalls++;
    return const CatalogSyncResult(pushed: 0, pulled: 3);
  }
}

void main() {
  group('Dashboard, PDF & Cloud Sync Tests', () {
    late MockAuditRepository mockRepo;
    late MockSyncRepository mockSyncRepo;
    late FakeAssetCatalogRepository catalogRepo;
    late MemorySyncSettingsStore settingsStore;

    setUp(() {
      settingsStore = MemorySyncSettingsStore();
      mockRepo = MockAuditRepository();
      mockSyncRepo = MockSyncRepository();
      catalogRepo = FakeAssetCatalogRepository();
    });

    Future<void> pumpScreen(
      WidgetTester tester,
      Widget screen, {
      Size screenSize = const Size(400, 800),
      bool online = true,
    }) async {
      tester.view.physicalSize = screenSize;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            auditRepositoryProvider.overrideWithValue(mockRepo),
            isarAuditRepositoryProvider.overrideWithValue(mockRepo),
            cloudRecordRestorerProvider.overrideWithValue(
              NoopCloudRecordRestorer(),
            ),
            syncRepositoryProvider.overrideWithValue(mockSyncRepo),
            auditRecordsProvider.overrideWith(
              (ref) => Stream.value(mockRepo.records),
            ),
            isOnlineProvider.overrideWith((ref) => Stream.value(online)),
            assetCatalogRepositoryProvider.overrideWithValue(catalogRepo),
            syncSettingsStoreProvider.overrideWithValue(settingsStore),
            authRepositoryProvider.overrideWithValue(
              FakeAuthRepository(signedInAs: testUser),
            ),
          ],
          child: MaterialApp(home: Scaffold(body: screen)),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Bản nháp hiện ở mục riêng và xoá được sau khi xác nhận', (
      tester,
    ) async {
      mockRepo.records = [
        AuditRecordModel(3)
          ..scanCode = 'NHAP-01'
          ..assetName = 'Máy bơm nháp'
          ..quantity = 1
          ..timestamp = DateTime.now(),
      ];

      await pumpScreen(
        tester,
        const DashboardScreen(),
        screenSize: const Size(420, 2400),
      );

      expect(find.text('BẢN NHÁP CHỜ KÝ'), findsOneWidget);
      expect(find.textContaining('Bản nháp, chạm để ký'), findsOneWidget);

      await tester.tap(find.byTooltip('Xoá bản nháp'));
      await tester.pumpAndSettle();
      expect(find.text('Xoá bản nháp?'), findsOneWidget);

      // Huỷ thì giữ nguyên bản nháp.
      await tester.tap(find.text('Huỷ'));
      await tester.pumpAndSettle();
      expect(find.text('Xoá bản nháp?'), findsNothing);
      expect(mockRepo.records, hasLength(1));
    });

    testWidgets('Mobile dashboard shows pending records', (tester) async {
      mockRepo.records = [
        AuditRecordModel(1)
          ..scanCode = 'QR-PENDING'
          ..quantity = 2
          ..timestamp = DateTime.now()
          ..signatureBytes = [1, 2, 3]
          ..isSynced = false,
      ];

      await pumpScreen(tester, const DashboardScreen());

      expect(find.text('Tổng quan'), findsOneWidget);
      expect(
        find.text('1 phiếu chờ đồng bộ • lưu trên thiết bị'),
        findsOneWidget,
      );
      expect(find.text('Quét bề mặt'), findsOneWidget);
    });

    testWidgets('Desktop dashboard lists recent audit records', (tester) async {
      mockRepo.records = [
        AuditRecordModel(7)
          ..scanCode = 'DESK-01'
          ..aiDetectedLabel = 'Động cơ điện'
          ..quantity = 10
          ..timestamp = DateTime(2026, 10, 22)
          ..signatureBytes = [1, 2, 3]
          ..isSynced = false,
      ];

      await pumpScreen(
        tester,
        const DashboardScreen(),
        screenSize: const Size(1440, 1000),
      );

      expect(find.text('Tổng quan hiện trường'), findsOneWidget);
      expect(find.text('KK-2026-007'), findsOneWidget);
      expect(find.text('Chờ đồng bộ'), findsWidgets);
    });

    testWidgets('Sync screen "Đồng bộ ngay" triggers sync', (tester) async {
      mockRepo.records = [
        AuditRecordModel(1)
          ..scanCode = 'DESK-01'
          ..quantity = 10
          ..signatureBytes = [1, 2, 3]
          ..isSynced = false,
      ];

      await pumpScreen(
        tester,
        const SyncScreen(),
        screenSize: const Size(1440, 1000),
      );

      await tester.tap(find.text('Đồng bộ ngay'));
      await tester.pumpAndSettle();

      expect(mockSyncRepo.syncCalled, isTrue);
      expect(catalogRepo.syncCalls, 1);
      expect(
        find.text('Đã đồng bộ 1 phiếu lên đám mây. Danh mục: 3 bề mặt.'),
        findsOneWidget,
      );
    });

    testWidgets('Tắt tự đồng bộ được lưu lại và báo rõ trên màn Đồng bộ', (
      tester,
    ) async {
      await pumpScreen(
        tester,
        const SyncScreen(),
        screenSize: const Size(1440, 1000),
      );

      expect(find.text('Phiếu đã ký tự gửi lên khi có mạng.'), findsOneWidget);

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();

      expect(settingsStore.saved.autoSync, isFalse);
      expect(
        find.text('Đang tắt: phiếu chỉ gửi khi bấm "Đồng bộ ngay".'),
        findsOneWidget,
      );
    });

    testWidgets('Offline: sync is skipped and user is told why', (
      tester,
    ) async {
      mockRepo.records = [
        AuditRecordModel(1)
          ..scanCode = 'OFF-01'
          ..quantity = 1
          ..signatureBytes = [1, 2, 3]
          ..isSynced = false,
      ];

      await pumpScreen(
        tester,
        const SyncScreen(),
        screenSize: const Size(1440, 1000),
        online: false,
      );

      expect(
        find.textContaining('Thiết bị đang ngoại tuyến • 1 phiếu'),
        findsOneWidget,
      );

      await tester.tap(find.text('Đồng bộ ngay'));
      await tester.pumpAndSettle();

      expect(mockSyncRepo.syncCalled, isFalse);
      expect(catalogRepo.syncCalls, 0);
      expect(
        find.text(
          'Thiết bị đang ngoại tuyến. Phiếu vẫn được lưu trên máy và sẽ đồng bộ khi có mạng.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Reports screen exports PDF', (tester) async {
      await pumpScreen(
        tester,
        const ReportsScreen(),
        screenSize: const Size(1440, 1000),
      );

      await tester.tap(find.text('Xuất báo cáo PDF'));
      await tester.pump();

      // Xuất theo kỳ đang chọn: báo đang tạo PDF (hộp chia sẻ không có trong test).
      expect(find.text('Đang tạo báo cáo PDF...'), findsOneWidget);
    });
  });
}
