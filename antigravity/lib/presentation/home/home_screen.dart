import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/layout/breakpoints.dart';
import '../../core/layout/content_frame.dart';
import '../../core/theme/app_theme.dart';
import '../common/widgets/app_drawer.dart';
import '../community/community_page.dart';
import '../map/map_screen.dart';
import '../settings/settings_screen.dart';
import '../stakeholders/citizens_dashboard_view.dart';
import '../stakeholders/farmers_dashboard_view.dart';
import '../stakeholders/policymakers_dashboard_view.dart';
import '../stakeholders/researchers_dashboard_view.dart';
import '../stakeholders/stakeholder_models.dart';
import 'tabs/dashboard_tab.dart';
import 'tabs/profile_tab.dart';
import 'widgets/live_data_section.dart';

enum _HomeDestination {
  dashboard,
  map,
  liveData,
  community,
  profile,
  farmers,
  policymakers,
  researchers,
  citizens,
  settings,
}

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  _HomeDestination _selected = _HomeDestination.dashboard;
  bool _stakeholdersExpanded = true;

  static const List<_HomeDestination> _mobileDestinations = [
    _HomeDestination.dashboard,
    _HomeDestination.map,
    _HomeDestination.liveData,
    _HomeDestination.community,
    _HomeDestination.profile,
  ];

  static const List<_HomeDestination> _webDestinations = [
    _HomeDestination.dashboard,
    _HomeDestination.map,
    _HomeDestination.liveData,
    _HomeDestination.farmers,
    _HomeDestination.policymakers,
    _HomeDestination.researchers,
    _HomeDestination.citizens,
    _HomeDestination.settings,
  ];

  void _selectDestination(_HomeDestination dest) {
    setState(() {
      _selected = dest;
    });
  }

  String _titleFor(_HomeDestination dest) => switch (dest) {
        _HomeDestination.dashboard => 'AquaViz',
        _HomeDestination.map => 'Map',
        _HomeDestination.liveData => 'Live Data',
        _HomeDestination.community => 'Community',
        _HomeDestination.profile => 'Profile',
        _HomeDestination.farmers => 'Farmers',
        _HomeDestination.policymakers => 'Policymakers',
        _HomeDestination.researchers => 'Researchers',
        _HomeDestination.citizens => 'Citizens',
        _HomeDestination.settings => 'Settings',
      };

  Widget _buildBody(_HomeDestination dest, {required bool useSidebar}) {
    const Widget mapShortcutTarget = MapScreen(showAppBar: false);
    switch (dest) {
      case _HomeDestination.dashboard:
        return DashboardTab(
          onOpenLiveData: () => _selectDestination(_HomeDestination.liveData),
          onOpenMap: () => _selectDestination(_HomeDestination.map),
        );
      case _HomeDestination.map:
        return mapShortcutTarget;
      case _HomeDestination.liveData:
        return const SingleChildScrollView(
          child: ContentFrame.wide(
            verticalPadding: AppTheme.spacingM,
            child: LiveDataSection(),
          ),
        );
      case _HomeDestination.community:
        return CommunityPage(
          onSelectRole: (role) {
            if (useSidebar) {
              _selectDestination(switch (role) {
                StakeholderRole.farmers => _HomeDestination.farmers,
                StakeholderRole.policymakers => _HomeDestination.policymakers,
                StakeholderRole.researchers => _HomeDestination.researchers,
                StakeholderRole.citizens => _HomeDestination.citizens,
              });
            } else {
              context.push(role.routePath);
            }
          },
          onOpenMap: () => _selectDestination(_HomeDestination.map),
        );
      case _HomeDestination.profile:
        return const ProfileTab();
      case _HomeDestination.farmers:
        return const FarmersDashboardView();
      case _HomeDestination.policymakers:
        return const PolicymakersDashboardView();
      case _HomeDestination.researchers:
        return const ResearchersDashboardView();
      case _HomeDestination.citizens:
        return const CitizensDashboardView();
      case _HomeDestination.settings:
        return const SettingsScreen(showAppBar: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return BreakpointBuilder(
      builder: (context, sizeClass) {
        final useSidebar = sizeClass.isMediumOrLarger;

        final _HomeDestination activeDest;
        if (useSidebar) {
          activeDest = _webDestinations.contains(_selected)
              ? _selected
              : (_selected == _HomeDestination.community
                  ? _HomeDestination.farmers
                  : _HomeDestination.dashboard);
        } else {
          activeDest = _mobileDestinations.contains(_selected)
              ? _selected
              : switch (_selected) {
                  _HomeDestination.farmers ||
                  _HomeDestination.policymakers ||
                  _HomeDestination.researchers ||
                  _HomeDestination.citizens =>
                    _HomeDestination.community,
                  _HomeDestination.settings => _HomeDestination.profile,
                  _ => _HomeDestination.dashboard,
                };
        }

        final content = AnimatedSwitcher(
          duration: AppTheme.animationNormal,
          child: KeyedSubtree(
            key: ValueKey(activeDest),
            child: _buildBody(activeDest, useSidebar: useSidebar),
          ),
        );

        final mobileIndex = _mobileDestinations.indexOf(activeDest);

        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
            title: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.water_drop,
                  color: theme.colorScheme.primary,
                  size: 24,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    useSidebar ? 'AquaViz' : _titleFor(activeDest),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            flexibleSpace: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    theme.colorScheme.primary.withValues(alpha: 0.08),
                    theme.colorScheme.secondary.withValues(alpha: 0.08),
                  ],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.notifications_outlined),
                tooltip: 'Notifications',
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Notifications coming soon')),
                  );
                },
              ),
            ],
          ),
          drawer: useSidebar ? null : const AppDrawer(),
          body: useSidebar
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _WebSidebar(
                      selected: activeDest,
                      stakeholdersExpanded: _stakeholdersExpanded,
                      onToggleStakeholders: () {
                        setState(() {
                          _stakeholdersExpanded = !_stakeholdersExpanded;
                        });
                      },
                      onSelect: _selectDestination,
                      width: sizeClass.isExpandedOrLarger ? 228 : 204,
                    ),
                    const VerticalDivider(thickness: 1, width: 1),
                    Expanded(child: content),
                  ],
                )
              : content,
          bottomNavigationBar: useSidebar
              ? null
              : Container(
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: 10,
                        offset: const Offset(0, -2),
                      ),
                    ],
                  ),
                  child: BottomNavigationBar(
                    currentIndex: mobileIndex < 0 ? 0 : mobileIndex,
                    onTap: (index) {
                      _selectDestination(_mobileDestinations[index]);
                    },
                    type: BottomNavigationBarType.fixed,
                    selectedLabelStyle: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    unselectedLabelStyle: theme.textTheme.labelMedium,
                    items: const [
                      BottomNavigationBarItem(
                        icon: Icon(Icons.dashboard_outlined),
                        activeIcon: Icon(Icons.dashboard),
                        label: 'Dashboard',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.map_outlined),
                        activeIcon: Icon(Icons.map),
                        label: 'Map',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.insights_outlined),
                        activeIcon: Icon(Icons.insights),
                        label: 'Live Data',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.people_outline),
                        activeIcon: Icon(Icons.people),
                        label: 'Community',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.person_outline),
                        activeIcon: Icon(Icons.person),
                        label: 'Profile',
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}

