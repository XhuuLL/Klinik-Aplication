import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared/shared.dart';

import '../providers/queue_provider.dart';
import '../theme/app_theme.dart';
import 'state_feedback.dart';

/// Gerbang autentikasi PIN bersama untuk halaman Panel Petugas & Riwayat.
class PinGateCard extends ConsumerStatefulWidget {
  final String title;
  final String subtitle;
  final ClientRole targetRole;

  const PinGateCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.targetRole,
  });

  @override
  ConsumerState<PinGateCard> createState() => _PinGateCardState();
}

class _PinGateCardState extends ConsumerState<PinGateCard> {
  final TextEditingController _pinController = TextEditingController();
  bool _obscurePin = true;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _submitPin() async {
    final ok = await ref
        .read(queueProvider.notifier)
        .authenticatePin(_pinController.text, role: widget.targetRole);
    if (ok && mounted) {
      _pinController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = ref.watch(queueProvider);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(
                      Icons.lock_outline_rounded,
                      color: AppColors.primary,
                      size: 28,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.clinicTitle,
                ),
                const SizedBox(height: 6),
                Text(
                  widget.subtitle,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body,
                ),
                const SizedBox(height: 20),
                if (appState.lastError != null) ...[
                  ErrorBanner(
                    message: appState.lastError!,
                    onDismiss: () =>
                        ref.read(queueProvider.notifier).clearError(),
                  ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  controller: _pinController,
                  obscureText: _obscurePin,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submitPin(),
                  decoration: InputDecoration(
                    labelText: 'PIN Petugas',
                    hintText: 'Masukkan PIN (default: 1234)',
                    prefixIcon: const Icon(Icons.key_rounded),
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePin = !_obscurePin),
                      icon: Icon(
                        _obscurePin
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton.icon(
                  onPressed: appState.isCommandBusy ? null : _submitPin,
                  icon: appState.isCommandBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.login_rounded),
                  label: const Text('Verifikasi & Buka'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
