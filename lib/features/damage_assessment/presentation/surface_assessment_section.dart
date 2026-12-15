import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';

import 'package:field_inventory_edge_ai/core/theme/fieldline_theme.dart';
import 'package:field_inventory_edge_ai/core/widgets/fieldline_widgets.dart';

import '../data/repair_rate_repository.dart';
import '../domain/entities/damage_enums.dart';
import '../domain/entities/repair_rate.dart';
import '../domain/entities/surface_assessment.dart';
import 'damage_format.dart';
import 'surface_assessment_draft.dart';

/// Phần "Đánh giá hư hỏng bề mặt" của phiếu kiểm kê: chất liệu, diện tích,
/// các vùng hư hỏng (AI đo hoặc nhập tay) và chi phí ước tính.
class SurfaceAssessmentSection extends ConsumerStatefulWidget {
  const SurfaceAssessmentSection({
    super.key,
    required this.draft,
    this.enabled = true,
    this.onAssessmentChanged,
  });

  final SurfaceAssessmentDraft draft;
  final bool enabled;

  /// Gọi khi kết quả tính thay đổi (để phiếu gợi ý tình trạng).
  final ValueChanged<SurfaceAssessment?>? onAssessmentChanged;

  @override
  ConsumerState<SurfaceAssessmentSection> createState() =>
      _SurfaceAssessmentSectionState();
}

