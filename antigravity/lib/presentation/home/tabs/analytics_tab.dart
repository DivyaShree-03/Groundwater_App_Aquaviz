import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/layout/content_frame.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/datasources/kerala_blocks_data_source.dart';
import '../../../data/models/nwdp_models.dart';
import '../../../data/repositories/nwdp_providers.dart';
import '../../../domain/entities/kerala_block.dart';
import '../../stakeholders/stakeholder_providers.dart';
import '../../stakeholders/widgets/stakeholder_common_widgets.dart';

class AnalyticsTab extends ConsumerStatefulWidget {
  const AnalyticsTab({super.key});

  @override
  ConsumerState<AnalyticsTab> createState() => _AnalyticsTabState();
}

class _AnalyticsTabState extends ConsumerState<AnalyticsTab> {
  // Location State
  String _selectedState = 'Tamil Nadu';
  String? _selectedDistrict = 'Ariyalur';
  String? _selectedBlockCode;
  String? _selectedStationId;

  String? _getWeeklyGraphPath() {
    if (_selectedState == 'Tamil Nadu' && _selectedDistrict == 'Ariyalur') {
      return 'assets/images/graphs/ariyalur_weekly.jpg';
    } else if (_selectedState == 'Tamil Nadu' &&
        _selectedDistrict == 'Madurai') {
      return 'assets/images/graphs/madurai_weekly.jpg';
    }
    return null;
  }

  String? _getMonthlyGraphPath() {
    if (_selectedState == 'Tamil Nadu' && _selectedDistrict == 'Ariyalur') {
      return 'assets/images/graphs/ariyalur_monthly.jpg';
    } else if (_selectedState == 'Tamil Nadu' &&
        _selectedDistrict == 'Madurai') {
      return 'assets/images/graphs/madurai_monthly.jpg';
    }
    return null;
  }

