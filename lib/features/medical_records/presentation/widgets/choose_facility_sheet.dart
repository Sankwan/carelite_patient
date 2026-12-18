import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../core/utils/result.dart';
import '../../domain/facility_option.dart';

/// Where to have a test done. Says what will be
/// shared before the patient picks, and returns their choice.
class ChooseFacilitySheet extends StatefulWidget {
  const ChooseFacilitySheet({required this.load, super.key});

  final Future<Result<List<FacilityOption>>> Function() load;

  static Future<FacilityOption?> show(
    BuildContext context, {
    required Future<Result<List<FacilityOption>>> Function() load,
  }) {
    return showModalBottomSheet<FacilityOption>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppSpacing.radiusXl)),
      ),
      builder: (_) => ChooseFacilitySheet(load: load),
    );
  }

  @override
  State<ChooseFacilitySheet> createState() => _ChooseFacilitySheetState();
}

class _ChooseFacilitySheetState extends State<ChooseFacilitySheet> {
  late Future<Result<List<FacilityOption>>> _options = widget.load();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppSpacing.xl),
          children: [
            const Text('Choose where to have your test', style: AppTextStyles.h2),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'The place you choose will see your name, age, sex, phone number, this test and why it was '
              'ordered. You won’t be charged in the app.',
              style: AppTextStyles.bodyMuted,
            ),
            const SizedBox(height: AppSpacing.lg),
            FutureBuilder<Result<List<FacilityOption>>>(
              future: _options,
              builder: (context, snapshot) {
                final result = snapshot.data;
                if (snapshot.connectionState != ConnectionState.done || result == null) {
                  return const Padding(
                    padding: EdgeInsets.all(AppSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return result.when(
                  ok: (options) => options.isEmpty
                      ? const Text(
                          'No facility on CareLite offers this test right now. Ask your clinician for help.',
                          style: AppTextStyles.body,
                        )
                      : Column(children: [for (final option in options)
                              FacilityOptionTile(
                                option: option,
                                onTap: () => Navigator.of(context).pop(option),
                              ),
                          ]),
                  err: (failure) => Column(
                    children: [
                      Text(failure.message, style: AppTextStyles.body),
                      TextButton(
                        onPressed: () => setState(() => _options = widget.load()),
                        child: const Text('Try again'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class FacilityOptionTile extends StatelessWidget {
  const FacilityOptionTile({required this.option, required this.onTap, super.key});

  final FacilityOption option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final lines = [option.address, option.operatingHours, option.note, option.priceLabel ?? '']
        .where((line) => line.isNotEmpty);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Material(
        color: AppColors.lightGrayBg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppSpacing.radiusMd)),
          onTap: onTap,
          title: Text(option.name, style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600)),
          subtitle: lines.isEmpty ? null : Text(lines.join('\n'), style: AppTextStyles.bodyMuted),
          trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ),
      ),
    );
  }
}
