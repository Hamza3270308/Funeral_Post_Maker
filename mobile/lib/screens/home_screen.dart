import 'package:flutter/material.dart';
import '../models/template.dart';
import '../services/api_service.dart';
import '../theme/theme.dart';
import 'editor_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import '../services/user_settings_service.dart';
import '../services/auth_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../widgets/template_card_preview.dart';


class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<List<Template>> _templatesFuture;
  String _searchQuery = '';
  final TextEditingController _homeSearchController = TextEditingController();
  final TextEditingController _browseSearchController = TextEditingController();
  final ValueNotifier<int> _tabRebuildNotifier = ValueNotifier<int>(0);

  int _activeTabIndex = 0;
  int _highlightedNavIndex = 0;
  final List<int> _tabHistory = [0];
  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  @override
  void dispose() {
    _homeSearchController.dispose();
    _browseSearchController.dispose();
    _tabRebuildNotifier.dispose();
    super.dispose();
  }

  void _updateSearchQuery(String value, {required bool fromHome}) {
    _searchQuery = value;
    if (fromHome && _browseSearchController.text != value) {
      _browseSearchController.text = value;
    } else if (!fromHome && _homeSearchController.text != value) {
      _homeSearchController.text = value;
    }
    _tabRebuildNotifier.value++;
  }

  void _clearSearch() {
    _searchQuery = '';
    _homeSearchController.clear();
    _browseSearchController.clear();
    _tabRebuildNotifier.value++;
  }

  void _onReturnToRoot() {
    if (mounted) {
      setState(() {
        _highlightedNavIndex = _activeTabIndex;
      });
      _loadTemplates();
    }
  }

  Widget _buildTabNavigator(int index, WidgetBuilder childBuilder) {
    return Navigator(
      key: _navigatorKeys[index],
      observers: [NestedNavigatorObserver(_onReturnToRoot)],
      onGenerateRoute: (routeSettings) {
        return MaterialPageRoute(
          builder: (context) => childBuilder(context),
        );
      },
    );
  }

  void _onCreateTapped() {
    setState(() {
      _activeTabIndex = 0; // Always anchor to Home tab
      _highlightedNavIndex = 2; // Highlight Create icon while editor is open
    });
    final scratchTemplate = Template(
      id: 'new',
      title: 'New Design',
      status: 'draft',
      thumbnailUrl: '',
      width: 1080,
      height: 1920,
      background: Background(type: 'color', value: UserSettingsService.instance.defaultCanvasBgColor),
      imageLayers: [],
      textLayers: [],
      shapeLayers: [],
    );
    _navigatorKeys[0].currentState?.push(
      MaterialPageRoute(
        builder: (_) => EditorScreen(
          template: scratchTemplate,
        ),
      ),
    ).then((_) {
      if (mounted) {
        setState(() {
          _tabHistory
            ..clear()
            ..add(0);
          _activeTabIndex = 0;
          _highlightedNavIndex = 0; // Always return to Home tab
        });
        _loadTemplates();
      }
    });
  }

  Widget _buildNavItem(int index, IconData icon, String label) {
    final isSelected = _highlightedNavIndex == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          final currentNav = _navigatorKeys[_activeTabIndex].currentState;
          if (_highlightedNavIndex == 2 && currentNav != null && currentNav.canPop()) {
            final didPop = await currentNav.maybePop();
            if (!didPop) return;
          }
          if (index == 2) {
            _onCreateTapped();
          } else {
            _navigatorKeys[index].currentState?.popUntil((route) => route.isFirst);
            setState(() {
              if (_tabHistory.isEmpty || _tabHistory.last != index) {
                _tabHistory.add(index);
                if (_tabHistory.length > 15) {
                  _tabHistory.removeRange(1, _tabHistory.length - 14);
                }
              }
              _highlightedNavIndex = index;
              _activeTabIndex = index;
            });
          }
        },
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: isSelected ? AppTheme.darkBackground : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 26,
              color: isSelected ? AppTheme.accentNeon : AppTheme.textGray,
            ),
          ),
        ),
      ),
    );
  }


  @override
  void initState() {
    super.initState();
    _loadTemplates();
  }

  void _loadTemplates() {
    setState(() {
      _templatesFuture = ApiService.fetchTemplates();
    });
    _tabRebuildNotifier.value++;
  }

  Color _parseHexColor(String hexString) {
    try {
      final buffer = StringBuffer();
      if (hexString.length == 6 || hexString.length == 7) buffer.write('ff');
      buffer.write(hexString.replaceFirst('#', ''));
      return Color(int.parse(buffer.toString(), radix: 16));
    } catch (e) {
      return Colors.white;
    }
  }

  String _resolveImageUrl(String url) {
    // Use ApiService to resolve the image URL dynamically
    return ApiService.resolveImageUrl(url);
  }

  List<Template> _filterTemplates(List<Template> templates) {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return templates;
    return templates.where((template) {
      return template.title.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final currentNavigator = _navigatorKeys[_activeTabIndex].currentState;
    final canExitApp = _tabHistory.length <= 1 &&
        _activeTabIndex == 0 &&
        !(currentNavigator?.canPop() ?? false);

    return PopScope(
      canPop: canExitApp,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        final nav = _navigatorKeys[_activeTabIndex].currentState;
        if (nav != null && nav.canPop()) {
          await nav.maybePop();
        } else if (_tabHistory.length > 1) {
          setState(() {
            _tabHistory.removeLast();
            _activeTabIndex = _tabHistory.last;
            _highlightedNavIndex = _activeTabIndex;
          });
        } else if (_activeTabIndex != 0) {
          setState(() {
            _tabHistory
              ..clear()
              ..add(0);
            _activeTabIndex = 0;
            _highlightedNavIndex = 0;
          });
        }
      },
      child: Scaffold(
        backgroundColor: AppTheme.lightBackground,
        // AppBar removed. Each tab now handles its own header to allow the Editor to hide it naturally.
        body: Stack(
          children: [
            SafeArea(
              bottom: false,
              child: IndexedStack(
                index: _activeTabIndex,
                children: [
                  _buildTabNavigator(0, (_) => _buildHomeTab()),
                  _buildTabNavigator(1, (_) => _buildBrowseTab()), // Replaced Favorites with Browse
                  _buildTabNavigator(2, (_) => Container()), // Create button
                  _buildTabNavigator(3, (_) => const ProfileScreen()),
                  _buildTabNavigator(4, (_) => const SettingsScreen()),
                ],
              ),
            ),
            
            // Floating Bottom Navigation Bar (Hidden when Editor is open)
            if (_highlightedNavIndex != 2)
              Positioned(
                bottom: 24,
                left: 12,
                right: 12,
                child: Container(
                  height: 70,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(100),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.08),
                        blurRadius: 30,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildNavItem(0, Icons.home_rounded, 'Home'),
                      _buildNavItem(1, Icons.search_rounded, 'Browse'),
                      _buildNavItem(2, Icons.add_circle_outline_rounded, 'Create'),
                      _buildNavItem(3, Icons.person_outline_rounded, 'Profile'),
                      _buildNavItem(4, Icons.settings_outlined, 'Settings'),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
      decoration: BoxDecoration(
        color: AppTheme.accentNeon.withOpacity(0.32),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Create a\nBeautiful Tribute',
                  style: TextStyle(
                    fontSize: 25,
                    height: 1.18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.textDark,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 14),
                ElevatedButton.icon(
                  onPressed: _onCreateTapped,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text(
                    'Start from Scratch',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.textDark,
                    foregroundColor: AppTheme.accentNeon,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(100),
                    ),
                    elevation: 0,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withOpacity(0.45),
              border: Border.all(
                color: AppTheme.textDark.withOpacity(0.08),
                width: 1.5,
              ),
            ),
            child: Center(
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.textDark.withOpacity(0.08),
                ),
                child: const Icon(
                  Icons.local_florist_rounded,
                  size: 32,
                  color: AppTheme.textDark,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar({required bool isHome}) {
    final controller = isHome ? _homeSearchController : _browseSearchController;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 15,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ValueListenableBuilder<int>(
          valueListenable: _tabRebuildNotifier,
          builder: (context, _, __) {
            return TextField(
              controller: controller,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                filled: false,
                hintText: 'Search Memorial Templates...',
                hintStyle: const TextStyle(color: AppTheme.textGray, fontSize: 14),
                prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.textGray),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear_rounded, color: AppTheme.textGray),
                        onPressed: _clearSearch,
                      )
                    : null,
              ),
              onChanged: (value) => _updateSearchQuery(value, fromHome: isHome),
            );
          },
        ),
      ),
    );
  }

  Widget _buildHorizontalCarousel(String title, List<Template> templates) {
    if (templates.isEmpty) return const SizedBox.shrink();

    final screenWidth = MediaQuery.of(context).size.width;
    final cardWidth = (screenWidth - 46) / 2;
    final carouselHeight = (cardWidth / 0.66) + 12;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textDark,
                  letterSpacing: -0.4,
                ),
              ),
              TextButton(
                onPressed: () {
                  _navigatorKeys[1].currentState?.popUntil((route) => route.isFirst);
                  setState(() {
                    _activeTabIndex = 1;
                    _highlightedNavIndex = 1;
                  });
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'View All',
                  style: TextStyle(
                    color: AppTheme.textDark,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: carouselHeight,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            itemCount: templates.length,
            itemBuilder: (context, index) {
              final template = templates[index];
              return _buildTemplateCard(template, width: cardWidth);
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTemplateCard(Template template, {double? width, EdgeInsetsGeometry? margin}) {
    return Container(
      key: ValueKey('${template.id}_${template.title}'),
      width: width,
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.07),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () {
              ApiService.trackTemplateAction(template.id, 'view');
              final tabIndex = _activeTabIndex;
              final editorTemplate = Template.fromJson(template.toJson());
              setState(() {
                _highlightedNavIndex = 2; // Highlight Create (+) icon while editor is open
              });
              _navigatorKeys[tabIndex].currentState?.push(
                MaterialPageRoute(
                  builder: (_) => EditorScreen(
                    template: editorTemplate,
                  ),
                ),
              ).then((_) {
                if (mounted) {
                  setState(() {
                    if (_activeTabIndex == tabIndex) {
                      _highlightedNavIndex = _activeTabIndex;
                    }
                  });
                  _loadTemplates();
                }
              });
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 100% Full-bleed template preview
                Positioned.fill(
                  child: TemplateCardPreview(template: template),
                ),
                // Favorite button at top-right
                Positioned(
                  top: 6,
                  right: 6,
                  child: GestureDetector(
                    onTap: () {
                      UserSettingsService.instance.toggleFavorite(template.id);
                    },
                    child: ListenableBuilder(
                      listenable: UserSettingsService.instance,
                      builder: (context, _) {
                        final isFavorite = UserSettingsService.instance.favoriteTemplateIds.contains(template.id);
                        return Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.22),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                            color: isFavorite ? Colors.redAccent : Colors.white,
                            size: 18,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                // Template name overlaid directly at the bottom (no white box)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 22, 10, 8),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withOpacity(0.65),
                        ],
                      ),
                    ),
                    child: Text(
                      template.title,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        shadows: [
                          Shadow(
                            color: Colors.black54,
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHomeTab() {
    return RefreshIndicator(
      onRefresh: () async {
        _loadTemplates();
      },
      color: AppTheme.accentNeon,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 120),
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: AnimatedBuilder(
                animation: UserSettingsService.instance,
                builder: (context, _) {
                  return StreamBuilder<User?>(
                    stream: AuthService.instance.authStateChanges,
                    builder: (context, snapshot) {
                      final user = AuthService.instance.currentUser;
                      final customName = UserSettingsService.instance.name.trim();
                      final hasCustomName = customName.isNotEmpty && customName != 'Alex Johnson';
                      final effectiveFullName = hasCustomName
                          ? customName
                          : (user?.displayName != null && user!.displayName!.trim().isNotEmpty
                              ? user.displayName!.trim()
                              : '');
                      final firstName = effectiveFullName.isNotEmpty ? effectiveFullName.split(' ').first : null;
                      final isSignedIn = user != null;
                      final greeting = (firstName != null && firstName.isNotEmpty)
                          ? 'Hello, $firstName'
                          : 'Hello, Guest';

                      return Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              greeting,
                              style: const TextStyle(
                                fontSize: 24,
                                letterSpacing: -0.5,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textDark,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 12),
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _activeTabIndex = 3;
                                _highlightedNavIndex = 3;
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.06),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: CircleAvatar(
                                radius: 19,
                                backgroundColor: AppTheme.darkBackground,
                                backgroundImage: (user?.photoURL != null && user!.photoURL!.isNotEmpty)
                                    ? NetworkImage(user.photoURL!)
                                    : null,
                                child: (user?.photoURL == null || user!.photoURL!.isEmpty)
                                    ? Text(
                                        (firstName != null && firstName.isNotEmpty)
                                            ? firstName[0].toUpperCase()
                                            : (isSignedIn ? 'U' : 'GU'),
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.accentNeon,
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
          _buildHeroBanner(),
          _buildSearchBar(isHome: true),
          ValueListenableBuilder<int>(
            valueListenable: _tabRebuildNotifier,
            builder: (context, _, __) {
              return FutureBuilder<List<Template>>(
                future: _templatesFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator(color: AppTheme.accentNeon)),
                    );
                  } else if (snapshot.hasError) {
                    return Padding(
                      padding: const EdgeInsets.all(32.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.cloud_off_rounded,
                            size: 64,
                            color: AppTheme.textGray,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Cannot Connect to Server',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textDark,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Unable to reach the server. Please check your internet connection and tap Retry.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppTheme.textGray,
                            ),
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton(
                            onPressed: _loadTemplates,
                            child: const Text('Retry Connection'),
                          ),
                        ],
                      ),
                    );
                  } else if (!snapshot.hasData || snapshot.data!.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(
                        child: Text(
                          'No templates found on backend admin.',
                          style: TextStyle(color: AppTheme.textGray),
                        ),
                      ),
                    );
                  }

                  final filteredList = _filterTemplates(snapshot.data!);

                  if (filteredList.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(
                        child: Text(
                          'No matching templates found.',
                          style: TextStyle(color: AppTheme.textGray),
                        ),
                      ),
                    );
                  }

                  if (_searchQuery.trim().isNotEmpty) {
                    return _buildHorizontalCarousel(
                      'Search Results (${filteredList.length})',
                      filteredList,
                    );
                  }

                  final latest = List<Template>.from(filteredList)
                    ..sort((a, b) {
                      final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
                      final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
                      return bDate.compareTo(aDate);
                    });
                  final popular = List<Template>.from(filteredList)
                    ..sort((a, b) => b.popularityScore.compareTo(a.popularityScore));
                  final trending = List<Template>.from(filteredList)
                    ..sort((a, b) => b.trendingScore.compareTo(a.trendingScore));

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHorizontalCarousel('Trending Designs', trending),
                      _buildHorizontalCarousel('Popular Designs', popular),
                      _buildHorizontalCarousel('Latest Designs', latest),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
  Widget _buildBrowseTab() {
    return Column(
      children: [
        const SizedBox(height: 12),
        _buildSearchBar(isHome: false),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async {
              _loadTemplates();
            },
            color: AppTheme.accentNeon,
            child: ValueListenableBuilder<int>(
              valueListenable: _tabRebuildNotifier,
              builder: (context, _, __) {
                return FutureBuilder<List<Template>>(
                  future: _templatesFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator(color: AppTheme.accentNeon));
                    } else if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
                      return ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          SizedBox(height: MediaQuery.of(context).size.height * 0.2),
                          const Center(
                            child: Text(
                              'No templates found.',
                              style: TextStyle(color: AppTheme.textGray),
                            ),
                          ),
                        ],
                      );
                    }

                    final filteredList = _filterTemplates(snapshot.data!);

                    if (filteredList.isEmpty) {
                      return ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          SizedBox(height: MediaQuery.of(context).size.height * 0.2),
                          const Center(
                            child: Text(
                              'No matching templates found.',
                              style: TextStyle(color: AppTheme.textGray),
                            ),
                          ),
                        ],
                      );
                    }

                    return GridView.builder(
                      padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 120),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        childAspectRatio: 0.66,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemCount: filteredList.length,
                      itemBuilder: (context, index) {
                        final template = filteredList[index];
                        return _buildTemplateCard(template, margin: EdgeInsets.zero);
                      },
                    );
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class NestedNavigatorObserver extends NavigatorObserver {
  final VoidCallback onReturnToRoot;

  NestedNavigatorObserver(this.onReturnToRoot);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute != null && previousRoute.isFirst) {
      onReturnToRoot();
    }
  }
}
