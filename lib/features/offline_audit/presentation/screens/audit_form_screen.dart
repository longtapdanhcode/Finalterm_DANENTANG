import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';

import 'package:field_inventory_edge_ai/core/theme/fieldline_theme.dart';
import 'package:field_inventory_edge_ai/core/utils/responsive_layout.dart';
import 'package:field_inventory_edge_ai/core/widgets/fieldline_widgets.dart';
import 'package:field_inventory_edge_ai/features/asset_catalog/presentation/controllers/asset_catalog_providers.dart';
import 'package:field_inventory_edge_ai/features/canvas_signature/presentation/screens/signature_screen.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/data/repair_rate_repository.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/damage_calculator.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/damage_measurer.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/damage_enums.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/domain/entities/surface_assessment.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/surface_assessment_draft.dart';
import 'package:field_inventory_edge_ai/features/damage_assessment/presentation/surface_assessment_section.dart';
import 'package:field_inventory_edge_ai/features/edge_vision/data/repositories/damage_segmentation.dart';

import 'package:field_inventory_edge_ai/features/asset_catalog/data/models/asset_model.dart';

import '../../data/evidence_photo_store.dart';
import '../../data/models/audit_record_model.dart';
import '../../domain/entities/audit_condition.dart';
import '../controllers/audit_form_controller.dart';
import '../controllers/audit_records_provider.dart';

/// Màu hiển thị cho từng tình trạng thiết bị.
extension AuditConditionTone on AuditCondition {
  FlTone get tone => switch (this) {
    AuditCondition.good => FlTone.success,
    AuditCondition.check => FlTone.warning,
    AuditCondition.damaged => FlTone.danger,
  };
}

/// Màn hình Lập phiếu kiểm kê (Figma 04 / M03).
///
/// Nhận dữ liệu quét mã từ camera scanner và nhãn do On-Device AI nhận diện,
/// cho phép người kiểm kê xác nhận thông tin, nhập số lượng rồi chuyển sang
/// bước ký xác nhận trước khi lưu.
class AuditFormScreen extends ConsumerStatefulWidget {
  final String initialScanCode;
  final String? initialAiLabel;

  /// Khác `null` khi mở lại một bản nháp để ký và hoàn tất.
  final int? draftId;

  /// Kết quả đo hư hỏng ở màn Quét (nếu có).
  final FrameMeasurement? initialMeasurement;

  /// Khung quét đã tô mask vùng hư hỏng, thêm sẵn làm ảnh minh chứng.
  final Uint8List? initialEvidencePhoto;

  const AuditFormScreen({
    super.key,
    required this.initialScanCode,
    this.initialAiLabel,
    this.draftId,
    this.initialMeasurement,
    this.initialEvidencePhoto,
  });

  @override
  ConsumerState<AuditFormScreen> createState() => _AuditFormScreenState();
}

