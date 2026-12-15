import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

import 'package:field_inventory_edge_ai/core/theme/fieldline_theme.dart';
import 'package:field_inventory_edge_ai/core/utils/responsive_layout.dart';
import 'package:field_inventory_edge_ai/core/widgets/fieldline_widgets.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/damage_enums.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/surface_assessment.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/damage_format.dart';

import '../../data/evidence_photo_store.dart';
import '../../data/models/audit_record_model.dart';
import '../../domain/entities/audit_condition.dart';
import '../controllers/audit_records_provider.dart';
import 'audit_form_screen.dart' show AuditConditionTone;

/// Mở một phiếu từ các danh sách: bản nháp thì mở lại để ký, phiếu đã ký thì
/// xem chi tiết.
void openAuditRecord(BuildContext context, AuditRecordModel record) {
  if (record.isDraft) {
    context.push('/audit-form', extra: {'draftId': record.id});
  } else {
    context.push('/records/${record.id}');
  }
}

/// Mã phiếu hiển thị, ví dụ "KK-2026-007".
String recordCode(AuditRecordModel r) =>
    'KK-${(r.timestamp ?? DateTime.now()).year}-${r.id.toString().padLeft(3, '0')}';

/// Xem lại toàn bộ dữ liệu của một phiếu đã lập: bề mặt, kết quả đo, chi phí,
/// gợi ý sửa chữa, ảnh minh chứng và chữ ký. Dùng chung cho app và bản web
/// (bản web đọc phiếu từ Supabase qua `consoleOverrides`).
class RecordDetailScreen extends ConsumerWidget {
  const RecordDetailScreen({super.key, required this.recordId});

  final int recordId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = ref.watch(auditRecordsProvider);
    final record = records.value?.where((r) => r.id == recordId).firstOrNull;
    final desktop = ResponsiveLayout.isDesktop(context);

    final List<Widget> body;
    if (record == null) {
      body = [
        if (records.isLoading)
          const Center(child: CircularProgressIndicator())
        else
          const FlCard(
            child: Text(
              'Không tìm thấy phiếu. Phiếu có thể đã bị xoá hoặc danh sách '
              'vừa được tải lại.',
            ),
          ),
      ];
    } else {
      body = _sections(context, record);
    }

    final title = record == null
        ? 'Chi tiết phiếu'
        : 'Phiếu ${recordCode(record)}';
    if (desktop) {
      return DesktopPage(
        heading: DesktopPageHeading(
          title: title,
          subtitle: record == null
              ? 'Xem lại dữ liệu đã quét và đánh giá.'
              : '${_title(record)} • ${_when(record)}',
          action: OutlinedButton.icon(
            onPressed: () =>
                context.canPop() ? context.pop() : context.go('/reports'),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('Quay lại'),
          ),
        ),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: body,
              ),
            ),
          ),
        ],
      );
    }
    return MobilePage(
      title: title,
      subtitle: record == null ? null : _when(record),
      showBack: true,
      bottomAction: record != null && record.isDraft
          ? MobilePrimaryButton(
              label: 'Tiếp tục & ký xác nhận',
              onPressed: () => openAuditRecord(context, record),
            )
          : null,
      children: body,
    );
  }

  static String _title(AuditRecordModel r) =>
      r.assetName ?? r.aiDetectedLabel ?? r.scanCode ?? 'Không có mã';

  static String _when(AuditRecordModel r) {
    final t = r.timestamp;
    return t == null ? 'Không rõ thời gian' : '${flTime(t)}, ${flDate(t)}';
  }

  List<Widget> _sections(BuildContext context, AuditRecordModel r) {
    final a = r.surfaceAssessment;
    final condition = AuditCondition.fromCode(r.condition);
    final status = r.isDraft
        ? const StatusPill(label: 'Bản nháp • chưa ký', tone: FlTone.warning)
        : r.isSynced
        ? const StatusPill(label: 'Đã đồng bộ', tone: FlTone.success)
        : const StatusPill(label: 'Chờ đồng bộ', tone: FlTone.info);
    return [
      _Section(
        title: 'Bề mặt',
        trailing: status,
        children: [
          _Line(
            'Mã bề mặt',
            r.scanCode?.isNotEmpty == true ? r.scanCode! : '—',
          ),
          _Line('Tên', r.assetName ?? '—'),
          _Line('Loại bề mặt', r.aiDetectedLabel ?? '—'),
          _Line('Tòa nhà / khu', r.area ?? '—'),
          _Line('Phòng / vị trí', r.location ?? '—'),
          _Line(
            'Tình trạng',
            condition?.label ?? r.condition ?? '—',
            pill: condition?.tone,
          ),
        ],
      ),
      if (a != null) ...[
        const Gap(14),
        _AssessmentSection(assessment: a),
        const Gap(14),
        _SuggestionSection(assessment: a),
        if (a.measurements.isNotEmpty) ...[
          const Gap(14),
          _MeasurementSection(assessment: a),
        ],
      ],
      if (r.notes?.trim().isNotEmpty ?? false) ...[
        const Gap(14),
        _Section(title: 'Ghi chú', children: [Text(r.notes!.trim())]),
      ],
      const Gap(14),
      _PhotoSection(names: r.photoFiles ?? const []),
      const Gap(14),
      _SignatureSection(record: r),
      const Gap(24),
    ];
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.trailing});

  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return FlCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const Gap(12),
          ...children,
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.pill});

  final String label;
  final String value;
  final FlTone? pill;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, color: FlColors.muted),
            ),
          ),
          Expanded(
            child: pill == null
                ? Text(value, style: const TextStyle(fontSize: 14))
                : Align(
                    alignment: Alignment.centerLeft,
                    child: StatusPill(label: value, tone: pill!),
                  ),
          ),
        ],
      ),
    );
  }
}

