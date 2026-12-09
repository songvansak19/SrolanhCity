import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n.dart';
import '../../../core/theme.dart';

class MapPinActionCard extends StatelessWidget {
  const MapPinActionCard({
    super.key,
    required this.pin,
    required this.label,
    required this.accuracyMeters,
    required this.tr,
    required this.onDismiss,
    required this.onReportAtPin,
  });

  final LatLng pin;
  final String? label;
  final double? accuracyMeters;
  final Bilingual tr;
  final VoidCallback onDismiss;
  final VoidCallback onReportAtPin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppColors.cardShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.location_on, size: 16, color: AppColors.teal),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label ??
                      '${pin.latitude.toStringAsFixed(4)}, ${pin.longitude.toStringAsFixed(4)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
              if (accuracyMeters != null)
                Text(
                  '±${accuracyMeters!.round()}m',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.teal,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              IconButton(
                tooltip: tr.primary('បិទម្ជុល', 'Dismiss pin'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 17),
                onPressed: onDismiss,
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onReportAtPin,
              icon: const Icon(Icons.add_location_alt_outlined, size: 18),
              label: Text(
                tr.primary('រាយការណ៍នៅចំណុចនេះ', 'Report at Pinned Spot'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
