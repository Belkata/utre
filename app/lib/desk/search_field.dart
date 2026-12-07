// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// The sidebar's search box: a rounded outlined field with a search icon and an ✕ that
/// clears it. The shell owns the controller and focus (so Ctrl+F and `/` can focus it)
/// and debounces [onChanged].
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  /// ✕ or Esc: empty the field, leave the search and give focus back to the shell.
  final VoidCallback onClear;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final s = context.soft;
    final touch = switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    return Focus(
      // Runs before the field's own key handling, so Esc always clears.
      onKeyEvent: (_, e) {
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
          onClear();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          key: const Key('search-field'),
          controller: controller,
          focusNode: focusNode,
          textInputAction: TextInputAction.search,
          style: manrope(13.5, FontWeight.w500, color: s.fg),
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          decoration: InputDecoration(
            hintText: touch ? 'Search tasks' : 'Search tasks  (Ctrl+F)',
            prefixIcon: Icon(Icons.search, size: 18, color: s.mute),
            prefixIconConstraints: const BoxConstraints(minWidth: 36),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    key: const Key('search-clear'),
                    tooltip: 'Clear search',
                    icon: Icon(Icons.close, size: 16, color: s.mute),
                    onPressed: onClear,
                  ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 36,
              minHeight: 36,
            ),
          ),
        ),
      ),
    );
  }
}
