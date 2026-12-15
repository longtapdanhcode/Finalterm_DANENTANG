import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import 'package:field_inventory_edge_ai/core/theme/fieldline_theme.dart';
import 'package:field_inventory_edge_ai/core/utils/responsive_layout.dart';
import 'package:field_inventory_edge_ai/core/widgets/fieldline_widgets.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/damage_enums.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/damage_format.dart';

import '../../data/models/audit_record_model.dart';
import '../../domain/entities/audit_condition.dart';
import '../controllers/audit_records_provider.dart';
import '../records_query.dart';
import 'audit_form_screen.dart' show AuditConditionTone;
import 'record_detail_screen.dart';

/// Trang "Phiếu đã lập": xem lại mọi phiếu đã quét, lọc theo thời gian (ngày,
/// tháng, khoảng ngày), trạng thái, tòa nhà, tình trạng, mức hư hỏng; danh
/// sách chia theo tháng → ngày, mỗi nhóm có số phiếu và tổng chi phí.
///
/// Trên app là phiếu trên máy (gồm phiếu tải lại từ đám mây), trên web là
/// phiếu trên Supabase.
class RecordsScreen extends ConsumerStatefulWidget {
  const RecordsScreen({super.key});

  @override
  ConsumerState<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends ConsumerState<RecordsScreen> {
  RecordQuery _q = const RecordQuery();
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(RecordQuery q) => setState(() => _q = q);

  void _reset() {
    _search.clear();
    _set(RecordQuery(newestFirst: _q.newestFirst));
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _q.range,
      helpText: 'Chọn khoảng ngày lập phiếu',
      saveText: 'Áp dụng',
    );
    if (picked != null) {
      _set(_q.copyWith(period: RecordPeriod.range, range: picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(auditRecordsProvider);
    final all = async.value ?? const <AuditRecordModel>[];
    final rows = _q.apply(all, codeOf: recordCode);
    final groups = groupRecordsByMonthDay(rows);
    final totals = RecordTotals.of(rows);
    final desktop = ResponsiveLayout.isDesktop(context);

    final summary = _SummaryCard(
      totals: totals,
      periodLabel: _q.periodLabel(),
      totalAll: all.length,
    );
    final filters = _Filters(
      query: _q,
      all: all,
      search: _search,
      onChanged: _set,
      onPickRange: _pickRange,
      onReset: _reset,
    );
    final list = <Widget>[
      if (async.isLoading && all.isEmpty)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (rows.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 28),
          child: Column(
            children: [
              const Icon(Icons.inbox_outlined, size: 36, color: FlColors.muted),
              const Gap(8),
              Text(
                all.isEmpty
                    ? 'Chưa có phiếu nào. Quét thẻ QR trên bề mặt để lập phiếu đầu tiên.'
                    : 'Không có phiếu phù hợp bộ lọc.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: FlColors.muted),
              ),
              if (_q.isFiltered) ...[
                const Gap(8),
                TextButton(onPressed: _reset, child: const Text('Xoá bộ lọc')),
              ],
            ],
          ),
        ),
      for (final m in groups) ...[
        _MonthHeader(group: m),
        const Gap(8),
        for (final d in m.days) ...[
          _DayHeader(group: d),
          const Gap(6),
          for (final r in d.records) ...[_RecordTile(record: r), const Gap(8)],
          const Gap(6),
        ],
        const Gap(8),
      ],
    ];

    if (desktop) {
      return DesktopPage(
        heading: const DesktopPageHeading(
          title: 'Phiếu đã lập',
          subtitle: 'Xem lại dữ liệu đã quét theo ngày, tháng: số đo, chi phí, gợi ý sửa chữa, ảnh và chữ ký.',
        ),
        children: [
          summary,
          const Gap(16),
          FlCard(child: filters),
          const Gap(16),
          FlCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: list,
            ),
          ),
        ],
      );
    }
    return MobilePage(
      title: 'Phiếu đã lập',
      subtitle: '${all.length} phiếu trên máy',
      showBack: true,
      children: [summary, const Gap(14), filters, const Gap(16), ...list],
    );
  }
}

