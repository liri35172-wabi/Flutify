import 'package:flutter/material.dart';

import '../../../../l10n/l10n.dart';
import 'settings_section.dart';
import 'settings_segmented.dart';

/// Frame rate cap as discrete presets only (no slider).
///
/// - 0 is the "follow display" preset (no cap);
/// - the common presets switch with one tap;
/// - a stored value that matches no preset (saved by the older slider)
///   lands on "Custom" and is kept as-is: tapping Custom changes nothing,
///   and the actual value is shown under the rows.
class FrameRateTile extends StatelessWidget {
  /// 0 = follow display (no cap).
  final int value;
  final ValueChanged<int> onChanged;

  const FrameRateTile({
    super.key,
    required this.value,
    required this.onChanged,
  });

  static const List<int> presets = [165, 144, 120, 90, 60];

  /// Placeholder value for the "Custom" preset (never saved).
  static const int _custom = -1;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final selected = value == 0 || presets.contains(value) ? value : _custom;

    String labelOf(int v) => switch (v) {
      0 => l10n.settingsFrameRateFollow,
      _custom => l10n.settingsFrameRateCustom,
      _ => l10n.settingsFrameRateValue(v),
    };

    void pick(int v) {
      // Custom is only a landing spot for a stored non-preset value;
      // tapping it must not overwrite that value.
      if (v == _custom) return;
      onChanged(v);
    }

    // Two rows so every label keeps its full width on a phone: three
    // segments on the first row, four on the second.
    final theme = Theme.of(context);
    return SettingsTile(
      title: l10n.settingsFrameRate,
      subtitle: l10n.settingsFrameRateSubtitle,
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsSegmented<int>(
            values: const [0, 165, 144],
            selected: selected,
            labelOf: labelOf,
            onChanged: pick,
          ),
          const SizedBox(height: 8),
          SettingsSegmented<int>(
            values: const [120, 90, 60, _custom],
            selected: selected,
            labelOf: labelOf,
            onChanged: pick,
          ),
          if (selected == _custom) ...[
            const SizedBox(height: 8),
            Text(
              '${l10n.settingsFrameRateCustom}: '
              '${l10n.settingsFrameRateValue(value)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
