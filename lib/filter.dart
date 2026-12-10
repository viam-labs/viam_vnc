import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Whether [name] contains the filter [query], ignoring case.
bool matchesFilter(String name, String query) =>
    name.toLowerCase().contains(query.trim().toLowerCase());

/// One row of a [FilteredList].
class FilterItem {
  final String title;
  final String? subtitle;
  final bool hasChildren;
  final VoidCallback onTap;

  const FilterItem(
    this.title, {
    this.subtitle,
    this.hasChildren = false,
    required this.onTap,
  });
}

/// A list with a filter box above it. The box has focus when the screen
/// opens, so typing filters right away; Enter opens the only match, and
/// Escape clears the filter.
///
/// The screen owns [controller] and builds [items] from its text, so it can
/// decide what a match is (for example, searching nested locations too).
class FilteredList extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final List<FilterItem> items;

  const FilteredList({
    required this.controller,
    required this.hint,
    required this.items,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape):
                  controller.clear,
            },
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder:
                  (_, value, _) => TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: hint,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon:
                          value.text.isEmpty
                              ? null
                              : IconButton(
                                icon: const Icon(Icons.clear),
                                tooltip: 'Clear',
                                onPressed: controller.clear,
                              ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) {
                      if (items.length == 1) items.single.onTap();
                    },
                  ),
            ),
          ),
        ),
        Expanded(
          child:
              items.isEmpty
                  ? Center(
                    child: Text(
                      controller.text.isEmpty
                          ? 'Nothing here'
                          : 'No matches for "${controller.text.trim()}"',
                    ),
                  )
                  : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (_, index) {
                      final item = items[index];
                      return ListTile(
                        title: Text(item.title),
                        subtitle:
                            item.subtitle == null ? null : Text(item.subtitle!),
                        onTap: item.onTap,
                        trailing:
                            item.hasChildren
                                ? const Icon(Icons.chevron_right)
                                : null,
                      );
                    },
                  ),
        ),
      ],
    );
  }
}
