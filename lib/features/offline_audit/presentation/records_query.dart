import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateTimeRange;

import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/damage_enums.dart';

import '../data/models/audit_record_model.dart';
import '../domain/entities/audit_condition.dart';

/// Trạng thái phiếu.
enum RecordStatusFilter {
  all('Tất cả'),
  signed('Đã ký'),
  drafts('Bản nháp'),
  pending('Chờ đồng bộ');

  const RecordStatusFilter(this.label);

  final String label;

  bool matches(AuditRecordModel r) => switch (this) {
    RecordStatusFilter.all => true,
    RecordStatusFilter.signed => !r.isDraft,
    RecordStatusFilter.drafts => r.isDraft,
    RecordStatusFilter.pending => !r.isDraft && !r.isSynced,
  };
}

/// Khoảng thời gian lập phiếu.
enum RecordPeriod {
  all('Mọi lúc'),
  today('Hôm nay'),
  last7Days('7 ngày qua'),
  thisMonth('Tháng này'),
  month('Theo tháng'),
  range('Khoảng ngày');

  const RecordPeriod(this.label);

  final String label;
}

/// Mức hư hỏng nặng nhất của phiếu (để lọc), hoặc "không hư hỏng".
enum RecordSeverityFilter {
  all('Mọi mức'),
  severe('Nặng'),
  moderate('Vừa'),
  light('Nhẹ'),
  none('Không hư hỏng');

  const RecordSeverityFilter(this.label);

  final String label;

  bool matches(AuditRecordModel r) {
    if (this == RecordSeverityFilter.all) return true;
    final worst = recordWorstSeverity(r);
    return switch (this) {
      RecordSeverityFilter.severe => worst == DamageSeverity.severe,
      RecordSeverityFilter.moderate => worst == DamageSeverity.moderate,
      RecordSeverityFilter.light => worst == DamageSeverity.light,
      RecordSeverityFilter.none => worst == null,
      RecordSeverityFilter.all => true,
    };
  }
}