/// Tổng hợp các phiếu đang hiện theo bộ lọc.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.totals,
    required this.periodLabel,
    required this.totalAll,
  });

  final RecordTotals totals;
  final String periodLabel;
  final int totalAll;

  @override
  Widget build(BuildContext context) {
    final t = totals;
    Widget stat(String label, String value, {Color? color, Key? key}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: FlColors.muted),
        ),
        const Gap(2),
        Text(
          value,
          key: key,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
    return FlCard(
      key: const Key('records-summary'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.event_note_outlined,
                size: 18,
                color: FlColors.muted,
              ),
              const Gap(8),
              Expanded(
                child: Text(
                  periodLabel,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${t.count}/$totalAll phiếu',
                style: const TextStyle(fontSize: 12, color: FlColors.muted),
              ),
            ],
          ),
          const Gap(12),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              stat('Số phiếu', '${t.count}', key: const Key('summary-count')),
              stat(
                'Chi phí ước tính',
                formatVnd(t.cost),
                color: FlColors.primary,
                key: const Key('summary-cost'),
              ),
            ],
          ),
          const Gap(12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              StatusPill(label: 'Nặng: ${t.severe}', tone: FlTone.danger),
              StatusPill(label: 'Vừa: ${t.moderate}', tone: FlTone.warning),
              StatusPill(label: 'Nhẹ: ${t.light}', tone: FlTone.info),
              if (t.drafts > 0)
                StatusPill(label: 'Nháp: ${t.drafts}', tone: FlTone.neutral),
              if (t.pending > 0)
                StatusPill(
                  label: 'Chờ đồng bộ: ${t.pending}',
                  tone: FlTone.neutral,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.query,
    required this.all,
    required this.search,
    required this.onChanged,
    required this.onPickRange,
    required this.onReset,
  });

  final RecordQuery query;
  final List<AuditRecordModel> all;
  final TextEditingController search;
  final ValueChanged<RecordQuery> onChanged;
  final VoidCallback onPickRange;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final q = query;
    final months = monthsWithRecords(all);
    final areas = areasOf(all);
    final extraActive = [
      q.area != null,
      q.condition != null,
      q.severity != RecordSeverityFilter.all,
      !q.newestFirst,
    ].where((b) => b).length;

    Widget chip(String label, bool selected, VoidCallback onTap, {Key? key}) =>
        ChoiceChip(
          key: key,
          label: Text(label),
          selected: selected,
          onSelected: (_) => onTap(),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('records-search'),
          controller: search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: 'Tìm mã phiếu, mã bề mặt, phòng, người ký…',
            suffixIcon: q.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Xoá',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      search.clear();
                      onChanged(q.copyWith(text: ''));
                    },
                  ),
          ),
          onChanged: (v) => onChanged(q.copyWith(text: v)),
        ),
        const Gap(14),
        const _FilterLabel('Thời gian'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in [
              RecordPeriod.all,
              RecordPeriod.today,
              RecordPeriod.last7Days,
              RecordPeriod.thisMonth,
            ])
              chip(
                p.label,
                q.period == p,
                () => onChanged(q.copyWith(period: p)),
                key: Key('period-${p.name}'),
              ),
            PopupMenuButton<DateTime>(
              key: const Key('period-month'),
              tooltip: 'Chọn tháng',
              enabled: months.isNotEmpty,
              onSelected: (m) =>
                  onChanged(q.copyWith(period: RecordPeriod.month, month: m)),
              itemBuilder: (_) => [
                for (final (m, n) in months)
                  PopupMenuItem(
                    value: m,
                    child: Text('Tháng ${monthLabel(m)}  ($n phiếu)'),
                  ),
              ],
              child: IgnorePointer(
                child: ChoiceChip(
                  avatar: const Icon(Icons.calendar_month_outlined, size: 16),
                  label: Text(
                    q.period == RecordPeriod.month && q.month != null
                        ? 'Tháng ${monthLabel(q.month!)}'
                        : 'Chọn tháng',
                  ),
                  selected: q.period == RecordPeriod.month,
                  onSelected: (_) {},
                ),
              ),
            ),
            ChoiceChip(
              key: const Key('period-range'),
              avatar: const Icon(Icons.date_range_outlined, size: 16),
              label: Text(
                q.period == RecordPeriod.range && q.range != null
                    ? q.periodLabel()
                    : 'Khoảng ngày',
              ),
              selected: q.period == RecordPeriod.range,
              onSelected: (_) => onPickRange(),
            ),
          ],
        ),
        const Gap(12),
        const _FilterLabel('Trạng thái'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in RecordStatusFilter.values)
              chip(
                '${s.label} (${all.where(s.matches).length})',
                q.status == s,
                () => onChanged(q.copyWith(status: s)),
                key: Key('status-${s.name}'),
              ),
          ],
        ),
        const Gap(4),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('more-filters'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 4),
            title: Text(
              extraActive == 0
                  ? 'Bộ lọc khác'
                  : 'Bộ lọc khác ($extraActive đang bật)',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            children: [
              _Dropdown<String?>(
                key: const Key('filter-area'),
                label: 'Tòa nhà / khu',
                value: q.area,
                items: [(null, 'Mọi tòa nhà'), for (final a in areas) (a, a)],
                onChanged: (a) => onChanged(
                  a == null ? q.copyWith(clearArea: true) : q.copyWith(area: a),
                ),
              ),
              const Gap(10),
              _Dropdown<AuditCondition?>(
                key: const Key('filter-condition'),
                label: 'Tình trạng',
                value: q.condition,
                items: [
                  (null, 'Mọi tình trạng'),
                  for (final c in AuditCondition.values) (c, c.label),
                ],
                onChanged: (c) => onChanged(
                  c == null
                      ? q.copyWith(clearCondition: true)
                      : q.copyWith(condition: c),
                ),
              ),
              const Gap(10),
              _Dropdown<RecordSeverityFilter>(
                key: const Key('filter-severity'),
                label: 'Mức hư hỏng nặng nhất',
                value: q.severity,
                items: [
                  for (final s in RecordSeverityFilter.values) (s, s.label),
                ],
                onChanged: (s) => onChanged(q.copyWith(severity: s)),
              ),
              const Gap(10),
              _Dropdown<bool>(
                key: const Key('filter-sort'),
                label: 'Sắp xếp',
                value: q.newestFirst,
                items: const [
                  (true, 'Mới nhất trước'),
                  (false, 'Cũ nhất trước'),
                ],
                onChanged: (v) => onChanged(q.copyWith(newestFirst: v)),
              ),
            ],
          ),
        ),
        if (q.isFiltered)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('reset-filters'),
              onPressed: onReset,
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
              label: const Text('Xoá bộ lọc'),
            ),
          ),
      ],
    );
  }
}