class _AuditFormScreenState extends ConsumerState<AuditFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _scanCodeController;
  late final TextEditingController _aiLabelController;
  late final TextEditingController _nameController;
  final _areaController = TextEditingController();
  final _locationController = TextEditingController();
  final _notesController = TextEditingController();
  late DateTime _createdAt;

  /// Ảnh minh chứng: tên tệp theo thứ tự thêm, kèm byte để hiện ảnh nhỏ.
  final List<String> _photoFiles = [];
  final Map<String, Uint8List> _photoBytes = {};

  /// Ảnh vừa chụp trong lần mở form này (xoá nếu thoát mà không lưu) và ảnh
  /// của bản nháp bị gỡ (chỉ xoá thật sau khi lưu thành công).
  final List<String> _addedPhotos = [];
  final List<String> _removedPhotos = [];
  bool _saved = false;
  late final EvidencePhotoStore _photoStore;
  int _quantity = 1;
  AuditCondition _condition = AuditCondition.good;

  /// Phần đánh giá hư hỏng bề mặt (chất liệu, diện tích, các vùng hư hỏng).
  final _assessment = SurfaceAssessmentDraft();

  @override
  void initState() {
    super.initState();
    _photoStore = ref.read(evidencePhotoStoreProvider);
    _createdAt = DateTime.now();
    _scanCodeController = TextEditingController(text: widget.initialScanCode);
    // Nhãn AI là loại hư hỏng, không phải tên hay loại bề mặt: hai ô này lấy
    // từ danh mục (hoặc chất liệu đang chọn) ở _fillFromCatalog.
    _aiLabelController = TextEditingController();
    _nameController = TextEditingController();
    final measurement = widget.initialMeasurement;
    if (measurement != null) _assessment.loadMeasurement(measurement);
    // Phiếu đánh giá bề mặt không dùng số lượng: ẩn/hiện ô số lượng theo đó.
    _assessmentUsed = _assessment.isUsed;
    _assessment.addListener(_onAssessmentUsageChanged);
    _fillFromCatalog(widget.initialScanCode);
    final evidence = widget.initialEvidencePhoto;
    if (evidence != null && evidence.isNotEmpty) _attachPhoto(evidence);
    if (widget.draftId != null) {
      // Phải lắng nghe (không dùng ref.read(...).future): Riverpod 3 tạm dừng
      // provider không có người nghe nên danh sách phiếu có thể không về.
      _draftSub = ref.listenManual(
        auditRecordsProvider,
        (_, next) => _applyDraft(next.value),
        fireImmediately: true,
      );
    }
  }

  /// Điền thông tin bề mặt từ danh mục cho mã vừa quét (tên, tòa nhà, phòng,
  /// loại, diện tích, chất liệu). Ô người dùng đã gõ thì giữ nguyên. Không có
  /// trong danh mục thì loại bề mặt lấy theo chất liệu đang chọn.
  Future<void> _fillFromCatalog(String code) async {
    void fill(TextEditingController c, String? value) {
      if (c.text.trim().isEmpty && (value?.trim().isNotEmpty ?? false)) {
        c.text = value!.trim();
      }
    }

    void fallbackCategory() {
      if (mounted) {
        setState(() => fill(_aiLabelController, _assessment.material.label));
      }
    }

    if (code.trim().isEmpty || widget.draftId != null) {
      if (widget.draftId == null) fallbackCategory();
      return;
    }
    try {
      final asset = await ref
          .read(assetCatalogRepositoryProvider)
          .findByCode(code.trim());
      if (!mounted) return;
      if (asset == null) {
        fallbackCategory();
        return;
      }
      setState(() {
        fill(_nameController, asset.name);
        fill(_areaController, asset.area);
        fill(_locationController, asset.location);
        fill(_aiLabelController, asset.category);
      });
      _assessment.suggestSurfaceArea(asset.surfaceAreaM2);
      // Loại/chất liệu trong danh mục trùng tên chất liệu: dùng làm mặc định.
      final category = asset.category?.trim().toLowerCase();
      for (final m in SurfaceMaterial.values) {
        if (category == m.label.toLowerCase() || category == m.code) {
          _assessment.setMaterial(m);
        }
      }
      fallbackCategory();
    } catch (e) {
      // Bản web / chưa có danh mục: kiểm tra viên tự nhập.
      debugPrint('[AuditForm] Không tra được bề mặt trong danh mục: $e');
      fallbackCategory();
    }
  }

  /// Chọn bề mặt trong danh mục (khi chụp mà không quét được thẻ QR).
  Future<void> _pickSurface() async {
    FocusScope.of(context).unfocus();
    final assets = ref.read(assetsProvider).value ?? const <AssetModel>[];
    final picked = await showModalBottomSheet<AssetModel>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _SurfacePickerSheet(assets: assets),
    );
    if (picked == null || !mounted) return;
    setState(() => _scanCodeController.text = picked.code);
    await _fillFromCatalog(picked.code);
  }

  Widget get _pickSurfaceButton => IconButton(
    key: const Key('pick-surface'),
    icon: const Icon(Icons.list_alt_rounded, size: 20),
    tooltip: 'Chọn bề mặt trong danh mục',
    onPressed: _pickSurface,
  );

  bool _assessmentUsed = false;

  void _onAssessmentUsageChanged() {
    if (_assessment.isUsed != _assessmentUsed && mounted) {
      setState(() => _assessmentUsed = _assessment.isUsed);
    }
  }

  /// Tình trạng đi theo mức hư hỏng nặng nhất mỗi khi kết quả tính thay đổi;
  /// người kiểm kê vẫn chọn lại được.
  void _onAssessmentChanged(SurfaceAssessment? a) {
    if (a == null) return;
    final suggested = conditionForAssessment(a);
    if (suggested != _condition) setState(() => _condition = suggested);
  }

  /// Kiểm tra phần đánh giá và tính kết quả để lưu; `false` khi còn lỗi.
  Future<(bool, SurfaceAssessment?)> _computeAssessment() async {
    final error = _assessment.validate();
    if (error != null) {
      showFlSnack(context, error, tone: FlTone.warning);
      return (false, null);
    }
    if (!_assessment.isUsed) return (true, null);
    final calculator = await ref.read(damageCalculatorProvider.future);
    return (true, _assessment.assess(calculator));
  }

  ProviderSubscription<AsyncValue<List<AuditRecordModel>>>? _draftSub;
  bool _draftLoaded = false;

  /// Điền sẵn form từ bản nháp đã lưu để người dùng ký và hoàn tất.
  void _applyDraft(List<AuditRecordModel>? records) {
    if (_draftLoaded || records == null) return;
    final draft = records.where((r) => r.id == widget.draftId).firstOrNull;
    if (draft == null) return;
    _draftLoaded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _scanCodeController.text = draft.scanCode ?? '';
        _aiLabelController.text = draft.aiDetectedLabel ?? '';
        _nameController.text = draft.assetName ?? '';
        _areaController.text = draft.area ?? '';
        _locationController.text = draft.location ?? '';
        _notesController.text = draft.notes ?? '';
        _quantity = draft.quantity < 1 ? 1 : draft.quantity;
        _condition = AuditCondition.fromCode(draft.condition) ?? _condition;
        _createdAt = draft.timestamp ?? _createdAt;
        _photoFiles
          ..clear()
          ..addAll(draft.photoFiles ?? const []);
      });
      final saved = draft.surfaceAssessment;
      if (saved != null) _assessment.loadAssessment(saved);
      _loadPhotoBytes();
    });
  }

  @override
  void dispose() {
    _draftSub?.close();
    if (!_saved) {
      for (final name in _addedPhotos) {
        _photoStore.delete(name);
      }
    }
    _scanCodeController.dispose();
    _aiLabelController.dispose();
    _nameController.dispose();
    _areaController.dispose();
    _locationController.dispose();
    _notesController.dispose();
    _assessment.removeListener(_onAssessmentUsageChanged);
    _assessment.dispose();
    super.dispose();
  }

  /// Tăng/giảm số lượng thông qua các nút thao tác nhanh
  void _adjustQuantity(int delta) {
    setState(() => _quantity = (_quantity + delta).clamp(1, 999999));
  }

  AuditSummary get _summary => AuditSummary(
    scanCode: _scanCodeController.text.trim(),
    label: _aiLabelController.text.trim(),
    name: _nameController.text.trim(),
    area: _areaController.text.trim(),
    location: _locationController.text.trim(),
    quantity: _quantity,
    condition: _condition.label,
    conditionTone: _condition.tone,
    createdAt: _createdAt,
    estimatedCost: _estimatedCost,
  );

  /// Chi phí đang tính trên phần đánh giá (nếu có và hợp lệ).
  double? get _estimatedCost {
    final calculator = ref.read(damageCalculatorProvider).value;
    if (calculator == null) return null;
    return _assessment.assess(calculator)?.totalCost;
  }

  /// Kiểm tra form, mở màn hình ký và lưu phiếu khi đã có chữ ký.
  Future<void> _continueToSignature() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final (ok, _) = await _computeAssessment();
    if (!ok || !mounted) return;

    final signed = await context.push<SignatureResult?>(
      '/signature',
      extra: _summary,
    );
    if (signed != null && mounted) {
      await _save(signed);
    }
  }

  /// Lưu bản ghi vào database; [signed] là `null` khi lưu bản nháp chưa ký.
  Future<void> _save(SignatureResult? signed) async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final (ok, assessment) = await _computeAssessment();
    if (!ok || !mounted) return;

    final controller = ref.read(auditFormControllerProvider.notifier);
    final isSuccess = await controller.submitForm(
      scanCode: _scanCodeController.text,
      aiLabel: _aiLabelController.text,
      assetName: _nameController.text,
      quantity: _quantity,
      area: _areaController.text,
      location: _locationController.text,
      condition: _condition.code,
      notes: _notesController.text,
      signatureBytes: signed?.bytes,
      signerName: signed?.signerName,
      signerRole: signed?.signerRole,
      draftId: widget.draftId,
      photoFiles: List.of(_photoFiles),
      assessment: assessment,
    );

    if (isSuccess) {
      _saved = true;
      for (final name in _removedPhotos) {
        _photoStore.delete(name);
      }
    }
    if (!mounted) return;

    if (isSuccess) {
      showFlSnack(
        context,
        signed == null
            ? 'Đã lưu bản nháp. Phiếu chưa ký nên chưa đồng bộ và chưa vào báo cáo.'
            : 'Đã lưu phiếu đánh giá trên thiết bị.',
        tone: FlTone.success,
      );
      context.canPop() ? context.pop() : context.go('/');
    } else {
      final errorMsg = ref.read(auditFormControllerProvider).errorMessage;
      showFlSnack(
        context,
        errorMsg ?? 'Không thể lưu bản ghi. Vui lòng thử lại!',
        tone: FlTone.danger,
      );
    }
  }

  String? _required(String? value, String message) =>
      (value == null || value.trim().isEmpty) ? message : null;

  @override
  Widget build(BuildContext context) {
    final isSaving = ref.watch(auditFormControllerProvider).isSaving;
    return Form(
      key: _formKey,
      child: ResponsiveLayout.isDesktop(context)
          ? _buildDesktop(isSaving)
          : _buildMobile(isSaving),
    );
  }

  Widget _buildDesktop(bool isSaving) {
    final hasAi = widget.initialAiLabel?.isNotEmpty ?? false;

    final infoCard = FlCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(
            title: 'Thông tin bề mặt',
            subtitle:
                'Phiếu mới • Tạo lúc ${flTime(_createdAt)}, ${flDate(_createdAt)}',
          ),
          const Gap(20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Field(
                  label: 'Mã bề mặt (thẻ QR) *',
                  controller: _scanCodeController,
                  validator: (v) => _required(v, 'Vui lòng nhập mã bề mặt'),
                  suffix: widget.initialScanCode.isEmpty
                      ? _pickSurfaceButton
                      : IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          tooltip: 'Sao chép mã',
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(text: _scanCodeController.text),
                            );
                            showFlSnack(context, 'Đã sao chép mã!');
                          },
                        ),
                ),
              ),
              const Gap(16),
              Expanded(
                child: _Field(
                  label: 'Loại bề mặt *',
                  controller: _aiLabelController,
                  hint: 'Ví dụ: Tường sơn',
                  validator: (v) => _required(v, 'Vui lòng nhập loại bề mặt'),
                ),
              ),
            ],
          ),
          const Gap(16),
          _Field(
            label: 'Tên bề mặt',
            controller: _nameController,
            hint: 'Ví dụ: Tường trái phòng A101',
          ),
          const Gap(16),
          Row(
            children: [
              Expanded(
                child: _Field(
                  label: 'Tòa nhà / tầng',
                  controller: _areaController,
                  hint: 'Ví dụ: Nhà A • Tầng 2',
                ),
              ),
              const Gap(16),
              Expanded(
                child: _Field(
                  label: 'Vị trí cụ thể',
                  controller: _locationController,
                  hint: 'Ví dụ: Phòng A201',
                ),
              ),
            ],
          ),
          const Gap(20),
          const _FieldLabel('Đánh giá hư hỏng bề mặt'),
          SurfaceAssessmentSection(
            draft: _assessment,
            enabled: !isSaving,
            onAssessmentChanged: _onAssessmentChanged,
          ),
          const Gap(20),
          const _FieldLabel('Tình trạng thực tế *'),
          Row(
            children: [
              for (final (i, c) in AuditCondition.values.indexed) ...[
                if (i > 0) const Gap(10),
                Expanded(
                  child: _ConditionOption(
                    condition: c,
                    selected: _condition == c,
                    onTap: () => setState(() => _condition = c),
                  ),
                ),
              ],
            ],
          ),
          _conditionWarning,
          const Gap(20),
          _Field(
            label: 'Ghi chú hiện trường',
            controller: _notesController,
            hint: 'Bổ sung hiện trạng hoặc sai lệch…',
            maxLines: 3,
            filled: true,
          ),
        ],
      ),
    );

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_assessmentUsed) ...[
          FlCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CardHeader(title: 'Số lượng thực tế'),
                const Gap(16),
                _QuantityStepper(
                  quantity: _quantity,
                  enabled: !isSaving,
                  onChanged: _adjustQuantity,
                ),
                const Gap(12),
                _QuickAdd(enabled: !isSaving, onAdd: _adjustQuantity),
                const Gap(14),
                const Text(
                  'Số lượng được ghi cùng phiếu và đối chiếu khi đồng bộ.',
                  style: TextStyle(fontSize: 11, color: FlColors.primary),
                ),
              ],
            ),
          ),
          const Gap(16),
        ],
        FlCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const CardHeader(title: 'Ảnh minh chứng'),
              const Gap(16),
              _photoStrip,
              const Gap(14),
              const Row(
                children: [
                  Icon(Icons.cloud_outlined, size: 16, color: FlColors.muted),
                  Gap(10),
                  Expanded(
                    child: Text(
                      'Ảnh được lưu cùng phiếu trên máy.\nSẵn sàng đồng bộ khi có mạng.',
                      style: TextStyle(
                        fontSize: 11,
                        color: FlColors.muted,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    return DesktopPage(
      heading: DesktopPageHeading(
        title: 'Phiếu đánh giá bề mặt',
        subtitle: 'Kiểm tra thông tin nhận diện và ghi nhận số lượng thực tế tại hiện trường.',
        action: FilledButton.icon(
          onPressed: isSaving ? null : () => _save(null),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('Lưu bản nháp'),
        ),
      ),
      children: [
        if (hasAi) ...[
          const InfoBanner(
            title: 'Thông tin đã được điền từ kết quả AI.',
            subtitle: 'Bạn có thể điều chỉnh trước khi lưu phiếu.',
            trailing: StatusPill(label: 'Bản nháp', tone: FlTone.neutral),
          ),
          const Gap(16),
        ],
        FlSplitRow(main: infoCard, side: side, equalHeight: false),
        const Gap(16),
        Row(
          children: [
            OutlinedButton(
              onPressed: isSaving
                  ? null
                  : () => context.canPop() ? context.pop() : context.go('/'),
              child: const Text('Quay lại'),
            ),
            const Gap(24),
            const Icon(Icons.check_rounded, size: 16, color: FlColors.primary),
            const Gap(8),
            const Expanded(
              child: Text(
                'Phiếu được lưu trên máy ngay cả khi không có Internet.',
                style: TextStyle(fontSize: 12, color: FlColors.primary),
              ),
            ),
            FilledButton.icon(
              onPressed: isSaving ? null : _continueToSignature,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
              icon: isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.edit_outlined, size: 18),
              label: Text(isSaving ? 'Đang lưu...' : 'Tiếp tục ký xác nhận'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMobile(bool isSaving) {
    final title = _nameController.text.isNotEmpty
        ? _nameController.text
        : _aiLabelController.text.isNotEmpty
        ? _aiLabelController.text
        : 'Bề mặt chưa xác định';

    return MobilePage(
      title: 'Phiếu đánh giá bề mặt',
      showBack: true,
      trailing: TextButton(
        onPressed: isSaving ? null : () => _save(null),
        child: const Text('Lưu nháp'),
      ),
      belowTitle: const MobileStepBar(
        step: 2,
        total: 3,
        label: 'Ghi nhận thực tế',
      ),
      bottomAction: MobilePrimaryButton(
        label: 'Tiếp tục ký xác nhận',
        loading: isSaving,
        onPressed: _continueToSignature,
      ),
      children: [
        FlCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const IconTile(
                icon: Icons.crop_square_rounded,
                tone: FlTone.info,
                size: 50,
                iconSize: 20,
              ),
              const Gap(13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Gap(4),
                    Text(
                      _scanCodeController.text.isEmpty
                          ? 'Chưa có mã'
                          : _scanCodeController.text,
                      style: const TextStyle(
                        fontSize: 12,
                        color: FlColors.muted,
                      ),
                    ),
                    if (widget.initialMeasurement?.isEmpty == false) ...[
                      const Gap(6),
                      const StatusPill(label: 'Đã nhận diện AI', bold: true),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        ...[
          const Gap(16),
          if (widget.initialScanCode.isEmpty)
            _Field(
              label: 'Mã bề mặt (thẻ QR) *',
              controller: _scanCodeController,
              hint: 'Gõ mã hoặc chọn trong danh mục',
              onChanged: (_) => setState(() {}),
              validator: (v) => _required(v, 'Vui lòng nhập mã bề mặt'),
              suffix: _pickSurfaceButton,
            ),
          if (widget.initialScanCode.isEmpty) const Gap(12),
          _Field(
            label: 'Loại bề mặt *',
            controller: _aiLabelController,
            hint: 'Ví dụ: Tường sơn',
            onChanged: (_) => setState(() {}),
            validator: (v) => _required(v, 'Vui lòng nhập loại bề mặt'),
          ),
        ],
        const Gap(16),
        _Field(
          label: 'Tên bề mặt',
          controller: _nameController,
          hint: 'Ví dụ: Tường trái phòng A101',
          onChanged: (_) => setState(() {}),
        ),
        const Gap(16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _Field(
                label: 'Tòa nhà / tầng',
                controller: _areaController,
                hint: 'Nhà A',
              ),
            ),
            const Gap(10),
            Expanded(
              child: _Field(
                label: 'Vị trí cụ thể',
                controller: _locationController,
                hint: 'A201',
              ),
            ),
          ],
        ),
        const Gap(22),
        if (!_assessmentUsed) ...[
          const _MobileTitle('Số lượng thực tế'),
          _QuantityStepper(
            quantity: _quantity,
            enabled: !isSaving,
            onChanged: _adjustQuantity,
            surface: FlColors.surface,
          ),
          const Gap(18),
          const SectionLabel('Thêm nhanh'),
          const Gap(8),
          _QuickAdd(enabled: !isSaving, onAdd: _adjustQuantity, compact: true),
          const Gap(22),
        ],
        const _MobileTitle('Đánh giá hư hỏng bề mặt'),
        SurfaceAssessmentSection(
          draft: _assessment,
          enabled: !isSaving,
          onAssessmentChanged: _onAssessmentChanged,
        ),
        const Gap(22),
        const _MobileTitle('Tình trạng'),
        Row(
          children: [
            for (final (i, c) in AuditCondition.values.indexed) ...[
              if (i > 0) const Gap(8),
              Expanded(
                child: _MobileConditionChip(
                  condition: c,
                  selected: _condition == c,
                  onTap: () => setState(() => _condition = c),
                ),
              ),
            ],
          ],
        ),
        _conditionWarning,
        const Gap(22),
        const _MobileTitle('Ghi chú hiện trường'),
        TextFormField(
          controller: _notesController,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Bổ sung hiện trạng hoặc sai lệch…',
          ),
        ),
        const Gap(22),
        const _MobileTitle('Ảnh minh chứng'),
        _photoStrip,
      ],
    );
  }

  Future<void> _loadPhotoBytes() async {
    final loaded = await _photoStore.readAll(_photoFiles);
    if (!mounted) return;
    setState(() => _photoBytes.addAll(loaded));
  }

  /// Chọn nguồn (chụp hoặc thư viện) rồi thêm ảnh vào phiếu.
  Future<void> _addPhoto() async {
    if (_photoFiles.length >= maxEvidencePhotos) {
      showFlSnack(
        context,
        'Mỗi phiếu chỉ đính kèm tối đa $maxEvidencePhotos ảnh.',
        tone: FlTone.warning,
      );
      return;
    }
    final source = await showModalBottomSheet<EvidencePhotoSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Chụp ảnh'),
              onTap: () => Navigator.of(ctx).pop(EvidencePhotoSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Chọn từ thư viện'),
              onTap: () => Navigator.of(ctx).pop(EvidencePhotoSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;

    try {
      final bytes = await ref.read(evidencePhotoPickerProvider).pick(source);
      if (bytes == null) return; // người dùng huỷ
      await _attachPhoto(bytes);
    } catch (e) {
      if (!mounted) return;
      showFlSnack(
        context,
        source == EvidencePhotoSource.camera
            ? 'Không mở được camera. Hãy kiểm tra quyền Camera hoặc chọn từ thư viện.'
            : 'Không chọn được ảnh: $e',
        tone: FlTone.danger,
      );
    }
  }

  /// Lưu [bytes] vào kho ảnh rồi gắn vào phiếu (bỏ qua khi đã đủ ảnh).
  Future<bool> _attachPhoto(Uint8List bytes) async {
    if (_photoFiles.length >= maxEvidencePhotos) return false;
    final name = await _photoStore.save(bytes);
    if (!mounted) {
      await _photoStore.delete(name);
      return false;
    }
    setState(() {
      _photoFiles.add(name);
      _photoBytes[name] = bytes;
      _addedPhotos.add(name);
    });
    return true;
  }

  /// Lưu ảnh AI đã khoanh vùng hư hỏng làm một ảnh minh chứng mới.
  Future<void> _saveAnalysedPhoto(Uint8List bytes) async {
    if (_photoFiles.length >= maxEvidencePhotos) {
      showFlSnack(
        context,
        'Mỗi phiếu chỉ đính kèm tối đa $maxEvidencePhotos ảnh.',
        tone: FlTone.warning,
      );
      return;
    }
    try {
      if (await _attachPhoto(bytes) && mounted) {
        showFlSnack(context, 'Đã thêm ảnh khoanh vùng vào minh chứng.');
      }
    } catch (e) {
      if (mounted) {
        showFlSnack(context, 'Không lưu được ảnh: $e', tone: FlTone.danger);
      }
    }
  }

  void _removePhoto(String name) {
    setState(() {
      _photoFiles.remove(name);
      _photoBytes.remove(name);
      if (_addedPhotos.remove(name)) {
        // Ảnh vừa chụp trong lần này: bỏ luôn tệp.
        _photoStore.delete(name);
      } else {
        // Ảnh của bản nháp: chỉ xoá thật sau khi lưu thành công.
        _removedPhotos.add(name);
      }
    });
  }

  /// Chọn tình trạng có hư hỏng nhưng phiếu chưa có vùng hư hỏng nào.
  Widget get _conditionWarning =>
      _condition != AuditCondition.good &&
          _assessment.isUsed &&
          _assessment.rows.isEmpty
      ? const Padding(
          padding: EdgeInsets.only(top: 10),
          child: InfoBanner(
            title: 'Chưa có vùng hư hỏng',
            subtitle:
                'Thêm vùng hư hỏng ở mục Đánh giá bề mặt để tính chi phí, '
                'hoặc chọn lại tình trạng.',
            icon: Icons.warning_amber_rounded,
            tone: FlTone.warning,
          ),
        )
      : const SizedBox.shrink();

  Widget get _photoStrip => _EvidencePhotoStrip(
    files: _photoFiles,
    bytes: _photoBytes,
    enabled: !ref.watch(auditFormControllerProvider).isSaving,
    onAdd: _addPhoto,
    onRemove: _removePhoto,
    onSaveAnalysed: _saveAnalysedPhoto,
  );
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: FlColors.muted),
      ),
    );
  }
}

class _MobileTitle extends StatelessWidget {
  const _MobileTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.controller,
    this.hint,
    this.validator,
    this.suffix,
    this.maxLines = 1,
    this.filled = false,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final String? hint;
  final FormFieldValidator<String>? validator;
  final Widget? suffix;
  final int maxLines;
  final bool filled;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldLabel(label),
        TextFormField(
          controller: controller,
          validator: validator,
          maxLines: maxLines,
          onChanged: onChanged,
          // Phím Return chuyển sang ô kế tiếp thay vì đứng yên.
          textInputAction: maxLines == 1 ? TextInputAction.next : null,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            hintText: hint,
            suffixIcon: suffix,
            fillColor: filled ? FlColors.surfaceAlt : FlColors.surface,
          ),
        ),
      ],
    );
  }
}

class _ConditionOption extends StatelessWidget {
  const _ConditionOption({
    required this.condition,
    required this.selected,
    required this.onTap,
  });

  final AuditCondition condition;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = condition.tone;
    return Material(
      color: selected ? tone.background : FlColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FlRadius.control),
        side: BorderSide(
          color: selected
              ? tone.foreground.withValues(alpha: 0.4)
              : FlColors.border,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FlRadius.control),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              if (selected) ...[
                Icon(Icons.circle, size: 9, color: tone.foreground),
                const Gap(8),
              ],
              Flexible(
                child: Text(
                  condition.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: selected ? tone.foreground : FlColors.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MobileConditionChip extends StatelessWidget {
  const _MobileConditionChip({
    required this.condition,
    required this.selected,
    required this.onTap,
  });

  final AuditCondition condition;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tone = condition.tone;
    return Material(
      color: selected ? tone.background : FlColors.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? Colors.transparent : FlColors.border,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (selected) ...[
                Icon(Icons.circle, size: 7, color: tone.foreground),
                const Gap(5),
              ],
              Flexible(
                child: Text(
                  condition.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? tone.foreground : FlColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper({
    required this.quantity,
    required this.enabled,
    required this.onChanged,
    this.surface = FlColors.background,
  });

  final int quantity;
  final bool enabled;
  final ValueChanged<int> onChanged;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    Widget button(IconData icon, int delta, {bool accent = false}) {
      return SizedBox(
        width: 46,
        height: 38,
        child: Material(
          color: accent ? FlColors.primarySoft : FlColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(FlRadius.control),
            side: BorderSide(
              color: accent ? Colors.transparent : FlColors.border,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(FlRadius.control),
            onTap: enabled ? () => onChanged(delta) : null,
            child: Icon(
              icon,
              size: 18,
              color: accent ? FlColors.primary : FlColors.ink,
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(FlRadius.control),
        border: surface == FlColors.surface
            ? Border.all(color: FlColors.border)
            : null,
      ),
      child: Row(
        children: [
          button(Icons.remove_rounded, -1),
          Expanded(
            child: Text(
              quantity.toString().padLeft(2, '0'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
            ),
          ),
          button(Icons.add_rounded, 1, accent: surface == FlColors.surface),
        ],
      ),
    );
  }
}

class _QuickAdd extends StatelessWidget {
  const _QuickAdd({
    required this.enabled,
    required this.onAdd,
    this.compact = false,
  });

  final bool enabled;
  final ValueChanged<int> onAdd;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final (i, n) in const [1, 5, 10].indexed) ...[
          if (i > 0) const Gap(8),
          Expanded(
            child: OutlinedButton(
              onPressed: enabled ? () => onAdd(n) : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: compact ? FlColors.primary : FlColors.ink,
                backgroundColor: compact
                    ? FlColors.surfaceAlt
                    : FlColors.surface,
              ),
              child: Text('+$n'),
            ),
          ),
        ],
      ],
    );
  }
}

/// Dải ảnh minh chứng: ảnh nhỏ kèm nút xoá, và ô thêm ảnh khi còn chỗ.
class _EvidencePhotoStrip extends StatelessWidget {
  const _EvidencePhotoStrip({
    required this.files,
    required this.bytes,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
    required this.onSaveAnalysed,
  });

  final List<String> files;
  final Map<String, Uint8List> bytes;
  final bool enabled;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  /// Lưu ảnh đã tô mask (từ hộp thoại "Vùng hư hỏng") làm ảnh minh chứng.
  final ValueChanged<Uint8List> onSaveAnalysed;

  static const double _tile = 84;

  void _openAnalysis(BuildContext context, Uint8List photo) {
    final analysis = analyzeDamagePhoto(photo);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Vùng hư hỏng'),
        content: SizedBox(
          width: 480,
          child: FutureBuilder(
            future: analysis,
            builder: (context, snapshot) {
              final result = snapshot.data;
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.memory(result?.image ?? photo, fit: BoxFit.contain),
                    const Gap(12),
                    if (snapshot.connectionState != ConnectionState.done) ...[
                      const LinearProgressIndicator(),
                      const Gap(8),
                      const Text('Đang phân tích ảnh…'),
                    ] else if (snapshot.hasError)
                      const Text('Không phân tích được ảnh. Hãy thử lại.')
                    else if (result == null || result.labels.isEmpty)
                      const Text('AI chưa phát hiện vùng hư hỏng.')
                    else
                      Text(result.labels.join(' · ')),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Đóng'),
          ),
          FutureBuilder(
            future: analysis,
            builder: (context, snapshot) {
              final result = snapshot.data;
              final canSave =
                  result != null &&
                  result.labels.isNotEmpty &&
                  files.length < maxEvidencePhotos;
              return FilledButton.icon(
                onPressed: canSave
                    ? () {
                        Navigator.of(context).pop();
                        onSaveAnalysed(result.image);
                      }
                    : null,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text('Lưu làm minh chứng'),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final name in files)
              SizedBox(
                width: _tile,
                height: _tile,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(FlRadius.control),
                        child: bytes[name] == null
                            ? const ColoredBox(
                                color: FlColors.surfaceAlt,
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: FlColors.muted,
                                ),
                              )
                            : InkWell(
                                onTap: enabled && supportsDamageSegmentation
                                    ? () => _openAnalysis(context, bytes[name]!)
                                    : null,
                                child: Image.memory(
                                  bytes[name]!,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                  semanticLabel: supportsDamageSegmentation
                                      ? 'Phân tích ảnh minh chứng bằng AI'
                                      : 'Ảnh minh chứng',
                                ),
                              ),
                      ),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: Semantics(
                        button: true,
                        label: 'Xoá ảnh',
                        child: InkWell(
                          onTap: enabled ? () => onRemove(name) : null,
                          customBorder: const CircleBorder(),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: const BoxDecoration(
                              color: FlColors.danger,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (files.length < maxEvidencePhotos)
              Material(
                color: FlColors.surfaceAlt,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(FlRadius.control),
                  side: const BorderSide(color: FlColors.border),
                ),
                child: InkWell(
                  onTap: enabled ? onAdd : null,
                  borderRadius: BorderRadius.circular(FlRadius.control),
                  child: const SizedBox(
                    width: _tile,
                    height: _tile,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.add_a_photo_outlined,
                          size: 22,
                          color: FlColors.primary,
                        ),
                        Gap(6),
                        Text(
                          'Thêm ảnh',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: FlColors.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (supportsDamageSegmentation && bytes.isNotEmpty) ...[
          const Gap(8),
          const Text('Chạm vào ảnh để AI khoanh vùng hư hỏng.'),
        ],
        const Gap(8),
        Text(
          '${files.length}/$maxEvidencePhotos ảnh',
          style: const TextStyle(fontSize: 11, color: FlColors.muted),
        ),
      ],
    );
  }
}

/// Danh sách bề mặt trong danh mục để chọn khi không quét được thẻ QR.
class _SurfacePickerSheet extends StatefulWidget {
  const _SurfacePickerSheet({required this.assets});

  final List<AssetModel> assets;

  @override
  State<_SurfacePickerSheet> createState() => _SurfacePickerSheetState();
}

class _SurfacePickerSheetState extends State<_SurfacePickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final items = [
      for (final a in widget.assets)
        if (q.isEmpty ||
            [
              a.code,
              a.name,
              a.area ?? '',
              a.location ?? '',
            ].any((f) => f.toLowerCase().contains(q)))
          a,
    ];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Chọn bề mặt',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const Gap(12),
              TextField(
                key: const Key('surface-search'),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Tìm theo mã, tên, tòa nhà, phòng',
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const Gap(8),
              Expanded(
                child: items.isEmpty
                    ? const Center(
                        child: Text(
                          'Không có bề mặt phù hợp. Gõ mã trực tiếp vào ô Mã bề mặt.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: FlColors.muted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final a = items[i];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(a.name.isEmpty ? a.code : a.name),
                            subtitle: Text(
                              [
                                a.code,
                                if (a.location?.isNotEmpty ?? false)
                                  a.location!,
                                if (a.area?.isNotEmpty ?? false) a.area!,
                              ].join(' · '),
                            ),
                            onTap: () => Navigator.of(context).pop(a),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
