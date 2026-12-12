import 'package:flutter/material.dart';

import '../../core/theme/ghst_theme_tokens.dart';
import 'animated_3d_ui_icons.dart';
import 'ghst_button_icon.dart';
import 'ghst_horizontal_drag_bar.dart';

/// Immutable promotional campaign model displayed on the home banner carousel.
class GhstPromoCampaign {
  const GhstPromoCampaign({
    required this.id,
    required this.badge,
    required this.title,
    required this.subtitle,
    required this.ctaLabel,
    required this.iconStyle,
    required this.gradientColors,
    this.orderPreset,
    this.opensFareCompare = false,
    this.opensLanding = false,
  });

  final String id;
  final String badge;
  final String title;
  final String subtitle;
  final String ctaLabel;
  final Icon3dStyle iconStyle;
  final List<Color> gradientColors;
  final Map<String, dynamic>? orderPreset;
  final bool opensFareCompare;
  final bool opensLanding;
}

/// Interactive promotional showcase embedded inside Customer Home and Landing Page.
///
/// Uses manual `PageController` transitions (no periodic timers) and contains no
/// duplicate map/dropdown test fixtures so existing home checks stay clean.
class GhstHomePromoShowcase extends StatefulWidget {
  const GhstHomePromoShowcase({
    super.key,
    required this.onCreateOrder,
    required this.canCreateOrder,
    this.onCompareFares,
    this.onOpenLanding,
    this.compact = false,
  });

  final ValueChanged<Map<String, dynamic>> onCreateOrder;
  final bool canCreateOrder;
  final VoidCallback? onCompareFares;
  final VoidCallback? onOpenLanding;
  final bool compact;

  static const campaigns = <GhstPromoCampaign>[
    GhstPromoCampaign(
      id: 'express_15m',
      badge: 'ƯU ĐÃI HỎA TỐC',
      title: 'Giao Hỏa Tốc Nội Đô 15 Phút',
      subtitle: 'Điều phối ưu tiên tài xế gần bán kính ≤ 1,5 km và định vị GPS 3D trực tuyến.',
      ctaLabel: 'Đặt hỏa tốc ngay',
      iconStyle: Icon3dStyle.scooterExpress,
      gradientColors: [Color(0xFF0F172A), Color(0xFF0369A1)],
      orderPreset: {'service_type': 'express'},
    ),
    GhstPromoCampaign(
      id: 'green_ev',
      badge: 'GIAO HÀNG XANH EV',
      title: 'Đặt Xe Máy Điện Giảm 20% Bằng Xu',
      subtitle: 'Vận chuyển êm ái, ưu tiên tài xế xe điện thân thiện môi trường cho nội đô.',
      ctaLabel: 'Đặt xe điện EV',
      iconStyle: Icon3dStyle.parcelBox,
      gradientColors: [Color(0xFF064E3B), Color(0xFF059669)],
      orderPreset: {
        'vehicle_type': 'ev_scooter',
        'prefer_ev': true,
        'service_type': 'standard',
      },
    ),
    GhstPromoCampaign(
      id: 'b2b_cod_qr',
      badge: 'GIẢI PHÁP SHOP & B2B',
      title: 'Gợi Ý COD Doanh Nghiệp & QR 24/7',
      subtitle: 'Tính cước tự động theo km, hỗ trợ trả trước/trả sau và VietQR từng đơn.',
      ctaLabel: 'So sánh bảng giá',
      iconStyle: Icon3dStyle.cargoTruck,
      gradientColors: [Color(0xFF312E81), Color(0xFF4F46E5)],
      orderPreset: {'vehicle_type': 'van', 'service_type': 'truck'},
      opensFareCompare: true,
    ),
    GhstPromoCampaign(
      id: 'driver_80_20',
      badge: 'ĐỐI TÁC GHST DRIVER',
      title: 'Chiết Khấu 80/20 & Cộng Đồng Trực Tuyến',
      subtitle: 'Theo dõi ví tài xế, kết nối tổng đài và chat giọng nói hai chiều ngay trên app.',
      ctaLabel: 'Khám phá GHST',
      iconStyle: Icon3dStyle.driverPartner,
      gradientColors: [Color(0xFF7C2D12), Color(0xFFD97706)],
      opensLanding: true,
    ),
  ];

  static const _pillars = <(String, String)>[
    ('GPS 3D Kalman', 'Theo dõi mượt 60 FPS'),
    ('Ưu tiên ≤ 1,5 km', 'Khớp tài xế gần nhất'),
    ('COD Trả trước/sau', 'Đối soát minh bạch'),
    ('VietQR & AI Voice', 'Quét mã & nói tiện lợi'),
  ];

