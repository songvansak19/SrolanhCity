import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n.dart';
import '../../../core/theme.dart';

class MapSearchField extends StatelessWidget {
  const MapSearchField({
    super.key,
    required this.controller,
    required this.tr,
    required this.query,
    required this.isSearchingPlace,
    required this.onChanged,
    required this.onClear,
    required this.onSubmitted,
    this.showLegendToggle = true,
    this.showLegend = false,
    this.onToggleLegend,
    this.elevation = 3,
  });

  final TextEditingController controller;
  final Bilingual tr;
  final String query;
  final bool isSearchingPlace;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final ValueChanged<String> onSubmitted;
  final bool showLegendToggle;
  final bool showLegend;
  final VoidCallback? onToggleLegend;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    return SearchBar(
      controller: controller,
      backgroundColor: const WidgetStatePropertyAll(Colors.white),
      side: elevation == 0
          ? const WidgetStatePropertyAll(BorderSide(color: AppColors.border))
          : null,
      hintText: tr.primary(
        'ស្វែងរកផ្លូវ ទីតាំង ឬលេខកូដ...',
        'Search street, place, or ID...',
      ),
      leading: isSearchingPlace
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.search),
      trailing: [
        if (query.isNotEmpty)
          IconButton(
            tooltip: tr.primary('សម្អាតការស្វែងរក', 'Clear search'),
            icon: const Icon(Icons.close, size: 18),
            onPressed: onClear,
          ),
        if (showLegendToggle)
          Semantics(
            toggled: showLegend,
            child: IconButton(
              key: const Key('map-legend-toggle'),
              tooltip: tr.primary('កម្រិតអាទិភាព P1–P5', 'Priority legend'),
              icon: Icon(
                showLegend ? Icons.info_rounded : Icons.info_outline_rounded,
                size: 20,
                color: showLegend ? AppColors.teal : AppColors.muted,
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                onToggleLegend?.call();
              },
            ),
          ),
      ],
      elevation: WidgetStatePropertyAll(elevation),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
  }
}
