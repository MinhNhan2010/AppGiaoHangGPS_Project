import 'package:flutter/material.dart';

import '../../core/theme/ghst_theme_tokens.dart';
import '../../core/utils/currency_formatter.dart';
import '../../domain/entities/vehicle_class.dart';
import '../widgets/animated_3d_ui_icons.dart';
import '../widgets/ghst_button_icon.dart';
import '../widgets/ghst_home_promo_showcase.dart';

/// Full-screen promotional showcase and landing page for GHST Express (`/promo`).
class GhstPromoLandingScreen extends StatelessWidget {
  const GhstPromoLandingScreen({
    super.key,
    this.onStartOrder,
    this.onTrackOrder,
    this.onQuickOrder,
    this.showAppBar = true,
  });

  final VoidCallback? onStartOrder;
  final VoidCallback? onTrackOrder;
  final ValueChanged<Map<String, dynamic>>? onQuickOrder;
  final bool showAppBar;

  static const _capabilities = <(String, String, Icon3dStyle)>[
    (
      'Định vị GPS 3D & Lọc Kalman',
      'Hiển thị vị trí tài xế theo thời gian thực với góc nghiêng phối cảnh 55° và làm mượt nhiễu GPS.',
      Icon3dStyle.gpsPinRadar,
    ),
    (
      'Điều phối ưu tiên ≤ 1,5 km',
      'Thuật toán ghép đơn 4 vòng khoảng cách ưu tiên tài xế gần nhất để rút ngắn thời gian nhận hàng.',
      Icon3dStyle.scooterExpress,
    ),
    (
      'Thu hộ COD & Trả trước/sau',
      'Tính trước tiền hàng thu hộ, cước ship người gửi trả trước hoặc người nhận trả sau minh bạch.',
      Icon3dStyle.walletVault,
    ),
    (
      'QR Thanh toán giả lập 24/7',
      'Sinh mã QR EMVCo VietQR riêng cho từng đơn hàng và đối soát trạng thái thanh toán tức thì.',
      Icon3dStyle.parcelBox,
    ),
    (
      'Box Chat Đôi & Nhập Giọng Nói',
      'Trò chuyện 1-1 Tài xế – Khách và Cộng đồng Tài xế có thanh kéo nhanh cùng nút nhập giọng nói.',
      Icon3dStyle.aiAssistant,
    ),
    (
      'Cửa hàng & Hàng loạt B2B',
      'Nhập danh sách đơn CSV, xuất vận đơn khổ A6 và theo dõi SLA giao đúng hẹn cho shop online.',
      Icon3dStyle.merchantStore,
    ),
  ];

  static const _steps = <(String, String, String)>[
    (
      '01',
      'Chọn điểm lấy – giao & hạng xe',
      'Nhập hoặc nói địa chỉ nhận hàng, gợi ý COD phù hợp với khoảng cách km.',
    ),
    (
      '02',
      'Khớp tài xế gần nhất ≤ 1,5 km',
      'Hệ thống tìm đối tác lân cận có tốc độ nhận đơn nhanh và chi phí tối ưu.',
    ),
    (
      '03',
      'Theo dõi GPS 3D & thanh toán QR',
      'Xem bản đồ trực tiếp, chat với tài xế và thanh toán COD/QR an toàn.',
    ),
  ];

  void _handleStart(BuildContext context) {
    if (onStartOrder != null) {
      onStartOrder!();
      return;
    }
    Navigator.of(context).pushReplacementNamed('/');
  }

  void _handleTrack(BuildContext context) {
    if (onTrackOrder != null) {
      onTrackOrder!();
      return;
    }
    Navigator.of(context).pushNamed('/track');
  }