  String? _getSensSlopeGraphPath() {
    if (_selectedState == 'Tamil Nadu' &&
        (_selectedDistrict == 'Ariyalur' || _selectedDistrict == 'Madurai')) {
      return 'assets/images/graphs/ariyalur_sens_slope.jpg';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: ContentFrame.narrow(
        verticalPadding: AppTheme.spacingM,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _locationSelector(),
            const SizedBox(height: 24),
            _graphsSection(),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _locationSelector() {
    final textTheme = Theme.of(context).textTheme;
    final statesAsync = ref.watch(nwdpStatesProvider);
    final blocksAsync = ref.watch(keralaBlocksProvider);
    final blocks = blocksAsync.valueOrNull ?? const <KeralaBlock>[];

    final apiStates =
        StakeholderAnalyticsHelper.statesFromNwdp(statesAsync.valueOrNull);
    final states = <String>{...apiStates, 'Tamil Nadu'}.toList()..sort();
    if (states.remove('Kerala')) {
      states.insert(0, 'Kerala');
    }
    states.removeWhere(StakeholderAnalyticsHelper.isAllStates);
    states.insert(0, StakeholderAnalyticsHelper.allStatesOption);
    final effectiveState =
        states.contains(_selectedState) ? _selectedState : states.first;
    final isKerala = effectiveState.toLowerCase() == 'kerala';

    final stationsMetaAsync =
        ref.watch(nwdpStationsByStateProvider(effectiveState));
    final stationsMeta = stationsMetaAsync.valueOrNull ?? const <NwdpStation>[];
    final districts = StakeholderAnalyticsHelper.districtsFromNwdp(
      state: effectiveState,
      stations: stationsMeta,
      keralaBlocks: blocks,
    );
    final effectiveDistrict =
        _selectedDistrict != null && districts.contains(_selectedDistrict)
            ? _selectedDistrict
            : null;
    final districtBlocks = StakeholderAnalyticsHelper.filterBlocks(
      state: effectiveState,
      district: effectiveDistrict,
      keralaBlocks: blocks,
    );
    final effectiveBlock = isKerala &&
            _selectedBlockCode != null &&
            districtBlocks.any((b) => b.code == _selectedBlockCode)
        ? districtBlocks.firstWhere((b) => b.code == _selectedBlockCode)
        : null;
    final districtStations = StakeholderAnalyticsHelper.stationsForDistrict(
      stationsMeta,
      effectiveDistrict,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Select Location for Graphs',
          style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        StakeholderFilterBar(
          fields: [
            FilterFieldSpec(
              label: 'State',
              value: effectiveState,
              items: states
                  .map((s) => FilterDropdownItem(value: s, label: s))
                  .toList(),
              onChanged: (val) {
                if (val == null || val == _selectedState) return;
                setState(() {
                  _selectedState = val;
                  _selectedDistrict = null;
                  _selectedBlockCode = null;
                  _selectedStationId = null;
                });
              },
            ),
            FilterFieldSpec(
              label: 'District',
              value: effectiveDistrict ?? '',
              hint: 'All Districts',
              items: [
                const FilterDropdownItem(value: '', label: 'All Districts'),
                ...districts.map((d) => FilterDropdownItem(value: d, label: d)),
              ],
              onChanged: (val) {
                setState(() {
                  _selectedDistrict =
                      (val == null || val.isEmpty) ? null : val;
                  _selectedBlockCode = null;
                  _selectedStationId = null;
                });
              },
            ),
            FilterFieldSpec(
              label: 'Block',
              value: effectiveBlock?.code ?? '',
              hint: isKerala ? 'All Blocks' : 'Kerala only',
              items: [
                FilterDropdownItem(
                  value: '',
                  label: isKerala ? 'All Blocks' : 'Kerala blocks only',
                ),
                ...districtBlocks.map(
                  (b) => FilterDropdownItem(
                    value: b.code,
                    label: b.displayName,
                  ),
                ),
              ],
              onChanged: isKerala
                  ? (val) {
                      setState(() {
                        _selectedBlockCode =
                            (val == null || val.isEmpty) ? null : val;
                      });
                    }
                  : (_) {},
            ),
            buildStationFilterField(
              stations: districtStations,
              selectedStationId: _selectedStationId,
              selectedDistrict: effectiveDistrict,
              onChanged: (stationId) {
                setState(() {
                  _selectedStationId = stationId;
                });
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _graphsSection() {
    final textTheme = Theme.of(context).textTheme;
    final weeklyPath = _getWeeklyGraphPath();
    final monthlyPath = _getMonthlyGraphPath();
    final sensPath = _getSensSlopeGraphPath();

    final hasGraphs =
        weeklyPath != null || monthlyPath != null || sensPath != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Groundwater Trend Graphs',
          style: textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        if (!hasGraphs)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.grey.shade100,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              'No graphs available for this region',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: Colors.grey),
            ),
          )
        else
          Column(
            children: [
              if (weeklyPath != null)
                _buildGraphCard(
                  title: '7 Day Trend Analysis',
                  subtitle:
                      'Short-term weekly variations in groundwater levels.',
                  imagePath: weeklyPath,
                ),
              if (monthlyPath != null) ...[
                const SizedBox(height: 16),
                _buildGraphCard(
                  title: 'Monthly Trend Analysis',
                  subtitle: 'Month-wise groundwater levels for multiple years.',
                  imagePath: monthlyPath,
                ),
              ],
              if (sensPath != null) ...[
                const SizedBox(height: 16),
                _buildGraphCard(
                  title: 'Trend Sens Slope Analysis',
                  subtitle:
                      'Long-term trend detection using Sen\'s Slope method.',
                  imagePath: sensPath,
                ),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildGraphCard({
    required String title,
    required String subtitle,
    required String imagePath,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 7,
            offset: const Offset(2, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          ReadableText(
            child: Text(
              subtitle,
              style: textTheme.bodySmall?.copyWith(color: Colors.grey[600]),
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset(
              imagePath,
              fit: BoxFit.contain,
              width: double.infinity,
              errorBuilder: (context, error, stackTrace) => Container(
                height: 150,
                color: Colors.grey.shade100,
                child: Center(
                  child: Text(
                    'Failed to load graph',
                    style: textTheme.bodyMedium?.copyWith(color: Colors.grey),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
