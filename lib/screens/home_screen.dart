import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/diet_summary.dart';
import '../repositories/food_repository.dart';
import '../services/camera_service.dart';
import '../services/health_profile_service.dart';
import '../theme/app_theme.dart';
import '../utils/logger.dart';
import '../widgets/google_banner_ad.dart';
import '../widgets/weekly_diet_summary_card.dart';
import 'health_conditions_screen.dart';
import 'meal_history_screen.dart';
import 'recommendations_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final FoodRepository _foodRepository = FoodRepository();
  final CameraService _cameraService = CameraService();

  WeeklyDietSummary _weeklySummary = WeeklyDietSummary.fromMeals(const []);
  HealthProfile _healthProfile = const HealthProfile(
    allConditions: [],
    customConditions: [],
    hasCompletedSetup: false,
  );
  bool _isLaunchingPicker = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDashboardData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadDashboardData();
    }
  }

  Future<void> _loadDashboardData() async {
    try {
      final results = await Future.wait([
        _foodRepository.getWeeklyDietSummary(),
        HealthProfileService.loadProfile(),
      ]);

      if (!mounted) return;
      setState(() {
        _weeklySummary = results[0] as WeeklyDietSummary;
        _healthProfile = results[1] as HealthProfile;
      });
    } catch (e) {
      AppLogger.warning('HomeScreen: 대시보드 데이터 불러오기 실패: $e');
    }
  }

  Future<void> _openMealHistory() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const MealHistoryScreen(refreshOnShow: true),
      ),
    );
    await _loadDashboardData();
  }

  Future<bool> _openHealthProfile({
    bool isOnboarding = false,
    String? confirmLabel,
  }) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => HealthConditionsScreen(
          isOnboardingMode: isOnboarding,
          confirmButtonLabel: confirmLabel,
        ),
      ),
    );
    await _loadDashboardData();
    return saved == true;
  }

  Future<void> _startInstantAnalysis({required bool fromCamera}) async {
    if (_isLaunchingPicker) return;

    // First-time user: 1-time quick profile setup, then proceed straight into capture
    if (!_healthProfile.hasCompletedSetup) {
      final completed = await _openHealthProfile(
        isOnboarding: true,
        confirmLabel: fromCamera ? '설정 완료하고 카메라 열기' : '설정 완료하고 사진 고르기',
      );
      if (!completed || !mounted) return;
    }

    setState(() => _isLaunchingPicker = true);
    File? imageFile;
    try {
      imageFile = fromCamera
          ? await _cameraService.takePicture()
          : await _cameraService.pickImageFromGallery();
    } catch (e) {
      AppLogger.error('사진 가져오기 오류', e);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('사진을 불러오는 중 오류가 발생했습니다.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLaunchingPicker = false);
      }
    }

    if (imageFile == null || !mounted) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RecommendationsScreen(
          imageFile: imageFile!,
          healthConditions: _healthProfile.activeConditionNames,
        ),
      ),
    );
    await _loadDashboardData();
  }

  @override
  Widget build(BuildContext context) {
    final double statusBarHeight = MediaQuery.of(context).padding.top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: false,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(
                  'assets/images/whateat_icon.png',
                  width: 30,
                  height: 30,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 8),
              const Text(
                'What Eat',
                style: TextStyle(
                  color: AppColors.secondary,
                  fontWeight: FontWeight.w900,
                  fontSize: 20,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12.0),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.75),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 8,
                    ),
                  ],
                ),
                child: IconButton(
                  icon: const Icon(
                    Icons.history_rounded,
                    color: AppColors.secondary,
                  ),
                  onPressed: _openMealHistory,
                  tooltip: '식사 기록 보기',
                ),
              ),
            ),
          ],
        ),
        body: Stack(
          children: [
            Container(
              width: double.infinity,
              height: double.infinity,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFFE0F7FA),
                    Color(0xFFE8F5E9),
                    Color(0xFFFFFFFF),
                  ],
                  stops: [0.0, 0.48, 1.0],
                ),
              ),
            ),
            Positioned(
              top: -90,
              right: -50,
              child: Container(
                width: 280,
                height: 280,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.tertiary.withValues(alpha: 0.28),
                ),
              ),
            ),
            Positioned(
              bottom: -60,
              left: -90,
              child: Container(
                width: 360,
                height: 360,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.primary.withValues(alpha: 0.09),
                ),
              ),
            ),
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 50, sigmaY: 50),
              child: Container(color: Colors.transparent),
            ),
            SafeArea(
              top: false,
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.only(
                  top: statusBarHeight + kToolbarHeight + 8,
                  left: 20.0,
                  right: 20.0,
                  bottom: 36.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _buildHeroCopy(context),
                    const SizedBox(height: 16),
                    _buildProfileChipBar(),
                    const SizedBox(height: 18),
                    _buildCaptureHubCard(context),
                    const SizedBox(height: 20),
                    WeeklyDietSummaryCard(
                      summary: _weeklySummary,
                      compact: true,
                      onTap: _openMealHistory,
                    ),
                    const SizedBox(height: 18),
                    _buildDisclaimer(context),
                    const SizedBox(height: 18),
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: const GoogleBannerAd(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroCopy(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFB2DFDB)),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MiniTrafficDots(),
              SizedBox(width: 7),
              Text(
                '먹기 전 3초 AI 식단 신호등',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.secondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '칼로리 적지 마세요.\n찍으면 바로 알려드려요',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w900,
                height: 1.28,
                letterSpacing: -0.7,
              ),
        ),
      ],
    );
  }

  Widget _buildProfileChipBar() {
    final activeNames = _healthProfile.activeConditionNames;
    final hasConditions = activeNames.isNotEmpty;
    final previewTags = activeNames.take(3).toList();
    final remainingCount = activeNames.length - previewTags.length;

    return Material(
      color: Colors.white.withValues(alpha: 0.88),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: () => _openHealthProfile(isOnboarding: false),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: hasConditions
                  ? const Color(0xFFB2DFDB)
                  : const Color(0xFFFDE68A),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: hasConditions
                      ? const Color(0xFFE0F2F1)
                      : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  hasConditions
                      ? Icons.health_and_safety_rounded
                      : Icons.tune_rounded,
                  color: hasConditions
                      ? AppColors.secondary
                      : const Color(0xFFB45309),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: hasConditions
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '내 판독 기준',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textBody,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              ...previewTags.map(
                                (tag) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.chipBackground,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    tag,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.secondary,
                                    ),
                                  ),
                                ),
                              ),
                              if (remainingCount > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.grey.shade100,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    '+$remainingCount',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.grey.shade700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _healthProfile.hasCompletedSetup
                                ? '일반 건강 기준으로 판독 중'
                                : '내 목표 · 건강 상태를 설정해 보세요',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '혈당·다이어트·건강검진 항목 선택 시 더 정확해요',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  '변경',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.secondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCaptureHubCard(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.secondary.withValues(alpha: 0.08),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _buildScanModePill(Icons.restaurant_rounded, '한 끼 밥상'),
              const SizedBox(width: 6),
              _buildScanModePill(Icons.menu_book_rounded, '메뉴판·배달'),
              const SizedBox(width: 6),
              _buildScanModePill(Icons.fact_check_outlined, '영양성분표'),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '사진 유형을 AI가 자동 판별해 신호등과 먹는 꿀팁을 알려드려요',
            style: TextStyle(
              fontSize: 12.5,
              color: Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Container(
            height: 60,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primary, AppColors.secondary],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: ElevatedButton.icon(
              onPressed: _isLaunchingPicker
                  ? null
                  : () => _startInstantAnalysis(fromCamera: true),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.transparent,
                shadowColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              icon: _isLaunchingPicker
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      Icons.camera_alt_rounded,
                      color: Colors.white,
                      size: 24,
                    ),
              label: const Text(
                '사진 찍고 3초 신호등 판독',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              onPressed: _isLaunchingPicker
                  ? null
                  : () => _startInstantAnalysis(fromCamera: false),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.secondary,
                backgroundColor: const Color(0xFFF5FDFB),
                side: const BorderSide(color: Color(0xFFB2DFDB), width: 1.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.photo_library_outlined, size: 20),
              label: const Text(
                '앨범 · 배달앱 캡처 불러오기',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScanModePill(IconData icon, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: const Color(0xFFF0FDF8),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFD5F2EC)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: AppColors.secondary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDisclaimer(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.9)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: AppColors.secondary,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'AI 분석 결과는 식단 선택을 돕는 참고 정보이며 의학적 진단이나 치료를 대체하지 않습니다.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.8,
                    color: AppColors.textBody,
                    height: 1.45,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniTrafficDots extends StatelessWidget {
  const _MiniTrafficDots();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Dot(Color(0xFF16A34A)),
        SizedBox(width: 3),
        _Dot(Color(0xFFD97706)),
        SizedBox(width: 3),
        _Dot(Color(0xFFDC2626)),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
