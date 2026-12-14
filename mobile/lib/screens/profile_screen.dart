import 'package:flutter/material.dart';
import '../services/user_settings_service.dart';
import '../theme/theme.dart';
import 'onboarding_screen.dart';
import 'policy_screen.dart';
import 'saved_designs_screen.dart';
import 'favorites_screen.dart';
import '../services/auth_service.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: UserSettingsService.instance,
      builder: (context, _) {
        final settings = UserSettingsService.instance;
        return StreamBuilder(
          stream: AuthService.instance.authStateChanges,
          builder: (context, authSnapshot) {
            final user = AuthService.instance.currentUser;
            
            final isGuest = settings.isGuest && user == null;
            final customName = settings.name.trim();
            final hasCustomName = customName.isNotEmpty && customName != 'Alex Johnson';
            final displayName = hasCustomName
                ? customName
                : (user?.displayName != null && user!.displayName!.trim().isNotEmpty
                    ? user.displayName!.trim()
                    : (isGuest ? 'Guest User' : 'Guest User'));
            final email = isGuest ? 'Guest accounts cannot save designs' : (user?.email ?? 'Not signed in');
            final photoUrl = user?.photoURL;
            final initials = _getInitials(displayName);

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
              children: [
                SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Profile',
                      style: const TextStyle(fontSize: 24, letterSpacing: -0.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                // Profile Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 20,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      if (photoUrl != null)
                        CircleAvatar(
                          radius: 32,
                          backgroundImage: NetworkImage(photoUrl),
                          backgroundColor: AppTheme.darkBackground,
                        )
                      else
                        Container(
                          width: 64,
                          height: 64,
                          decoration: const BoxDecoration(
                            color: AppTheme.darkBackground,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials,
                            style: const TextStyle(
                              color: AppTheme.accentNeon,
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'Inter',
                            ),
                          ),
                        ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              displayName,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textDark,
                                fontFamily: 'Inter',
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              email,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppTheme.textGray,
                                fontFamily: 'Inter',
                              ),
                            ),
                          ],
                        ),
                      ),
                  IconButton(
                    onPressed: () => _showEditNameDialog(context, displayName),
                    icon: const Icon(Icons.edit_outlined, color: AppTheme.textDark),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            const Text(
              'MY WORK',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.textGray,
                letterSpacing: 1.0,
                fontFamily: 'Inter',
              ),
            ),
            const SizedBox(height: 12),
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
                  _buildOptionItem(
                    context,
                    icon: Icons.design_services_outlined,
                    title: 'My Designs & Projects',
                    subtitle: 'View your editable templates',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SavedDesignsScreen(),
                        ),
                      );
                    },
                  ),
                  _buildDivider(),
                  _buildOptionItem(
                    context,
                    icon: Icons.favorite_border_rounded,
                    title: 'Saved Templates / Favorites',
                    subtitle: 'Your favorite template designs',
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            backgroundColor: AppTheme.lightBackground,
                            appBar: AppBar(title: const Text('Saved Templates / Favorites')),
                            body: const FavoritesScreen(),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            
            if (AuthService.instance.currentUser == null) ...[
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.all(20),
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
                    const Text(
                      'Link Your Google Account',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textDark,
                        fontFamily: 'Inter',
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Sign in to save your memorial tributes and export high-resolution designs.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textGray,
                        fontFamily: 'Inter',
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          final credential = await AuthService.instance.signInWithGoogle();
                          if (credential != null) {
                            await UserSettingsService.instance.setGuest(false);
                            final user = AuthService.instance.currentUser;
                            if (user?.displayName != null && user!.displayName!.isNotEmpty) {
                              await UserSettingsService.instance.setName(user.displayName!);
                            }
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Welcome! Google account linked successfully.'),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            }
                          } else {
                            final errMsg = AuthService.instance.lastErrorMessage;
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(errMsg != null ? 'Sign in error: $errMsg' : 'Sign in cancelled or failed.'),
                                  backgroundColor: Colors.red[800],
                                ),
                              );
                            }
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.textDark,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: const [
                            Icon(Icons.g_mobiledata, size: 28),
                            SizedBox(width: 8),
                            Text(
                              'Sign in with Google',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () async {
                    await AuthService.instance.signOut();
                    await UserSettingsService.instance.setGuest(true);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Signed out.')),
                      );
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.red),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text('Sign Out', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ],
        );
      },
      );
      },
    );
  }

  String _getInitials(String name) {
    final parts = name.trim().split(' ');
    if (parts.length >= 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    if (name.isNotEmpty) {
      return name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
    }
    return 'AJ';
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

  Widget _buildDivider() {
    return Divider(
      height: 1,
      thickness: 1,
      indent: 68,
      color: AppTheme.borderSoft.withOpacity(0.5),
    );
  }

  // --- INTERACTIVE MODALS & SHEETS ---

  void _showEditNameDialog(BuildContext context, String currentName) {
    final controller = TextEditingController(text: currentName);
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final bottomInset = MediaQuery.of(sheetCtx).viewInsets.bottom;
        final safeBottom = MediaQuery.of(sheetCtx).padding.bottom;
        return Padding(
          padding: EdgeInsets.only(
            bottom: bottomInset,
          ),
          child: Container(
            padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + safeBottom),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Edit Profile Name',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textDark,
                    fontFamily: 'Inter',
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'Enter your name',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: AppTheme.textDark,
                        width: 2,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      final trimmed = controller.text.trim();
                      if (trimmed.isNotEmpty) {
                        await UserSettingsService.instance.setName(trimmed);
                        try {
                          await AuthService.instance.currentUser?.updateDisplayName(trimmed);
                        } catch (_) {}
                      }
                      if (sheetCtx.mounted) {
                        Navigator.pop(sheetCtx);
                      }
                    },
                    child: const Text('Save Changes'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