FlTone _severityTone(DamageSeverity s) => switch (s) {
  DamageSeverity.light => FlTone.info,
  DamageSeverity.moderate => FlTone.warning,
  DamageSeverity.severe => FlTone.danger,
};

String _withCm(double q, MeasureUnit unit) =>
    unit == MeasureUnit.meter ? formatLengthWithCm(q) : formatAreaWithCm2(q);

class _AssessmentSection extends StatelessWidget {
  const _AssessmentSection({required this.assessment});

  final SurfaceAssessment assessment;

  @override
  Widget build(BuildContext context) {
    final a = assessment;
    return _Section(
      title: 'Đánh giá hư hỏng & chi phí',
      children: [
        _Line('Chất liệu', a.material.label),
        _Line(
          'Diện tích bề mặt',
          formatQuantity(a.surfaceAreaM2, MeasureUnit.squareMeter),
        ),
        _Line('Điểm tình trạng', '${a.conditionScore.round()}/100'),
        const Divider(height: 20),
        if (a.items.isEmpty && a.extras.isEmpty)
          const Text('Không ghi nhận hư hỏng trên bề mặt này.'),
        for (final i in a.items) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  i.type.label,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              StatusPill(
                label: '${i.severity.label} · ${i.damageIndex.round()}',
                tone: _severityTone(i.severity),
              ),
            ],
          ),
          const Gap(4),
          Text(
            'Đo được: ${_withCm(i.measuredQuantity, i.type.unit)}'
            '${i.regionCount > 1 ? ' (${i.regionCount} vùng)' : ''}',
            style: const TextStyle(fontSize: 12, color: FlColors.muted),
          ),
          Text(
            i.hasPrice
                ? 'Tính tiền: ${formatQuantity(i.billedQuantity, i.type.unit)} × '
                      '${formatVnd(i.unitPrice!)} = ${formatVnd(i.estimatedCost!)}'
                : 'Chưa có đơn giá cho mức này',
            style: TextStyle(
              fontSize: 12,
              color: i.hasPrice ? FlColors.muted : FlColors.warning,
            ),
          ),
          if (i.fullSurface)
            const Text(
              'Hư hỏng lan rộng: tính xử lý toàn bộ bề mặt',
              style: TextStyle(fontSize: 12, color: FlColors.warning),
            ),
          const Gap(12),
        ],
        for (final e in a.extras) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  e.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              const StatusPill(label: 'Nhập tay', tone: FlTone.neutral),
            ],
          ),
          const Gap(4),
          Text(
            '${formatDecimal(e.quantity)} ${e.unit} × ${formatVnd(e.unitPrice)} = ${formatVnd(e.cost)}',
            style: const TextStyle(fontSize: 12, color: FlColors.muted),
          ),
          const Gap(12),
        ],
        const Divider(height: 8),
        const Gap(8),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Chi phí ước tính',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              formatVnd(a.totalCost),
              key: const Key('detail-total'),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: FlColors.primary,
              ),
            ),
          ],
        ),
        if (a.usesSampleRates) ...[
          const Gap(6),
          const Text(
            'Tính theo bảng giá minh hoạ, chưa phải giá thật của nhà trường.',
            style: TextStyle(fontSize: 12, color: FlColors.warning),
          ),
        ],
      ],
    );
  }
}

