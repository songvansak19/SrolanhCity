import 'package:material_ui/material_ui.dart';

import '../../../core/l10n.dart';
import '../../../core/theme.dart';

class MapZoomLocateControls extends StatelessWidget {
  const MapZoomLocateControls({
    super.key,
    required this.tr,
    required this.isLocating,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onLocateMe,
  });

  final Bilingual tr;
  final bool isLocating;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onLocateMe;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton.small(
          heroTag: 'map-zoom-in',
          tooltip: tr.primary('ពង្រីកផែនទី', 'Zoom in'),
          backgroundColor: Colors.white,
          foregroundColor: AppColors.ink,
          onPressed: onZoomIn,
          child: const Icon(Icons.add),
        ),
        const SizedBox(height: 8),
        FloatingActionButton.small(
          heroTag: 'map-zoom-out',
          tooltip: tr.primary('បង្រួមផែនទី', 'Zoom out'),
          backgroundColor: Colors.white,
          foregroundColor: AppColors.ink,
          onPressed: onZoomOut,
          child: const Icon(Icons.remove),
        ),
        const SizedBox(height: 8),
        FloatingActionButton.small(
          heroTag: 'map-locate',
          tooltip: tr.primary('ទីតាំងរបស់ខ្ញុំ', 'My location'),
          backgroundColor: AppColors.teal,
          foregroundColor: Colors.white,
          onPressed: isLocating ? null : onLocateMe,
          child: isLocating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.my_location),
        ),
      ],
    );
  }
}