class _SurfaceAssessmentSectionState
    extends ConsumerState<SurfaceAssessmentSection> {
  final _areaController = TextEditingController();
  final _rowControllers = <DamageRowDraft, TextEditingController>{};
  final _extraControllers = <CustomItemDraft, _ExtraControllers>{};
  SurfaceAssessment? _lastReported;
  bool _reported = false;

  SurfaceAssessmentDraft get _draft => widget.draft;

  @override
  void initState() {
    super.initState();
    _areaController.text = _draft.surfaceAreaText;
    _draft.addListener(_onDraftChanged);
  }

  @override
  void didUpdateWidget(SurfaceAssessmentSection old) {
    super.didUpdateWidget(old);
    if (old.draft != widget.draft) {
      old.draft.removeListener(_onDraftChanged);
      widget.draft.addListener(_onDraftChanged);
    }
  }

  @override
  void dispose() {
    _draft.removeListener(_onDraftChanged);
    _areaController.dispose();
    for (final c in _rowControllers.values) {
      c.dispose();
    }
    for (final c in _extraControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _onDraftChanged() {
    // Đồng bộ ô nhập khi draft được điền từ ngoài (bản nháp, danh mục).
    if (_areaController.text != _draft.surfaceAreaText) {
      _areaController.text = _draft.surfaceAreaText;
    }
    for (final row in _draft.rows) {
      final c = _rowControllers[row];
      if (c != null && c.text != row.quantityText) c.text = row.quantityText;
    }
    _rowControllers.removeWhere((row, c) {
      if (_draft.rows.contains(row)) return false;
      c.dispose();
      return true;
    });
    for (final e in _draft.extras) {
      _extraControllers[e]?.syncFrom(e);
    }
    _extraControllers.removeWhere((e, c) {
      if (_draft.extras.contains(e)) return false;
      c.dispose();
      return true;
    });
    if (mounted) setState(() {});
  }

  TextEditingController _controllerFor(DamageRowDraft row) => _rowControllers
      .putIfAbsent(row, () => TextEditingController(text: row.quantityText));

  _ExtraControllers _extraFor(CustomItemDraft e) =>
      _extraControllers.putIfAbsent(e, () => _ExtraControllers(e));

  /// Hộp nhập kích thước đo bằng thước (cm), quy ra m² / m cho dòng [row].
  Future<void> _measureWithRuler(DamageRowDraft row) async {
    final q = await showDialog<double>(
      context: context,
      builder: (_) => DimensionDialog(type: row.type),
    );
    if (q == null || !mounted) return;
    final text = formatDecimal(q, decimals: 4);
    _controllerFor(row).text = text;
    _draft.updateRow(row, quantity: text);
  }

  void _report(SurfaceAssessment? a) {
    if (_reported && a == _lastReported) return;
    _reported = true;
    _lastReported = a;
    final cb = widget.onAssessmentChanged;
    if (cb != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) cb(a);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final calculator = ref.watch(damageCalculatorProvider);
    final table = ref.watch(repairRateTableProvider).value;
    final assessment = calculator.whenOrNull(data: _draft.assess);
    _report(assessment);
    final error = _draft.isUsed ? _draft.validate() : null;

    return Column(
      key: const Key('surface-assessment'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              // Dựng lại ô chọn khi chất liệu đổi từ ngoài (mở bản nháp).
              child: KeyedSubtree(
                key: ValueKey(_draft.material),
                child: DropdownButtonFormField<SurfaceMaterial>(
                  key: const Key('surface-material'),
                  initialValue: _draft.material,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Chất liệu'),
                  items: [
                    for (final m in SurfaceMaterial.values)
                      DropdownMenuItem(value: m, child: Text(m.label)),
                  ],
                  onChanged: widget.enabled
                      ? (m) => m == null ? null : _draft.setMaterial(m)
                      : null,
                ),
              ),
            ),
            const Gap(12),
            Expanded(
              child: TextField(
                key: const Key('surface-area'),
                controller: _areaController,
                enabled: widget.enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [_decimalInput],
                decoration: const InputDecoration(
                  labelText: 'Diện tích bề mặt',
                  suffixText: 'm²',
                ),
                onChanged: _draft.setSurfaceArea,
              ),
            ),
          ],
        ),
        if (_draft.capturedAreaM2 != null &&
            _draft.surfaceAreaText.trim().isEmpty) ...[
          const Gap(6),
          Text(
            'Vùng chụp ≈ ${formatQuantity(_draft.capturedAreaM2!, MeasureUnit.squareMeter)}. '
            'Nhập diện tích cả bề mặt (tường, trần…) để chỉ số chính xác.',
            style: const TextStyle(fontSize: 12, color: FlColors.muted),
          ),
        ],
        const Gap(14),
        for (final row in _draft.rows) ...[
          _DamageRow(
            key: ObjectKey(row),
            row: row,
            controller: _controllerFor(row),
            enabled: widget.enabled,
            onType: (t) => _draft.updateRow(row, type: t),
            onQuantity: (q) => _draft.updateRow(row, quantity: q),
            onRemove: () => _draft.removeRow(row),
            onRuler: () => _measureWithRuler(row),
          ),
          const Gap(10),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<DamageType>(
            key: const Key('add-damage'),
            enabled: widget.enabled,
            onSelected: _draft.addRow,
            itemBuilder: (_) => [
              for (final t in DamageType.values)
                PopupMenuItem(value: t, child: Text(t.label)),
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: 18, color: FlColors.primary),
                  Gap(6),
                  Text(
                    'Thêm hư hỏng',
                    style: TextStyle(
                      color: FlColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_draft.extras.isNotEmpty) ...[
          const Gap(6),
          const Text(
            'Hạng mục khác (nhập tay)',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const Gap(8),
          for (final e in _draft.extras) ...[
            _ExtraRow(
              key: ObjectKey(e),
              item: e,
              controllers: _extraFor(e),
              enabled: widget.enabled,
              onChanged: ({name, unit, quantity, price}) => _draft.updateExtra(
                e,
                name: name,
                unit: unit,
                quantity: quantity,
                price: price,
              ),
              onRemove: () => _draft.removeExtra(e),
            ),
            const Gap(10),
          ],
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('add-extra'),
            onPressed: widget.enabled ? _draft.addExtra : null,
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            icon: const Icon(Icons.playlist_add_rounded, size: 18),
            label: const Text('Thêm hạng mục khác (tự nhập đơn giá)'),
          ),
        ),
        if (error != null) ...[
          const Gap(8),
          Text(
            error,
            key: const Key('assessment-error'),
            style: const TextStyle(fontSize: 12, color: FlColors.danger),
          ),
        ],
        if (assessment != null) ...[
          const Gap(12),
          _AssessmentSummary(assessment: assessment, table: table),
        ] else if (_draft.isUsed && error == null && calculator.isLoading) ...[
          const Gap(12),
          const LinearProgressIndicator(minHeight: 2),
        ],
      ],
    );
  }
}

final _decimalInput = FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'));

class _DamageRow extends StatelessWidget {
  const _DamageRow({
    super.key,
    required this.row,
    required this.controller,
    required this.enabled,
    required this.onType,
    required this.onQuantity,
    required this.onRemove,
    required this.onRuler,
  });

  final DamageRowDraft row;
  final TextEditingController controller;
  final bool enabled;
  final ValueChanged<DamageType> onType;
  final ValueChanged<String> onQuantity;
  final VoidCallback onRemove;
  final VoidCallback onRuler;

  @override
  Widget build(BuildContext context) {
    final q = row.quantity;
    final converted = q == null || q <= 0
        ? null
        : row.type.unit == MeasureUnit.meter
        ? formatLengthWithCm(q)
        : formatAreaWithCm2(q);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildInputs(),
        Row(
          children: [
            Expanded(
              child: Text(
                converted ?? 'Chưa có số đo',
                key: const Key('damage-converted'),
                style: const TextStyle(fontSize: 12, color: FlColors.muted),
              ),
            ),
            TextButton.icon(
              key: const Key('damage-ruler'),
              onPressed: enabled ? onRuler : null,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              icon: const Icon(Icons.straighten_rounded, size: 16),
              label: const Text('Đo bằng thước (cm)'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildInputs() {
    final conf = row.confidence;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 5,
          child: DropdownButtonFormField<DamageType>(
            initialValue: row.type,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'Loại hư hỏng',
              helperText: conf == null
                  ? 'Nhập tay'
                  : 'AI ${(conf * 100).round()}%',
            ),
            items: [
              for (final t in DamageType.values)
                DropdownMenuItem(value: t, child: Text(t.shortLabel)),
            ],
            onChanged: enabled ? (t) => t == null ? null : onType(t) : null,
          ),
        ),
        const Gap(10),
        Expanded(
          flex: 3,
          child: TextField(
            controller: controller,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimalInput],
            decoration: InputDecoration(
              labelText: row.type.unit == MeasureUnit.meter
                  ? 'Dài'
                  : 'Diện tích',
              suffixText: row.type.unit.symbol,
            ),
            onChanged: onQuantity,
          ),
        ),
        IconButton(
          tooltip: 'Xoá',
          onPressed: enabled ? onRemove : null,
          icon: const Icon(Icons.close_rounded, color: FlColors.muted),
        ),
      ],
    );
  }
}

class _AssessmentSummary extends StatelessWidget {
  const _AssessmentSummary({required this.assessment, required this.table});

  final SurfaceAssessment assessment;
  final RepairRateTable? table;

  @override
  Widget build(BuildContext context) {
    final a = assessment;
    return Container(
      key: const Key('assessment-summary'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: FlColors.surfaceAlt,
        borderRadius: BorderRadius.circular(FlRadius.control),
        border: Border.all(color: FlColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                  tone: _tone(i.severity),
                ),
              ],
            ),
            const Gap(4),
            Text(
              i.hasPrice
                  ? '${formatQuantity(i.billedQuantity, i.type.unit)} × '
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
            if (i.method.isNotEmpty)
              Text(
                i.method,
                style: const TextStyle(fontSize: 12, color: FlColors.muted),
              ),
            const Gap(10),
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
                const StatusPill(label: 'Nhập tay', tone: FlTone.info),
              ],
            ),
            const Gap(4),
            Text(
              '${formatDecimal(e.quantity)} ${e.unit} × ${formatVnd(e.unitPrice)} = ${formatVnd(e.cost)}',
              style: const TextStyle(fontSize: 12, color: FlColors.muted),
            ),
            const Gap(10),
          ],
          if (a.items.isEmpty && a.extras.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text('Không ghi nhận hư hỏng trên bề mặt này.'),
            ),
          const Divider(height: 1),
          const Gap(10),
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
                key: const Key('assessment-total'),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: FlColors.primary,
                ),
              ),
            ],
          ),
          const Gap(4),
          Text(
            'Điểm tình trạng bề mặt: ${a.conditionScore.round()}/100',
            style: const TextStyle(fontSize: 12, color: FlColors.muted),
          ),
          if (a.unpricedCount > 0)
            Text(
              '${a.unpricedCount} hạng mục chưa có đơn giá, chưa tính vào tổng.',
              style: const TextStyle(fontSize: 12, color: FlColors.warning),
            ),
          if (a.usesSampleRates)
            const Text(
              'Đang dùng bảng giá minh hoạ, chưa phải giá thật của nhà trường.',
              style: TextStyle(fontSize: 12, color: FlColors.warning),
            ),
          if (table != null && table!.source == RepairRateSource.cache)
            const Text(
              'Ngoại tuyến: dùng bảng giá đã lưu lần trước.',
              style: TextStyle(fontSize: 12, color: FlColors.muted),
            ),
        ],
      ),
    );
  }

  static FlTone _tone(DamageSeverity s) => switch (s) {
    DamageSeverity.light => FlTone.info,
    DamageSeverity.moderate => FlTone.warning,
    DamageSeverity.severe => FlTone.danger,
  };
}