class _WebSidebar extends StatelessWidget {
  const _WebSidebar({
    required this.selected,
    required this.stakeholdersExpanded,
    required this.onToggleStakeholders,
    required this.onSelect,
    required this.width,
  });

  final _HomeDestination selected;
  final bool stakeholdersExpanded;
  final VoidCallback onToggleStakeholders;
  final ValueChanged<_HomeDestination> onSelect;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sidebarColor = Color.alphaBlend(
      theme.colorScheme.primary.withValues(alpha: 0.08),
      theme.colorScheme.surface,
    );

    return Container(
      key: const Key('web_sidebar'),
      width: width,
      decoration: BoxDecoration(
        color: sidebarColor,
        border: const Border(
          top: BorderSide(color: Colors.white, width: 1),
        ),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SidebarNavItem(
              icon: Icons.grid_view_outlined,
              selectedIcon: Icons.grid_view,
              label: 'Dashboard',
              selected: selected == _HomeDestination.dashboard,
              onTap: () => onSelect(_HomeDestination.dashboard),
            ),
            _SidebarNavItem(
              icon: Icons.map_outlined,
              selectedIcon: Icons.map,
              label: 'Map',
              selected: selected == _HomeDestination.map,
              onTap: () => onSelect(_HomeDestination.map),
            ),
            _SidebarNavItem(
              icon: Icons.trending_up,
              selectedIcon: Icons.trending_up,
              label: 'Live Data',
              selected: selected == _HomeDestination.liveData,
              onTap: () => onSelect(_HomeDestination.liveData),
            ),
            const Divider(height: 24),
            InkWell(
              onTap: onToggleStakeholders,
              borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Stakeholder Views',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Icon(
                      stakeholdersExpanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
            if (stakeholdersExpanded) ...[
              const SizedBox(height: 4),
              _SidebarNavItem(
                icon: Icons.agriculture_outlined,
                selectedIcon: Icons.agriculture,
                label: 'Farmers',
                selected: selected == _HomeDestination.farmers,
                onTap: () => onSelect(_HomeDestination.farmers),
                indented: true,
              ),
              _SidebarNavItem(
                icon: Icons.account_balance_outlined,
                selectedIcon: Icons.account_balance,
                label: 'Policymakers',
                selected: selected == _HomeDestination.policymakers,
                onTap: () => onSelect(_HomeDestination.policymakers),
                indented: true,
              ),
              _SidebarNavItem(
                icon: Icons.science_outlined,
                selectedIcon: Icons.science,
                label: 'Researchers',
                selected: selected == _HomeDestination.researchers,
                onTap: () => onSelect(_HomeDestination.researchers),
                indented: true,
              ),
              _SidebarNavItem(
                icon: Icons.people_outline,
                selectedIcon: Icons.people,
                label: 'Citizens',
                selected: selected == _HomeDestination.citizens,
                onTap: () => onSelect(_HomeDestination.citizens),
                indented: true,
              ),
            ],
            const Divider(height: 24),
            _SidebarNavItem(
              icon: Icons.settings_outlined,
              selectedIcon: Icons.settings,
              label: 'Settings',
              selected: selected == _HomeDestination.settings,
              onTap: () => onSelect(_HomeDestination.settings),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarNavItem extends StatelessWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.indented = false,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool indented;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Padding(
      padding: EdgeInsets.only(
        left: indented ? 8 : 0,
        bottom: 4,
      ),
      child: Material(
        color: selected ? primary : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(
                  selected ? selectedIcon : icon,
                  size: 20,
                  color: selected
                      ? Colors.white
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected
                          ? Colors.white
                          : theme.colorScheme.onSurface,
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
}