/// Phương án sửa chữa lấy từ bảng đơn giá lúc lập phiếu (cột `method`).
class _SuggestionSection extends StatelessWidget {
  const _SuggestionSection({required this.assessment});

  final SurfaceAssessment assessment;

  @override
  Widget build(BuildContext context) {
    final a = assessment;
    final lines = <(String, String)>[
      for (final i in a.items)
        (
          '${i.type.label} – ${i.severity.label}',
          i.method.isNotEmpty
              ? i.method
              : 'Chưa có phương án trong bảng đơn giá cho mức này.',
        ),
      for (final e in a.extras)
        (e.name, 'Hạng mục nhập tay, theo đơn giá tự nhập.'),
    ];
    return _Section(
      title: 'Gợi ý sửa chữa',
      children: [
        if (lines.isEmpty)
          const Text('Không có hư hỏng cần sửa.')
        else
          for (final (i, (title, method)) in lines.indexed) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: FlColors.primarySoft,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: FlColors.primary,
                    ),
                  ),
                ),
                const Gap(10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Gap(2),
                      Text(method, key: Key('suggestion-$i')),
                    ],
                  ),
                ),
              ],
            ),
            const Gap(12),
          ],
      ],
    );
  }
}

class _MeasurementSection extends StatelessWidget {
  const _MeasurementSection({required this.assessment});

  final SurfaceAssessment assessment;

  static String _source(DamageMeasurement m) => switch (m.source) {
    MeasurementSource.ai =>
      m.confidence == null
          ? 'AI đo'
          : 'AI đo • tin cậy ${(m.confidence! * 100).round()}%',
    MeasurementSource.edited => 'AI đo, người kiểm kê đã sửa',
    MeasurementSource.manual => 'Nhập tay',
  };

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Số đo từng vùng',
      children: [
        for (final m in assessment.measurements)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.type.label),
                      Text(
                        _withCm(m.quantity, m.type.unit),
                        style: const TextStyle(
                          fontSize: 12,
                          color: FlColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusPill(
                  label: _source(m),
                  tone: m.source == MeasurementSource.manual
                      ? FlTone.neutral
                      : FlTone.info,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PhotoSection extends ConsumerWidget {
  const _PhotoSection({required this.names});

  final List<String> names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(evidencePhotoStoreProvider);
    return _Section(
      title: 'Ảnh minh chứng',
      children: [
        if (names.isEmpty)
          const Text(
            'Phiếu không có ảnh minh chứng.',
            style: TextStyle(color: FlColors.muted),
          )
        else
          FutureBuilder<Map<String, Uint8List>>(
            future: store.readAll(names),
            builder: (context, snap) {
              if (!snap.hasData) return const LinearProgressIndicator();
              final photos = snap.data!;
              if (photos.isEmpty) {
                return const Text(
                  'Không tải được ảnh (ảnh đã bị xoá hoặc chưa có mạng).',
                  style: TextStyle(color: FlColors.muted),
                );
              }
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final bytes in photos.values)
                    GestureDetector(
                      onTap: () => _showPhoto(context, bytes),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(FlRadius.control),
                        child: Image.memory(
                          bytes,
                          width: 150,
                          height: 150,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  static void _showPhoto(BuildContext context, Uint8List bytes) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(child: Image.memory(bytes)),
      ),
    );
  }
}

class _SignatureSection extends StatelessWidget {
  const _SignatureSection({required this.record});

  final AuditRecordModel record;

  @override
  Widget build(BuildContext context) {
    final bytes = record.signatureBytes;
    final url = record.signatureUrl;
    final Widget image;
    if (bytes != null && bytes.isNotEmpty) {
      image = Image.memory(Uint8List.fromList(bytes), height: 120);
    } else if (url != null && url.startsWith('http')) {
      image = Image.network(
        url,
        height: 120,
        errorBuilder: (_, _, _) => const Text(
          'Không tải được ảnh chữ ký.',
          style: TextStyle(color: FlColors.muted),
        ),
      );
    } else {
      image = Text(
        record.isDraft
            ? 'Phiếu chưa ký.'
            : 'Phiếu đã ký (không có ảnh chữ ký).',
        style: const TextStyle(color: FlColors.muted),
      );
    }
    return _Section(
      title: 'Xác nhận',
      children: [
        _Line('Người ký', record.signerName ?? '—'),
        _Line('Chức vụ', record.signerRole ?? '—'),
        const Gap(4),
        Align(alignment: Alignment.centerLeft, child: image),
      ],
    );
  }
}