/// Các ô nhập của một hạng mục khác, giữ con trỏ khi gõ.
class _ExtraControllers {
  _ExtraControllers(CustomItemDraft e)
    : name = TextEditingController(text: e.name),
      quantity = TextEditingController(text: e.quantityText),
      price = TextEditingController(text: e.priceText);

  final TextEditingController name;
  final TextEditingController quantity;
  final TextEditingController price;

  void syncFrom(CustomItemDraft e) {
    if (name.text != e.name) name.text = e.name;
    if (quantity.text != e.quantityText) quantity.text = e.quantityText;
    if (price.text != e.priceText) price.text = e.priceText;
  }

  void dispose() {
    name.dispose();
    quantity.dispose();
    price.dispose();
  }
}

typedef _ExtraChanged = void Function({
  String? name,
  String? unit,
  String? quantity,
  String? price,
});

class _ExtraRow extends StatelessWidget {
  const _ExtraRow({
    super.key,
    required this.item,
    required this.controllers,
    required this.enabled,
    required this.onChanged,
    required this.onRemove,
  });

  final CustomItemDraft item;
  final _ExtraControllers controllers;
  final bool enabled;
  final _ExtraChanged onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final cost = item.cost;
    final units = {...customItemUnits, item.unit}.toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 0, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FlRadius.control),
        border: Border.all(color: FlColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('extra-name'),
                  controller: controllers.name,
                  enabled: enabled,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Tên hạng mục',
                    hintText: 'Ví dụ: Thay bóng đèn, vá trần thạch cao',
                  ),
                  onChanged: (v) => onChanged(name: v),
                ),
              ),
              IconButton(
                tooltip: 'Xoá',
                onPressed: enabled ? onRemove : null,
                icon: const Icon(Icons.close_rounded, color: FlColors.muted),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextField(
                    key: const Key('extra-quantity'),
                    controller: controllers.quantity,
                    enabled: enabled,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [_decimalInput],
                    decoration: const InputDecoration(labelText: 'Khối lượng'),
                    onChanged: (v) => onChanged(quantity: v),
                  ),
                ),
                const Gap(8),
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    key: const Key('extra-unit'),
                    initialValue: item.unit,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Đơn vị'),
                    items: [
                      for (final u in units)
                        DropdownMenuItem(value: u, child: Text(u)),
                    ],
                    onChanged: enabled
                        ? (u) => u == null ? null : onChanged(unit: u)
                        : null,
                  ),
                ),
                const Gap(8),
                Expanded(
                  flex: 4,
                  child: TextField(
                    key: const Key('extra-price'),
                    controller: controllers.price,
                    enabled: enabled,
                    keyboardType: TextInputType.number,
                    inputFormatters: [_decimalInput],
                    decoration: const InputDecoration(
                      labelText: 'Đơn giá',
                      suffixText: 'đ',
                    ),
                    onChanged: (v) => onChanged(price: v),
                  ),
                ),
              ],
            ),
          ),
          const Gap(6),
          Text(
            cost == null ? 'Thành tiền: —' : 'Thành tiền: ${formatVnd(cost)}',
            style: const TextStyle(fontSize: 12, color: FlColors.muted),
          ),
        ],
      ),
    );
  }
}

