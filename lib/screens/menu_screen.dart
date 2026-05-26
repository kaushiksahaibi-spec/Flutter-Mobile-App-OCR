import 'package:flutter/material.dart';
import 'package:label_scanner/screens/sale_entry_screen.dart';
import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/theme/my_trade_theme.dart';
import 'package:label_scanner/widgets/powered_by_footer.dart';

/// Main menu — gold header, white card sections, bottom navigation bar.
class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key, required this.autoCaptureConfig});

  final AutoCaptureConfig autoCaptureConfig;

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  int _navIndex = 0;

  void _comingSoon(BuildContext context, String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label — coming soon')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffold,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Gold header ─────────────────────────────────────────────────
          _GoldHeader(),
          // ── Body ────────────────────────────────────────────────────────
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Summary metric row
                  const Row(
                    children: [
                      Expanded(
                        child: _MetricCard(
                          color: AppColors.navy,
                          icon: Icons.inventory_2_rounded,
                          value: '—',
                          label: 'Total Stock Items',
                          valueColor: Colors.white,
                          labelColor: Colors.white70,
                          iconColor: Colors.white70,
                        ),
                      ),
                      SizedBox(width: 14),
                      Expanded(
                        child: _MetricCard(
                          color: AppColors.lavender,
                          icon: Icons.currency_rupee_rounded,
                          value: '—',
                          label: 'Total Sale Value',
                          valueColor: AppColors.navy,
                          labelColor: AppColors.textMuted,
                          iconColor: AppColors.navy,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  // Daily trade section
                  const _SectionLabel(text: 'Daily Trade'),
                  const SizedBox(height: 12),
                  _ActionCard(
                    icon: Icons.shopping_cart_rounded,
                    iconBg: AppColors.lavender,
                    iconColor: AppColors.navy,
                    title: 'Purchase',
                    subtitle: 'Record incoming stock',
                    onTap: () => _comingSoon(context, 'Purchase'),
                  ),
                  const SizedBox(height: 10),
                  _ActionCard(
                    icon: Icons.point_of_sale_rounded,
                    iconBg: AppColors.navy,
                    iconColor: Colors.white,
                    title: 'Sale',
                    subtitle: 'Process a sale transaction',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SaleEntryScreen(
                          autoCaptureConfig: widget.autoCaptureConfig,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const _SectionLabel(text: 'Trade Reports'),
                  const SizedBox(height: 12),
                  _ActionCard(
                    icon: Icons.receipt_long_rounded,
                    iconBg: const Color(0xFFFFE0B2),
                    iconColor: AppColors.barOrange,
                    title: 'Sale & Collection Report',
                    subtitle: 'Daily sales summary',
                    onTap: () =>
                        _comingSoon(context, 'Sale & Collection Report'),
                  ),
                  const SizedBox(height: 10),
                  _ActionCard(
                    icon: Icons.inventory_rounded,
                    iconBg: const Color(0xFFDCEDC8),
                    iconColor: Colors.green.shade700,
                    title: 'Stock / Inventory Report',
                    subtitle: 'Current stock levels',
                    onTap: () =>
                        _comingSoon(context, 'Stock/Inventory Report'),
                  ),
                  const SizedBox(height: 10),
                  _ActionCard(
                    icon: Icons.trending_up_rounded,
                    iconBg: const Color(0xFFC8E6C9),
                    iconColor: Colors.teal.shade700,
                    title: 'Profit & Loss Report',
                    subtitle: 'Revenue vs expense breakdown',
                    onTap: () =>
                        _comingSoon(context, 'Profit & Loss Report'),
                  ),
                ],
              ),
            ),
          ),
          const Center(child: PoweredByFooter()),
        ],
      ),
      // ── Bottom navigation bar ─────────────────────────────────────────
      bottomNavigationBar: _BottomNav(
        currentIndex: _navIndex,
        onTap: (i) {
          setState(() => _navIndex = i);
          if (i != 0) _comingSoon(context, ['Home', 'Inventory', 'Settings', 'Account'][i]);
        },
      ),
    );
  }
}

// ── Gold header ───────────────────────────────────────────────────────────────

class _GoldHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.gold,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Logo
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    RichText(
                      text: const TextSpan(
                        style: TextStyle(
                            color: AppColors.textDark, fontSize: 24),
                        children: [
                          TextSpan(
                            text: 'My ',
                            style: TextStyle(fontWeight: FontWeight.w300),
                          ),
                          TextSpan(
                            text: 'Trade',
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Dashboard',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textDark.withValues(alpha: 0.55),
                        fontWeight: FontWeight.w500,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              // Notification bell
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.textDark,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.notifications_none_rounded,
                  color: AppColors.gold,
                  size: 22,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Metric cards ──────────────────────────────────────────────────────────────

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.color,
    required this.icon,
    required this.value,
    required this.label,
    required this.valueColor,
    required this.labelColor,
    required this.iconColor,
  });

  final Color color;
  final IconData icon;
  final String value;
  final String label;
  final Color valueColor;
  final Color labelColor;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.28),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 28),
          const SizedBox(height: 12),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(fontSize: 12, color: labelColor),
          ),
        ],
      ),
    );
  }
}

// ── Section label ─────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        color: AppColors.textDark,
        fontSize: 16,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.3,
      ),
    );
  }
}

// ── Action card ───────────────────────────────────────────────────────────────

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.card),
      elevation: 3,
      shadowColor: AppColors.shadowColor,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(icon, color: iconColor, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Bottom navigation ─────────────────────────────────────────────────────────

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.currentIndex,
    required this.onTap,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;

  static const _items = [
    (icon: Icons.home_rounded, label: 'Home'),
    (icon: Icons.inventory_2_rounded, label: 'Inventory'),
    (icon: Icons.settings_rounded, label: 'Settings'),
    (icon: Icons.person_rounded, label: 'Account'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: AppColors.textDark.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (var i = 0; i < _items.length; i++)
                _NavItem(
                  icon: _items[i].icon,
                  label: _items[i].label,
                  selected: currentIndex == i,
                  onTap: () => onTap(i),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color:
              selected ? AppColors.gold.withValues(alpha: 0.25) : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 24,
              color: selected ? AppColors.textDark : AppColors.textMuted,
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight:
                    selected ? FontWeight.w700 : FontWeight.w500,
                color:
                    selected ? AppColors.textDark : AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
