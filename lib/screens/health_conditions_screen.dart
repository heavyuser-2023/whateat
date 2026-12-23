import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/health_condition.dart';
import '../services/health_profile_service.dart';
import '../theme/app_theme.dart';
import '../utils/logger.dart';

class HealthConditionsScreen extends StatefulWidget {
  /// When true, displays onboarding-oriented wording (e.g., first-time setup).
  final bool isOnboardingMode;

  /// Optional custom primary CTA label.
  final String? confirmButtonLabel;

  const HealthConditionsScreen({
    super.key,
    this.isOnboardingMode = false,
    this.confirmButtonLabel,
  });

  @override
  State<HealthConditionsScreen> createState() => _HealthConditionsScreenState();
}

class _HealthConditionsScreenState extends State<HealthConditionsScreen> {
  final TextEditingController _customController = TextEditingController();
  List<HealthCondition> _healthConditions = [];
  List<String> _customConditions = [];
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isSpecializedExpanded = false;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() => _isLoading = true);
    try {
      final profile = await HealthProfileService.loadProfile();
      final hasSelectedSpecialized = profile.allConditions.any(
        (c) => c.group == HealthConditionGroup.specialized && c.isSelected,
      );

      if (!mounted) return;
      setState(() {
        _healthConditions = profile.allConditions;
        _customConditions = profile.customConditions;
        _isSpecializedExpanded = hasSelectedSpecialized;
        _isLoading = false;
      });
    } catch (e) {
      AppLogger.error('건강 프로필 불러오기 오류', e);
      if (!mounted) return;
      setState(() {
        _healthConditions = defaultHealthConditions
            .map((c) => c.copyWith(isSelected: false))
            .toList();
        _customConditions = [];
        _isLoading = false;
      });
    }
  }

  int get _selectedTotalCount =>
      _healthConditions.where((c) => c.isSelected).length +
      _customConditions.length;

  void _toggleCondition(HealthCondition target) {
    setState(() {
      final index = _healthConditions.indexWhere((c) => c.id == target.id);
      if (index != -1) {
        _healthConditions[index] =
            _healthConditions[index].copyWith(isSelected: !target.isSelected);
      }
    });
  }

  void _addCustomCondition([String? presetText]) {
    final raw = presetText ?? _customController.text;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;

    if (_customConditions.length >= HealthProfileService.maxCustomConditions) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            '직접 입력 조건은 최대 ${HealthProfileService.maxCustomConditions}개까지 추가할 수 있어요',
          ),
        ),
      );
      return;
    }

    final updated =
        HealthProfileService.addCustomCondition(_customConditions, trimmed);
    setState(() {
      _customConditions = updated;
      if (presetText == null) {
        _customController.clear();
      }
    });
  }

  void _removeCustomCondition(String tag) {
    setState(() {
      _customConditions =
          HealthProfileService.removeCustomCondition(_customConditions, tag);
    });
  }

  void _clearAllSelections() {
    setState(() {
      _healthConditions =
          _healthConditions.map((c) => c.copyWith(isSelected: false)).toList();
      _customConditions = [];
    });
  }

  Future<void> _saveAndClose() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);

    try {
      await HealthProfileService.saveProfile(
        conditions: _healthConditions,
        customConditions: _customConditions,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      AppLogger.error('건강 프로필 저장 오류', e);
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('프로필 저장 중 오류가 발생했습니다.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final popularList = _healthConditions
        .where((c) => c.group == HealthConditionGroup.popular)
        .toList();
    final checkupList = _healthConditions
        .where((c) => c.group == HealthConditionGroup.checkup)
        .toList();
    final specializedList = _healthConditions
        .where((c) => c.group == HealthConditionGroup.specialized)
        .toList();

    final specializedSelectedCount =
        specializedList.where((c) => c.isSelected).length;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.white.withValues(alpha: 0.85),
          elevation: 0,
          flexibleSpace: ClipRRect(
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(color: Colors.transparent),
            ),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            onPressed: () => Navigator.of(context).pop(false),
          ),
          title: Text(
            widget.isOnboardingMode ? '내 식단 목표 설정' : '건강 · 식단 프로필',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            if (_selectedTotalCount > 0)
              TextButton(
                onPressed: _clearAllSelections,
                child: const Text(
                  '초기화',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFE8FBF6),
                Color(0xFFF8F9FB),
              ],
              stops: [0.0, 0.45],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    physics: const BouncingScrollPhysics(),
                    children: [
                      _buildHeaderCard(),
                      const SizedBox(height: 16),
                      _buildChipSectionCard(
                        title: HealthConditionGroup.popular.title,
                        subtitle: '가장 많이 선택하는 일상 식단 목표예요',
                        icon: Icons.bolt_rounded,
                        accentColor: AppColors.primary,
                        conditions: popularList,
                      ),
                      const SizedBox(height: 14),
                      _buildChipSectionCard(
                        title: HealthConditionGroup.checkup.title,
                        subtitle: '건강검진 수치나 평소 관리 중인 항목을 골라주세요',
                        icon: Icons.favorite_rounded,
                        accentColor: AppColors.secondary,
                        conditions: checkupList,
                      ),
                      const SizedBox(height: 14),
                      _buildCustomConditionCard(),
                      const SizedBox(height: 14),
                      _buildSpecializedCollapsibleCard(
                        conditions: specializedList,
                        selectedCount: specializedSelectedCount,
                      ),
                    ],
                  ),
          ),
        ),
        bottomNavigationBar: _buildBottomBar(),
      ),
    );
  }

  Widget _buildHeaderCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFD5F2EC)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: const Color(0xFFE0F2F1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.tune_rounded,
              color: AppColors.secondary,
              size: 24,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.isOnboardingMode
                      ? '딱 한 번만 설정해 두세요!'
                      : '내 기준에 맞춰 신호등을 판독해요',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '저장해 두면 다음부터 홈에서 사진만 찍어 바로 3초 신호등 분석을 받을 수 있어요.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.grey.shade600,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChipSectionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accentColor,
    required List<HealthCondition> conditions,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accentColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: conditions.map(_buildConditionChip).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildConditionChip(HealthCondition condition) {
    final isSelected = condition.isSelected;
    return FilterChip(
      label: Text(condition.name),
      selected: isSelected,
      onSelected: (_) => _toggleCondition(condition),
      showCheckmark: true,
      checkmarkColor: Colors.white,
      selectedColor: AppColors.secondary,
      backgroundColor: AppColors.background,
      labelStyle: TextStyle(
        color: isSelected ? Colors.white : AppColors.textPrimary,
        fontSize: 13.5,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
      ),
      side: BorderSide(
        color: isSelected ? AppColors.secondary : Colors.grey.shade200,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      tooltip: condition.description,
    );
  }

  Widget _buildCustomConditionCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.edit_note_rounded, color: AppColors.secondary, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '직접 입력 (알레르기 · 복용약 · 식습관)',
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '목록에 없는 알레르기, 복용 중인 약, 피하고 싶은 식재료를 자유롭게 추가하세요',
            style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customController,
                  textInputAction: TextInputAction.done,
                  maxLength: 30,
                  onSubmitted: (_) => _addCustomCondition(),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '예: 갑각류 알레르기, 와파린 복용',
                    hintStyle: TextStyle(
                      color: Colors.grey.shade400,
                      fontSize: 13.5,
                    ),
                    filled: true,
                    fillColor: AppColors.background,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () => _addCustomCondition(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.secondary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  '추가',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          if (_customConditions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _customConditions
                  .map(
                    (tag) => InputChip(
                      label: Text(tag),
                      onDeleted: () => _removeCustomCondition(tag),
                      deleteIconColor: Colors.white,
                      backgroundColor: AppColors.secondary,
                      labelStyle: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            '빠른 추가',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Colors.grey.shade500,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: suggestedCustomConditions
                .where(
                  (s) => !_customConditions
                      .any((c) => c.toLowerCase() == s.toLowerCase()),
                )
                .map(
                  (suggestion) => ActionChip(
                    label: Text('+ $suggestion'),
                    onPressed: () => _addCustomCondition(suggestion),
                    backgroundColor: const Color(0xFFF0FDF8),
                    labelStyle: const TextStyle(
                      fontSize: 12,
                      color: AppColors.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                    side: const BorderSide(color: Color(0xFFB2DFDB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    visualDensity: VisualDensity.compact,
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildSpecializedCollapsibleCard({
    required List<HealthCondition> conditions,
    required int selectedCount,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: _isSpecializedExpanded,
          onExpansionChanged: (expanded) {
            setState(() => _isSpecializedExpanded = expanded);
          },
          tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          leading: const Icon(
            Icons.medical_services_outlined,
            color: AppColors.textBody,
            size: 20,
          ),
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  '세부 전문 질환 관리',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (selectedCount > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.chipBackground,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$selectedCount개 선택',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondary,
                    ),
                  ),
                ),
            ],
          ),
          subtitle: Text(
            '신장 질환 · 임신성 당뇨 · 암 치료 중 식단 등',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: conditions.map(_buildConditionChip).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final String buttonLabel = widget.confirmButtonLabel ??
        (_selectedTotalCount > 0
            ? (widget.isOnboardingMode
                ? '$_selectedTotalCount개 기준으로 시작하기'
                : '$_selectedTotalCount개 조건 저장하기')
            : (widget.isOnboardingMode
                ? '일반 건강 기준으로 시작하기'
                : '조건 없이 일반 건강 기준 저장'));

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        14 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SizedBox(
        width: double.infinity,
        height: 54,
        child: ElevatedButton.icon(
          onPressed: _isSaving ? null : _saveAndClose,
          icon: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.check_circle_outline_rounded, size: 20),
          label: Text(
            _isSaving ? '저장 중...' : buttonLabel,
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}