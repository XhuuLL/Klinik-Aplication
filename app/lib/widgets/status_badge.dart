import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Jenis tampilan badge status antrean.
enum QueueBadgeKind {
  newlyCalled,
  serving,
  skipped,
  waiting,
  done,
  open,
}

/// Pill status antrean dengan warna dan ikon sesuai desain acuan.
class QueueStatusBadge extends StatelessWidget {
  final QueueBadgeKind kind;
  final String? labelOverride;

  const QueueStatusBadge({
    super.key,
    required this.kind,
    this.labelOverride,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon, defaultLabel) = switch (kind) {
      QueueBadgeKind.newlyCalled => (
          AppColors.activeBadgeBg,
          AppColors.primary,
          Icons.notifications_active_outlined,
          'Baru Dipanggil',
        ),
      QueueBadgeKind.serving => (
          AppColors.activeBadgeBg,
          AppColors.activeBadgeText,
          Icons.circle,
          'Sedang Dilayani',
        ),
      QueueBadgeKind.skipped => (
          AppColors.peach,
          AppColors.brown,
          Icons.access_time_rounded,
          'Dilewati / Menunggu',
        ),
      QueueBadgeKind.waiting => (
          AppColors.surfaceTint,
          AppColors.navy,
          Icons.hourglass_bottom_rounded,
          'Menunggu',
        ),
      QueueBadgeKind.done => (
          AppColors.mint.withValues(alpha: 0.45),
          AppColors.mintText,
          Icons.check_circle_outline_rounded,
          'Selesai',
        ),
      QueueBadgeKind.open => (
          AppColors.activeBadgeBg,
          AppColors.activeBadgeText,
          Icons.circle,
          'Buka',
        ),
    };

    final iconSize = icon == Icons.circle ? 7.0 : 13.0;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: iconSize, color: fg),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              labelOverride ?? defaultLabel,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTextStyles.sansFont,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
