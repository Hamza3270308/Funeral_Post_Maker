import 'package:flutter/material.dart';
import '../services/user_settings_service.dart';
import '../theme/theme.dart';
import 'policy_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: UserSettingsService.instance,
      builder: (context, _) {
        final settings = UserSettingsService.instance;

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  'Settings',
                  style: const TextStyle(fontSize: 24, letterSpacing: -0.5, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.03),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildSwitchItem(
                    context,
                    icon: Icons.notifications_none_rounded,
                    title: 'Notifications',
                    subtitle: settings.notificationsEnabled
                        ? 'Enabled'
                        : 'Disabled',
                    value: settings.notificationsEnabled,
                    onChanged: (val) {
                      settings.toggleNotifications(val);
                    },
                  ),
                  _buildDivider(),
                  _buildOptionItem(
                    context,
                    icon: Icons.high_quality_outlined,
                    title: 'Export Image Quality',
                    subtitle: settings.exportQuality == '2160p'
                        ? 'Ultra HD (2160p)'
                        : 'Standard HD (1080p)',
                    onTap: () => _showExportQualitySheet(context, settings),
                  ),
                  _buildDivider(),
                  _buildOptionItem(
                    context,
                    icon: Icons.palette_outlined,
                    title: 'Default Canvas Background',
                    subtitle: _getCanvasBgColorName(settings.defaultCanvasBgColor),
                    onTap: () => _showDefaultCanvasBgColorSheet(context, settings),
                  ),
                  _buildDivider(),
                  FutureBuilder<int>(
                    future: settings.getCacheSizeBytes(),
                    builder: (context, snapshot) {
                      final bytes = snapshot.data ?? 0;
                      final mb = (bytes / (1024 * 1024)).toStringAsFixed(1);
                      return _buildOptionItem(
                        context,
                        icon: Icons.cleaning_services_outlined,
                        title: 'Clear Cached Files',
                        subtitle: snapshot.hasData
                            ? '$mb MB temporary files'
                            : 'Calculating cache size...',
                        onTap: () async {
                          await settings.clearTempCache();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Temporary cache cleared.'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                      );
                    },
                  ),
                  _buildDivider(),
                  FutureBuilder<PackageInfo>(
                    future: PackageInfo.fromPlatform(),
                    builder: (context, snapshot) {
                      final version = snapshot.data?.version ?? '1.0.0';
                      final build = snapshot.data?.buildNumber ?? '101';
                      return _buildOptionItem(
                        context,
                        icon: Icons.info_outline_rounded,
                        title: 'App Version',
                        subtitle: 'Funeral Post Maker v$version (Build $build)',
                        onTap: () => _showAppVersionDialog(context),
                      );
                    },
                  ),
                  _buildDivider(),
                  _buildOptionItem(
                    context,
                    icon: Icons.privacy_tip_outlined,
                    title: 'Privacy Policy & Terms',
                    subtitle: 'Read our policies',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const PolicyScreen(),
                        ),
                      );
                    },
                  ),
                  _buildDivider(),
                  _buildOptionItem(
                    context,
                    icon: Icons.help_outline_rounded,
                    title: 'Help & Support',
                    subtitle: 'Get assistance and guides',
                    onTap: () => _showHelpSupportSheet(context),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildOptionItem(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: AppTheme.lightBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: AppTheme.textDark, size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.textDark,
          fontFamily: 'Inter',
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          fontSize: 12,
          color: AppTheme.textGray,
          fontFamily: 'Inter',
        ),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppTheme.textGray,
        size: 20,
      ),
    );
  }

  Widget _buildSwitchItem(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ListTile(
      onTap: () => onChanged(!value),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: AppTheme.lightBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(icon, color: AppTheme.textDark, size: 22),
      ),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.textDark,
          fontFamily: 'Inter',
        ),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(
          fontSize: 12,
          color: AppTheme.textGray,
          fontFamily: 'Inter',
        ),
      ),
      trailing: Switch(
        value: value,
        onChanged: onChanged,
        activeColor: AppTheme.accentNeon,
        activeTrackColor: AppTheme.darkBackground,
      ),
    );
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 68,
      color: AppTheme.borderSoft.withOpacity(0.5),
    );
  }

  // --- INTERACTIVE MODALS & SHEETS ---

  void _showAppVersionDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          "What's New in v1.0.0",
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text('• 10 Beautiful Memorial & Remembrance Templates\n'
                '• Instant WhatsApp & Social Media Export\n'
                '• Custom Photo Cropping & Cherished Stickers\n'
                '• Full Typography & Color Customization'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Awesome!',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  void _showHelpSupportSheet(BuildContext context) {
    final faqs = [
      {
        'q': 'How do I add a photo to a post?',
        'a': 'Open any template in the Canvas Editor, tap "Add Image" at the bottom, and pick a cherished photo from your gallery.',
      },
      {
        'q': 'How do I share to WhatsApp?',
        'a': 'After editing your design, tap the Share icon in the top right corner to export directly to WhatsApp or email.',
      },
      {
        'q': 'Are my photos stored securely?',
        'a': 'Yes! All photo editing and text customization are rendered locally on your device.',
      },
    ];

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Help & Support FAQ',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textDark,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 16),
              ...faqs.map((faq) {
                return ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    faq['q']!,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textDark,
                    ),
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        faq['a']!,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.textGray,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ],
          ),
        );
      },
    );
  }

  static const List<Map<String, dynamic>> _canvasColors = [
    {'name': 'Pure White', 'hex': '#FFFFFF', 'color': Color(0xFFFFFFFF)},
    {'name': 'Off-White', 'hex': '#FAF9F6', 'color': Color(0xFFFAF9F6)},
    {'name': 'Soft Ivory', 'hex': '#FFFDD0', 'color': Color(0xFFFFFDD0)},
    {'name': 'Warm Marble', 'hex': '#F9F6F0', 'color': Color(0xFFF9F6F0)},
    {'name': 'Soft Peach', 'hex': '#FDF2ED', 'color': Color(0xFFFDF2ED)},
    {'name': 'Dove Grey', 'hex': '#F1F5F9', 'color': Color(0xFFF1F5F9)},
    {'name': 'Slate Pearl', 'hex': '#E2E8F0', 'color': Color(0xFFE2E8F0)},
    {'name': 'Charcoal Dark', 'hex': '#1B2430', 'color': Color(0xFF1B2430)},
    {'name': 'Midnight Black', 'hex': '#000000', 'color': Color(0xFF000000)},
  ];

  String _getCanvasBgColorName(String hex) {
    for (final c in _canvasColors) {
      if ((c['hex'] as String).toLowerCase() == hex.toLowerCase()) {
        return c['name'] as String;
      }
    }
    return 'Custom ($hex)';
  }

  void _showDefaultCanvasBgColorSheet(BuildContext context, UserSettingsService settings) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Default Canvas Background',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textDark,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Choose the default background color when starting from scratch.',
                style: TextStyle(fontSize: 13, color: AppTheme.textGray),
              ),
              const SizedBox(height: 16),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _canvasColors.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, idx) {
                    final item = _canvasColors[idx];
                    final hex = item['hex'] as String;
                    final name = item['name'] as String;
                    final color = item['color'] as Color;
                    final isSelected = settings.defaultCanvasBgColor.toLowerCase() == hex.toLowerCase();

                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      leading: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFCBD5E1), width: 1.5),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.08),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                      ),
                      title: Text(
                        name,
                        style: TextStyle(
                          fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                          color: AppTheme.textDark,
                          fontSize: 14.5,
                        ),
                      ),
                      trailing: isSelected
                          ? const Icon(Icons.check_circle_rounded, color: AppTheme.textDark, size: 22)
                          : null,
                      onTap: () {
                        settings.setDefaultCanvasBgColor(hex);
                        Navigator.pop(sheetCtx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showExportQualitySheet(BuildContext context, UserSettingsService settings) {
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Export Image Quality',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textDark,
                  fontFamily: 'Inter',
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Choose the resolution used when exporting tributes.',
                style: TextStyle(fontSize: 13, color: AppTheme.textGray),
              ),
              const SizedBox(height: 16),
              RadioListTile<String>(
                value: '2160p',
                groupValue: settings.exportQuality,
                activeColor: AppTheme.textDark,
                title: const Text('Ultra HD (2160p)', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Best print & social media clarity'),
                onChanged: (val) {
                  if (val != null) settings.setExportQuality(val);
                  Navigator.pop(sheetCtx);
                },
              ),
              RadioListTile<String>(
                value: '1080p',
                groupValue: settings.exportQuality,
                activeColor: AppTheme.textDark,
                title: const Text('Standard HD (1080p)', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Faster export & smaller file size'),
                onChanged: (val) {
                  if (val != null) settings.setExportQuality(val);
                  Navigator.pop(sheetCtx);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
