import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import 'package:field_inventory_edge_ai/core/theme/fieldline_theme.dart';
import 'package:field_inventory_edge_ai/core/utils/responsive_layout.dart';
import 'package:field_inventory_edge_ai/core/widgets/fieldline_widgets.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/audit_labels.dart';

import '../../data/models/audit_record_model.dart';
import '../../domain/entities/audit_condition.dart';
import '../controllers/audit_records_provider.dart';
import 'audit_form_screen.dart' show AuditConditionTone;
import 'record_detail_screen.dart';

/// Bộ lọc danh sách phiếu.
enum RecordFilter {
  all('Tất cả'),
  signed('Đã ký'),
  drafts('Bản nháp'),
  pending('Chờ đồng bộ');

  const RecordFilter(this.label);

  final String label;

  bool matches(AuditRecordModel r) => switch (this) {
    RecordFilter.all => true,
    RecordFilter.signed => !r.isDraft,
    RecordFilter.drafts => r.isDraft,
    RecordFilter.pending => !r.isDraft && !r.isSynced,
  };
}

/// Lọc phiếu theo bộ lọc và từ khoá (mã, tên, tòa nhà, phòng, người ký).
List<AuditRecordModel> filterRecords(
  List<AuditRecordModel> records,
  RecordFilter filter,
  String query,
) {
  final q = query.trim().toLowerCase();
  return [
    for (final r in records)
      if (filter.matches(r) &&
          (q.isEmpty ||
              [
                recordCode(r),
                r.scanCode,
                r.assetName,
                r.aiDetectedLabel,
                r.area,
                r.location,
                r.signerName,
              ].any((f) => f?.toLowerCase().contains(q) ?? false)))
        r,
  ];
}

/// Danh sách mọi phiếu đã lập để xem lại dữ liệu đã quét. Trên app là phiếu
/// trên máy (gồm phiếu tải lại từ đám mây), trên web là phiếu trên Supabase.
class RecordsScreen extends ConsumerStatefulWidget {
  const RecordsScreen({super.key});

  @override
  ConsumerState<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends ConsumerState<RecordsScreen> {
  RecordFilter _filter = RecordFilter.all;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(auditRecordsProvider);
    final all = async.value ?? const <AuditRecordModel>[];
    final rows = filterRecords(all, _filter, _query);

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('records-search'),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search_rounded),
            hintText: 'Tìm mã phiếu, mã bề mặt, phòng, người ký…',
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        const Gap(10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in RecordFilter.values)
              ChoiceChip(
                label: Text('${f.label} (${all.where(f.matches).length})'),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
          ],
        ),
      ],
    );

    final list = <Widget>[
      if (async.isLoading && all.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text(
            'Không có phiếu phù hợp.',
            style: TextStyle(color: FlColors.muted),
          ),
        ),
      for (final r in rows) ...[_RecordTile(record: r), const Gap(8)],
    ];

    if (ResponsiveLayout.isDesktop(context)) {
      return DesktopPage(
        heading: const DesktopPageHeading(
          title: 'Phiếu đã lập',
          subtitle: 'Xem lại dữ liệu đã quét: số đo, chi phí, gợi ý sửa chữa, ảnh và chữ ký.',
        ),
        children: [
          FlCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [controls, const Gap(16), ...list],
            ),
          ),
        ],
      );
    }
    return MobilePage(
      title: 'Phiếu đã lập',
      subtitle: '${all.length} phiếu',
      showBack: true,
      children: [controls, const Gap(14), ...list],
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.record});

  final AuditRecordModel record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final condition = AuditCondition.fromCode(r.condition);
    final t = r.timestamp;
    return FlCard(
      key: ValueKey('record-${r.id}'),
      padding: const EdgeInsets.all(13),
      onTap: () => openAuditRecord(context, r),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${recordCode(r)}  ·  ${r.assetName ?? r.aiDetectedLabel ?? r.scanCode ?? 'Không có mã'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Gap(3),
                Text(
                  [
                    if (r.location?.isNotEmpty ?? false) r.location!,
                    if (t != null) '${flTime(t)} ${flDate(t)}',
                    auditAmountLabel(r),
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: FlColors.muted),
                ),
              ],
            ),
          ),
          const Gap(8),
          if (r.isDraft)
            const StatusPill(label: 'Nháp', tone: FlTone.warning)
          else if (condition != null)
            StatusPill(label: condition.label, tone: condition.tone),
          const Icon(Icons.chevron_right_rounded, color: FlColors.muted),
        ],
      ),
    );
  }
}
