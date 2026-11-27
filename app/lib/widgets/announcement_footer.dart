import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Footer gelap (`#243044`) dengan label PENGUMUMAN dan teks berjalan.
class AnnouncementFooter extends StatefulWidget {
  final String text;

  const AnnouncementFooter({
    super.key,
    required this.text,
  });

  @override
  State<AnnouncementFooter> createState() => _AnnouncementFooterState();
}

class _AnnouncementFooterState extends State<AnnouncementFooter> {
  final ScrollController _scrollController = ScrollController();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 40), (_) => _tick());
  }

  void _tick() {
    if (!mounted || !_scrollController.hasClients) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) == true) return;

    final max = _scrollController.position.maxScrollExtent;
    if (max <= 0) return;

    final next = _scrollController.offset + 1.1;
    if (next >= max) {
      _scrollController.jumpTo(0);
    } else {
      _scrollController.jumpTo(next);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = widget.text.trim().isEmpty
        ? 'Selamat datang. Harap perhatikan panggilan antrean menuju loket pelayanan.'
        : widget.text.trim();

    return Container(
      width: double.infinity,
      color: AppColors.navy,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: Row(
        children: [
          const Icon(
            Icons.campaign_outlined,
            color: Colors.white,
            size: 18,
          ),
          const SizedBox(width: 8),
          const Text(
            'PENGUMUMAN :',
            style: TextStyle(
              fontFamily: AppTextStyles.sansFont,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: Colors.white,
            ),
          ),
          Container(
            height: 18,
            width: 1,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: Colors.white24,
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Padding(
                padding: const EdgeInsets.only(right: 48),
                child: Text(
                  '$content     •     $content',
                  maxLines: 1,
                  style: const TextStyle(
                    fontFamily: AppTextStyles.sansFont,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: Colors.white,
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