  @override
  State<GhstHomePromoShowcase> createState() => _GhstHomePromoShowcaseState();
}

class _GhstHomePromoShowcaseState extends State<GhstHomePromoShowcase> {
  final PageController _pageController = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _goToPage(int index) {
    final target = index.clamp(0, GhstHomePromoShowcase.campaigns.length - 1);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => _pageIndex = target);
  }

  void _triggerCampaign(GhstPromoCampaign campaign) {
    if (campaign.opensLanding && widget.onOpenLanding != null) {
      widget.onOpenLanding!();
      return;
    }
    if (campaign.opensFareCompare && widget.onCompareFares != null) {
      widget.onCompareFares!();
      return;
    }
    if (widget.canCreateOrder && campaign.orderPreset != null) {
      widget.onCreateOrder(campaign.orderPreset!);
      return;
    }
    if (widget.onOpenLanding != null) {
      widget.onOpenLanding!();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = GhstThemeTokens.of(context);
    return Container(
      key: const ValueKey('ghst-home-promo-showcase'),
      padding: EdgeInsets.all(widget.compact ? 14 : 16),
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.borderStrong),
        boxShadow: tokens.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const GhstAiIcon(
                style: Icon3dStyle.voucherFlash,
                size: 24,
                circular: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Chiến dịch & Ưu đãi GHST',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: tokens.ink,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const ValueKey('promo-slide-prev'),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Ưu đãi trước',
                    onPressed: () => _goToPage(
                      (_pageIndex -
                              1 +
                              GhstHomePromoShowcase.campaigns.length) %
                          GhstHomePromoShowcase.campaigns.length,
                    ),
                    icon: const GhstButtonIcon.glyph(
                      GhstActionKind.back,
                      size: 16,
                    ),
                  ),
                  for (
                    var i = 0;
                    i < GhstHomePromoShowcase.campaigns.length;
                    i++
                  )
                    GestureDetector(
                      onTap: () => _goToPage(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        margin: const EdgeInsets.symmetric(horizontal: 2.5),
                        width: _pageIndex == i ? 16 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: _pageIndex == i
                              ? tokens.primary
                              : tokens.borderStrong,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  IconButton(
                    key: const ValueKey('promo-slide-next'),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Ưu đãi tiếp theo',
                    onPressed: () => _goToPage(
                      (_pageIndex + 1) % GhstHomePromoShowcase.campaigns.length,
                    ),
                    icon: const GhstButtonIcon.glyph(
                      GhstActionKind.forward,
                      size: 16,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 460;
              final slideHeight = narrow
                  ? (widget.compact ? 256.0 : 272.0)
                  : (widget.compact ? 204.0 : 220.0);
              return SizedBox(
                height: slideHeight,
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: GhstHomePromoShowcase.campaigns.length,
                  onPageChanged: (idx) => setState(() => _pageIndex = idx),
                  itemBuilder: (context, idx) {
                    final item = GhstHomePromoShowcase.campaigns[idx];
                    return Container(
                      key: ValueKey('promo-slide-${item.id}'),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: item.gradientColors,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: Colors.white.withValues(
                                        alpha: 0.28,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    item.badge,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  item.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: widget.compact ? 16 : 18,
                                    fontWeight: FontWeight.w800,
                                    height: 1.2,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.subtitle,
                                  maxLines: narrow ? 3 : 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.88),
                                    fontSize: 12,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                FilledButton.tonal(
                                  key: ValueKey('promo-cta-${item.id}'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: item.gradientColors.first,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 8,
                                    ),
                                  ),
                                  onPressed: () => _triggerCampaign(item),
                                  child: Text(
                                    item.ctaLabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!narrow) ...[
                            const SizedBox(width: 14),
                            Animated3dIconBadge(
                              style: item.iconStyle,
                              size: 64,
                              showRadarPulse: false,
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          GhstHorizontalDragBar(
            listKey: const ValueKey('promo-pillars-drag-bar'),
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            children: [
              for (final pillar in GhstHomePromoShowcase._pillars)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.cardSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: tokens.border),
                  ),
                  child: Text(
                    '${pillar.$1} · ${pillar.$2}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                    ),
                  ),
                ),
            ],
          ),
          if (widget.onOpenLanding != null) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                key: const ValueKey('home-open-promo-landing'),
                onPressed: widget.onOpenLanding,
                icon: const GhstButtonIcon.glyph(
                  GhstActionKind.sparkle,
                  size: 16,
                ),
                label: const Text('Xem trang quảng cáo GHST'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
