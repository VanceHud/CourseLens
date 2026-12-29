import 'package:material_ui/material_ui.dart';

import '../apple/apple_glass.dart';

class ShadTabOption<T> {
  const ShadTabOption({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// 统一液态玻璃分段切换器（委托给 [LiquidGlassSegmentedControl]）。
class ShadTabs<T> extends StatelessWidget {
  const ShadTabs({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.expand = true,
    this.compact = false,
  });

  final List<ShadTabOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSegmentedControl<T>(
      selected: selected,
      onChanged: onChanged,
      expand: expand,
      compact: compact,
      options: <LiquidGlassSegmentOption<T>>[
        for (final opt in options)
          LiquidGlassSegmentOption<T>(
            value: opt.value,
            label: opt.label,
            icon: opt.icon,
          ),
      ],
    );
  }
}