/// Mức nặng nhất trong đánh giá của phiếu; `null` khi không có hư hỏng.
DamageSeverity? recordWorstSeverity(AuditRecordModel r) {
  try {
    return r.surfaceAssessment?.worstSeverity;
  } catch (_) {
    return null;
  }
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Bộ lọc của trang Phiếu đã lập. Bất biến: mỗi lần đổi tạo bản mới.
@immutable
class RecordQuery {
  const RecordQuery({
    this.text = '',
    this.status = RecordStatusFilter.all,
    this.period = RecordPeriod.all,
    this.month,
    this.range,
    this.area,
    this.condition,
    this.severity = RecordSeverityFilter.all,
    this.newestFirst = true,
  });

  final String text;
  final RecordStatusFilter status;
  final RecordPeriod period;

  /// Tháng đang chọn khi [period] là [RecordPeriod.month] (ngày 1 của tháng).
  final DateTime? month;

  /// Khoảng ngày (tính cả hai đầu) khi [period] là [RecordPeriod.range].
  final DateTimeRange? range;

  /// Tòa nhà / khu (`area` của phiếu); `null` là mọi tòa nhà.
  final String? area;
  final AuditCondition? condition;
  final RecordSeverityFilter severity;
  final bool newestFirst;

  RecordQuery copyWith({
    String? text,
    RecordStatusFilter? status,
    RecordPeriod? period,
    DateTime? month,
    DateTimeRange? range,
    String? area,
    bool clearArea = false,
    AuditCondition? condition,
    bool clearCondition = false,
    RecordSeverityFilter? severity,
    bool? newestFirst,
  }) => RecordQuery(
    text: text ?? this.text,
    status: status ?? this.status,
    period: period ?? this.period,
    month: month ?? this.month,
    range: range ?? this.range,
    area: clearArea ? null : (area ?? this.area),
    condition: clearCondition ? null : (condition ?? this.condition),
    severity: severity ?? this.severity,
    newestFirst: newestFirst ?? this.newestFirst,
  );

  /// Có bộ lọc nào khác mặc định không (để hiện nút "Xoá bộ lọc").
  bool get isFiltered =>
      text.trim().isNotEmpty ||
      status != RecordStatusFilter.all ||
      period != RecordPeriod.all ||
      area != null ||
      condition != null ||
      severity != RecordSeverityFilter.all;

  /// Nhãn ngắn của khoảng thời gian đang chọn.
  String periodLabel() => switch (period) {
    RecordPeriod.month when month != null => 'Tháng ${monthLabel(month!)}',
    RecordPeriod.range when range != null =>
      '${dayLabel(range!.start)} – ${dayLabel(range!.end)}',
    _ => period.label,
  };

  bool _inPeriod(DateTime? t, DateTime now) {
    if (period == RecordPeriod.all) return true;
    if (t == null) return false;
    final d = _day(t);
    final today = _day(now);
    return switch (period) {
      RecordPeriod.all => true,
      RecordPeriod.today => d == today,
      RecordPeriod.last7Days =>
        !d.isBefore(today.subtract(const Duration(days: 6))) &&
            !d.isAfter(today),
      RecordPeriod.thisMonth => t.year == now.year && t.month == now.month,
      RecordPeriod.month =>
        month == null || (t.year == month!.year && t.month == month!.month),
      RecordPeriod.range =>
        range == null ||
            (!d.isBefore(_day(range!.start)) && !d.isAfter(_day(range!.end))),
    };
  }

  bool _matchesText(AuditRecordModel r, String code) {
    final q = text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [
      code,
      r.scanCode,
      r.assetName,
      r.aiDetectedLabel,
      r.area,
      r.location,
      r.signerName,
      r.notes,
    ].any((f) => f?.toLowerCase().contains(q) ?? false);
  }

  /// Lọc và sắp xếp [records]. [codeOf] cho mã phiếu hiển thị (để tìm theo
  /// mã), [now] để tính "Hôm nay", "7 ngày qua"…
  List<AuditRecordModel> apply(
    List<AuditRecordModel> records, {
    required String Function(AuditRecordModel) codeOf,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final result = [
      for (final r in records)
        if (status.matches(r) &&
            _inPeriod(r.timestamp, at) &&
            (area == null || (r.area ?? '') == area) &&
            (condition == null || r.condition == condition!.code) &&
            severity.matches(r) &&
            _matchesText(r, codeOf(r)))
          r,
    ];
    final old = DateTime(0);
    result.sort(
      (a, b) => newestFirst
          ? (b.timestamp ?? old).compareTo(a.timestamp ?? old)
          : (a.timestamp ?? old).compareTo(b.timestamp ?? old),
    );
    return result;
  }
}

/// Tổng hợp một nhóm phiếu: số phiếu, tổng chi phí, số theo mức.
@immutable
class RecordTotals {
  const RecordTotals({
    required this.count,
    required this.cost,
    required this.severe,
    required this.moderate,
    required this.light,
    required this.drafts,
    required this.pending,
  });

  factory RecordTotals.of(Iterable<AuditRecordModel> records) {
    var count = 0, severe = 0, moderate = 0, light = 0, drafts = 0;
    var pending = 0;
    double cost = 0;
    for (final r in records) {
      count++;
      // Bản nháp chưa chốt số nên không cộng tiền.
      if (!r.isDraft) cost += r.estimatedCost ?? 0;
      if (r.isDraft) drafts++;
      if (!r.isDraft && !r.isSynced) pending++;
      switch (recordWorstSeverity(r)) {
        case DamageSeverity.severe:
          severe++;
        case DamageSeverity.moderate:
          moderate++;
        case DamageSeverity.light:
          light++;
        case null:
          break;
      }
    }
    return RecordTotals(
      count: count,
      cost: cost,
      severe: severe,
      moderate: moderate,
      light: light,
      drafts: drafts,
      pending: pending,
    );
  }

  final int count;

  /// Tổng chi phí ước tính của các phiếu đã ký.
  final double cost;
  final int severe;
  final int moderate;
  final int light;
  final int drafts;
  final int pending;
}

/// Phiếu của một ngày.
class RecordDayGroup {
  RecordDayGroup(this.day, this.records);

  /// Ngày (00:00), `null` cho phiếu không rõ thời gian.
  final DateTime? day;
  final List<AuditRecordModel> records;

  late final RecordTotals totals = RecordTotals.of(records);
}

/// Phiếu của một tháng, chia theo ngày.
class RecordMonthGroup {
  RecordMonthGroup(this.month, this.days);

  /// Ngày 1 của tháng, `null` cho phiếu không rõ thời gian.
  final DateTime? month;
  final List<RecordDayGroup> days;

  late final RecordTotals totals = RecordTotals.of(
    days.expand((d) => d.records),
  );
}

/// Chia danh sách đã sắp xếp thành nhóm tháng → ngày, giữ nguyên thứ tự.
List<RecordMonthGroup> groupRecordsByMonthDay(List<AuditRecordModel> sorted) {
  final months = <RecordMonthGroup>[];
  for (final r in sorted) {
    final t = r.timestamp;
    final month = t == null ? null : DateTime(t.year, t.month);
    final day = t == null ? null : _day(t);
    if (months.isEmpty || months.last.month != month) {
      months.add(RecordMonthGroup(month, []));
    }
    final days = months.last.days;
    if (days.isEmpty || days.last.day != day) {
      days.add(RecordDayGroup(day, []));
    }
    days.last.records.add(r);
  }
  return months;
}

/// Các tháng có phiếu (mới nhất trước) kèm số phiếu, cho ô chọn tháng.
List<(DateTime, int)> monthsWithRecords(List<AuditRecordModel> records) {
  final counts = <DateTime, int>{};
  for (final r in records) {
    final t = r.timestamp;
    if (t == null) continue;
    final m = DateTime(t.year, t.month);
    counts[m] = (counts[m] ?? 0) + 1;
  }
  final list = counts.entries.map((e) => (e.key, e.value)).toList()
    ..sort((a, b) => b.$1.compareTo(a.$1));
  return list;
}

/// Các tòa nhà / khu có trong phiếu, theo thứ tự chữ cái.
List<String> areasOf(List<AuditRecordModel> records) {
  final set = <String>{
    for (final r in records)
      if (r.area?.trim().isNotEmpty ?? false) r.area!,
  };
  return set.toList()..sort();
}

const _weekdays = [
  'Thứ Hai',
  'Thứ Ba',
  'Thứ Tư',
  'Thứ Năm',
  'Thứ Sáu',
  'Thứ Bảy',
  'Chủ nhật',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// "12/2026".
String monthLabel(DateTime m) => '${_two(m.month)}/${m.year}';

/// "15/12/2026".
String dayLabel(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// "Thứ Ba, 15/12/2026", hoặc "Hôm nay" / "Hôm qua".
String dayHeading(DateTime d, {DateTime? now}) {
  final today = _day(now ?? DateTime.now());
  final day = _day(d);
  final prefix = day == today
      ? 'Hôm nay'
      : day == today.subtract(const Duration(days: 1))
      ? 'Hôm qua'
      : _weekdays[d.weekday - 1];
  return '$prefix, ${dayLabel(d)}';
}