class _FilterLabel extends StatelessWidget {
  const _FilterLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: FlColors.muted,
      ),
    ),
  );
}

class _Dropdown<T> extends StatelessWidget {
  const _Dropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<T>(
      // Dựng lại khi giá trị đổi từ ngoài (Xoá bộ lọc).
      key: ValueKey(value),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final (v, text) in items)
          DropdownMenuItem<T>(value: v, child: Text(text)),
      ],
      onChanged: (v) => onChanged(v as T),
    );
  }
}

String _countCost(RecordTotals t) =>
    '${t.count} phiếu${t.cost > 0 ? ' · ${formatVnd(t.cost)}' : ''}';

class _MonthHeader extends StatelessWidget {
  const _MonthHeader({required this.group});

  final RecordMonthGroup group;

  @override
  Widget build(BuildContext context) {
    final m = group.month;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: FlColors.primarySoft,
        borderRadius: BorderRadius.circular(FlRadius.control),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              m == null ? 'Không rõ thời gian' : 'Tháng ${monthLabel(m)}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: FlColors.primary,
              ),
            ),
          ),
          Text(
            _countCost(group.totals),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: FlColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.group});

  final RecordDayGroup group;

  @override
  Widget build(BuildContext context) {
    final d = group.day;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              d == null ? 'Không rõ ngày' : dayHeading(d),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            _countCost(group.totals),
            style: const TextStyle(fontSize: 12, color: FlColors.muted),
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

class _RecordTile extends StatelessWidget {
  const _RecordTile({required this.record});

  final AuditRecordModel record;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final condition = AuditCondition.fromCode(r.condition);
    final severity = recordWorstSeverity(r);
    final t = r.timestamp;
    final photos = r.photoFiles?.length ?? 0;
    final place = [
      if (r.location?.isNotEmpty ?? false) r.location!,
      if (r.area?.isNotEmpty ?? false) r.area!,
    ].join(' · ');
    const muted = TextStyle(fontSize: 12, color: FlColors.muted);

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
                Row(
                  children: [
                    Text(
                      recordCode(r),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: FlColors.muted,
                      ),
                    ),
                    const Spacer(),
                    if (t != null) Text(flTime(t), style: muted),
                  ],
                ),
                const Gap(3),
                Text(
                  r.assetName ??
                      r.aiDetectedLabel ??
                      r.scanCode ??
                      'Không có mã',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (place.isNotEmpty) ...[
                  const Gap(2),
                  Text(
                    place,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ],
                const Gap(8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (r.isDraft)
                      const StatusPill(label: 'Bản nháp', tone: FlTone.warning)
                    else if (condition != null)
                      StatusPill(label: condition.label, tone: condition.tone),
                    if (severity != null)
                      StatusPill(
                        label: 'Mức ${severity.label.toLowerCase()}',
                        tone: _severityTone(severity),
                      ),
                    if (r.estimatedCost != null)
                      Text(
                        formatVnd(r.estimatedCost!),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: FlColors.primary,
                        ),
                      ),
                    if (photos > 0)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.photo_outlined,
                            size: 14,
                            color: FlColors.muted,
                          ),
                          const Gap(3),
                          Text('$photos', style: muted),
                        ],
                      ),
                    if (!r.isDraft)
                      Icon(
                        r.isSynced
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_upload_outlined,
                        size: 15,
                        color: r.isSynced ? FlColors.primary : FlColors.muted,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: FlColors.muted),
        ],
      ),
    );
  }
}
