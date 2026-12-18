import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_spacing.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../core/utils/result.dart';
import '../../domain/facility_option.dart';
import 'choose_facility_sheet.dart';

/// What the patient agreed to.
typedef PharmacyChoice = ({FacilityOption pharmacy, bool wider, bool acceptPartial});

/// Shows the recommended pharmacy and why, with the others that qualify a
/// tap away. Picking one asks for confirmation, because confirming is what
/// shares the prescription with it.
class ChoosePharmacySheet extends StatefulWidget {
  const ChoosePharmacySheet({required this.load, super.key});

  final Future<Result<PharmacyOptions>> Function({bool wider}) load;

  static Future<PharmacyChoice?> show(
    BuildContext context, {
    required Future<Result<PharmacyOptions>> Function({bool wider}) load,
  }) {
    return showModalBottomSheet<PharmacyChoice>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppColors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppSpacing.radiusXl)),
      ),
      builder: (_) => ChoosePharmacySheet(load: load),
    );
  }

  @override
  State<ChoosePharmacySheet> createState() => _ChoosePharmacySheetState();
}

class _ChoosePharmacySheetState extends State<ChoosePharmacySheet> {
  bool _wider = false;
  bool _showOthers = false;
  late Future<Result<PharmacyOptions>> _options = widget.load();

  void _reload({required bool wider}) => setState(() {
        _wider = wider;
        _options = widget.load(wider: wider);
      });

  Future<void> _confirm(FacilityOption pharmacy) async {
    final isPartial = pharmacy.missing.isNotEmpty;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Send to ${pharmacy.name}?'),
        content: Text(
          '${isPartial ? 'They can’t supply: ${pharmacy.missing.join(', ')}. Ask your clinician what to do '
              'about the rest.\n\n' : ''}'
          'They’ll see your name, age, sex, phone number, this prescription, your allergies and whether '
          'you’re pregnant. You’ll collect your medicine there, and you won’t be charged in the app.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Not now')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isPartial ? 'Send for part of it' : 'Send'),
          ),
        ],
      ),
    );
    if (agreed == true && mounted) {
      Navigator.of(context).pop((pharmacy: pharmacy, wider: _wider, acceptPartial: isPartial));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(AppSpacing.xl),
          children: [
            const Text('Choose a pharmacy', style: AppTextStyles.h2),
            const SizedBox(height: AppSpacing.sm),
            const Text(
              'It’s your choice. Your clinician doesn’t pick the pharmacy, and pharmacies can’t pay to be '
              'recommended. Nothing is shared until you confirm.',
              style: AppTextStyles.bodyMuted,
            ),
            const SizedBox(height: AppSpacing.lg),
            FutureBuilder<Result<PharmacyOptions>>(
              future: _options,
              builder: (context, snapshot) {
                final result = snapshot.data;
                if (snapshot.connectionState != ConnectionState.done || result == null) {
                  return const Padding(
                    padding: EdgeInsets.all(AppSpacing.xl),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: result.when(
                    ok: _content,
                    err: (failure) => [
                      Text(failure.message, style: AppTextStyles.body),
                      TextButton(onPressed: () => _reload(wider: _wider), child: const Text('Try again')),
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

  List<Widget> _content(PharmacyOptions options) {
    final recommended = options.recommended;
    Widget tile(FacilityOption option) => FacilityOptionTile(option: option, onTap: () => _confirm(option));
    return [
      if (recommended != null) ...[
        const Text('Recommended', style: AppTextStyles.caption),
        const SizedBox(height: AppSpacing.xs),
        tile(recommended),
        Text(options.reason, style: AppTextStyles.bodyMuted),
        if (options.others.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          if (_showOthers)
            ...options.others.map(tile)
          else
            OutlinedButton(
              onPressed: () => setState(() => _showOthers = true),
              child: Text('See ${options.others.length} more'),
            ),
        ],
      ] else ...[
        Text(
          _wider
              ? 'No pharmacy on CareLite has everything on your prescription right now.'
              : 'No pharmacy within ${options.radiusKm.round()} km has everything on your prescription right now.',
          style: AppTextStyles.body,
        ),
        const SizedBox(height: AppSpacing.md),
        if (!_wider)
          OutlinedButton(
            onPressed: () => _reload(wider: true),
            child: const Text('Look further away'),
          ),
        if (options.partial.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          const Text('These have part of it', style: AppTextStyles.caption),
          const SizedBox(height: AppSpacing.xs),
          ...options.partial.map(tile),
        ] else if (_wider)
          const Text('Ask your clinician for help.', style: AppTextStyles.bodyMuted),
      ],
    ];
  }
}