/// Hộp nhập kích thước vùng hư hỏng đo bằng thước (cm). Trả về khối lượng
/// theo đơn vị của loại hư hỏng (m² hoặc m), hoặc `null` khi huỷ.
class DimensionDialog extends StatefulWidget {
  const DimensionDialog({super.key, required this.type});

  final DamageType type;

  @override
  State<DimensionDialog> createState() => _DimensionDialogState();
}

class _DimensionDialogState extends State<DimensionDialog> {
  final _length = TextEditingController();
  final _width = TextEditingController();
  final _count = TextEditingController(text: '1');

  bool get _isLength => widget.type.unit == MeasureUnit.meter;

  double? get _result => quantityFromCm(
    unit: widget.type.unit,
    lengthCm: parseDecimal(_length.text),
    widthCm: parseDecimal(_width.text),
    count: int.tryParse(_count.text.trim()) ?? 0,
  );

  @override
  void dispose() {
    _length.dispose();
    _width.dispose();
    _count.dispose();
    super.dispose();
  }

  Widget _field(
    TextEditingController c,
    String label,
    Key key, {
    bool integer = false,
  }) => TextField(
    key: key,
    controller: c,
    keyboardType: integer
        ? TextInputType.number
        : const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [
      integer ? FilteringTextInputFormatter.digitsOnly : _decimalInput,
    ],
    decoration: InputDecoration(
      labelText: label,
      suffixText: integer ? 'vùng' : 'cm',
    ),
    onChanged: (_) => setState(() {}),
  );

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return AlertDialog(
      title: Text('Đo ${widget.type.shortLabel.toLowerCase()} bằng thước'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isLength ? 'Nhập chiều dài vết nứt đo dọc theo vết.' : 'Nhập chiều dài và chiều rộng vùng hư hỏng (khung chữ nhật bao quanh).',
            style: const TextStyle(fontSize: 12, color: FlColors.muted),
          ),
          const Gap(12),
          _field(_length, 'Chiều dài', const Key('dim-length')),
          if (!_isLength) ...[
            const Gap(10),
            _field(_width, 'Chiều rộng', const Key('dim-width')),
          ],
          const Gap(10),
          _field(
            _count,
            'Số vùng giống nhau',
            const Key('dim-count'),
            integer: true,
          ),
          const Gap(14),
          Text(
            r == null
                ? 'Kết quả: —'
                : 'Kết quả: ${_isLength ? formatLengthWithCm(r) : formatAreaWithCm2(r)}',
            key: const Key('dim-result'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Huỷ'),
        ),
        FilledButton(
          key: const Key('dim-apply'),
          onPressed: r == null ? null : () => Navigator.of(context).pop(r),
          child: const Text('Áp dụng'),
        ),
      ],
    );
  }
}