  void _handleQuickOrder(BuildContext context, Map<String, dynamic> preset) {
    if (onQuickOrder != null) {
      onQuickOrder!(preset);
      return;
    }
    _handleStart(context);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GhstThemeTokens.of(context);
    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: showAppBar
          ? AppBar(
              title: const Text('GHST Express · Giới thiệu & Ưu đãi'),
              actions: [
                TextButton.icon(
                  onPressed: () => _handleTrack(context),
                  icon: const GhstButtonIcon.glyph(
                    GhstActionKind.search,
                    size: 16,
                  ),
                  label: const Text('Tra cứu đơn'),
                ),
                const SizedBox(width: 8),
              ],
            )
          : null,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeroBanner(context, tokens),
                const SizedBox(height: 18),
                GhstHomePromoShowcase(
                  canCreateOrder: true,
                  onCreateOrder: (preset) => _handleQuickOrder(context, preset),
                ),
                const SizedBox(height: 22),
                _buildFleetSection(context, tokens),
                const SizedBox(height: 22),
                _buildCapabilitiesSection(tokens),
                const SizedBox(height: 22),
                _buildHowItWorksSection(tokens),
                const SizedBox(height: 22),
                _buildPartnerBanner(context, tokens),
                const SizedBox(height: 18),
                Center(
                  child: Text(
                    'GHST EXPRESS · Nền tảng giao hàng định vị GPS thời gian thực đa nền tảng',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: tokens.inkMuted),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeroBanner(BuildContext context, GhstThemeTokens tokens) {
    return GhstAuroraBanner(
      key: const ValueKey('promo-landing-hero'),
      gradient: tokens.heroGradient,
      accentOrbColor: const Color(0x526EE7B7),
      interactive3d: true,
      padding: const EdgeInsets.all(22),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 720;
          final heroText = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                  ),
                ),
                child: const Text(
                  'GIAO HÀNG THÔNG MINH THỜI GIAN THỰC',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'GHST EXPRESS — Giao Siêu Tốc Định Vị GPS 3D',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Kết nối Khách hàng, Tài xế và Shop chỉ trong vài giây. '
                'Ưu tiên tài xế gần bán kính ≤ 1,5 km, gợi ý COD linh hoạt, thanh toán VietQR từng đơn và hỗ trợ AI giọng nói 24/7.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.90),
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: const [
                  _HeroMetricChip(label: '5 hạng phương tiện'),
                  _HeroMetricChip(label: 'Ưu tiên tài xế ≤ 1,5 km'),
                  _HeroMetricChip(label: 'Chia sẻ doanh thu 80/20'),
                  _HeroMetricChip(label: 'QR VietQR & AI Voice'),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('promo-landing-start-order'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF6EE7B7),
                      foregroundColor: tokens.onAccentInk,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () => _handleStart(context),
                    icon: const GhstButtonIcon.glyph(
                      GhstActionKind.plus,
                      size: 18,
                    ),
                    label: const Text(
                      'Đặt đơn giao ngay',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey('promo-landing-track-order'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.10),
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.34),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () => _handleTrack(context),
                    icon: const GhstButtonIcon.glyph(
                      GhstActionKind.gps,
                      size: 18,
                      color: Colors.white,
                    ),
                    label: const Text('Tra cứu vận đơn'),
                  ),
                ],
              ),
            ],
          );

          if (!wide) return heroText;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: heroText),
              const SizedBox(width: 24),
              const Animated3dIconBadge(
                style: Icon3dStyle.gpsPinRadar,
                size: 108,
                showRadarPulse: false,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFleetSection(BuildContext context, GhstThemeTokens tokens) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Đội xe 5 hạng — Từ tài liệu gọn nhẹ đến hàng tải 1,5 tấn',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900
                  ? 5
                  : constraints.maxWidth >= 560
                  ? 3
                  : 1;
              final cardWidth = (constraints.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final v in VehicleClass.all)
                    SizedBox(
                      width: cardWidth,
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: tokens.cardSubtle,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: tokens.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v.label,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: tokens.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tải tối đa ${v.maxKg} kg',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.sapphire.foreground,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              v.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.inkSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              v.baseFee > 0
                                  ? 'Phụ phí từ ${CurrencyFormatter.formatVnd(v.baseFee)}'
                                  : 'Cước chuẩn tiết kiệm',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: tokens.emerald.foreground,
                              ),
                            ),
                            const SizedBox(height: 8),
                            FilledButton.tonal(
                              onPressed: () => _handleQuickOrder(context, {
                                'vehicle_type': v.id,
                                'service_type': v.heavy ? 'truck' : 'express',
                                if (v == VehicleClass.evScooter)
                                  'prefer_ev': true,
                              }),
                              child: const Text('Chọn xe này'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCapabilitiesSection(GhstThemeTokens tokens) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Điểm khác biệt của nền tảng GHST',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 880
                  ? 3
                  : constraints.maxWidth >= 560
                  ? 2
                  : 1;
              final width = (constraints.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final cap in _capabilities)
                    SizedBox(
                      width: width,
                      child: Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: tokens.cardSubtle,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: tokens.border),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            GhstAiIcon(
                              style: cap.$3,
                              size: 38,
                              borderRadius: 10,
                              selected: true,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    cap.$1,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    cap.$2,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: tokens.inkSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildHowItWorksSection(GhstThemeTokens tokens) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Gửi hàng chỉ với 3 bước đơn giản',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: tokens.ink,
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 700 ? 3 : 1;
              final width = (constraints.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final step in _steps)
                    SizedBox(
                      width: width,
                      child: Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: tokens.emerald.fill,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: tokens.emerald.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Bước ${step.$1}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: tokens.emerald.foreground,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              step.$2,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                                color: tokens.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              step.$3,
                              style: TextStyle(
                                fontSize: 12,
                                color: tokens.inkSecondary,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPartnerBanner(BuildContext context, GhstThemeTokens tokens) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: tokens.aiGradient,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Sẵn sàng trải nghiệm GHST ngay hôm nay?',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Dù bạn là Khách hàng cá nhân, Shop B2B giao nhiều đơn mỗi ngày hay Đối tác Tài xế muốn tối ưu thu nhập 80/20, GHST luôn đồng hành trên mọi tuyến đường.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.90),
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: tokens.primary,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            ),
            onPressed: () => _handleStart(context),
            icon: const GhstButtonIcon.glyph(GhstActionKind.forward, size: 17),
            label: const Text(
              'Mở ứng dụng GHST',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroMetricChip extends StatelessWidget {
  const _HeroMetricChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
