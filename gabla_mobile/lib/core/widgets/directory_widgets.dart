import 'package:flutter/material.dart';

const directoryCanvas = Color(0xFFF5F5F5);
const directoryPanel = Color(0xFFECECEC);
const directoryControl = Color(0xFFE1E1E1);
const directoryInk = Color(0xFF161616);
const directoryMuted = Color(0xFF646464);
const directoryRowShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(15)),
  side: BorderSide(color: Color(0xFFE9E9E9)),
);

class DirectoryPanel extends StatelessWidget {
  const DirectoryPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Material(
    color: directoryPanel,
    shape: const RoundedRectangleBorder(
      side: BorderSide(color: Color(0xFFE5E5E5)),
      borderRadius: BorderRadius.all(Radius.circular(22)),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class DirectorySearch extends StatelessWidget {
  const DirectorySearch({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.trailing,
    this.onSubmitted,
    this.maxLength,
    this.autofocus = false,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final Widget? trailing;
  final int? maxLength;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              maxLength: maxLength,
              autofocus: autofocus,
              cursorColor: directoryInk,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                fontFamily: 'Inter',
                color: directoryInk,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                hintText: hint,
                counterText: '',
                hintStyle: const TextStyle(
                  fontFamily: 'Inter',
                  color: directoryMuted,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: directoryInk,
                  size: 21,
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 46),
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              onPressed: onClear,
              icon: const Icon(Icons.close, color: directoryMuted, size: 19),
            ),
          ?trailing,
        ],
      ),
    );
  }
}

class DirectorySection extends StatelessWidget {
  const DirectorySection({
    super.key,
    required this.title,
    required this.rows,
    required this.expanded,
    required this.onToggle,
    required this.animationDuration,
  });

  final String title;
  final List<Widget> rows;
  final bool expanded;
  final VoidCallback onToggle;
  final Duration animationDuration;

  @override
  Widget build(BuildContext context) => DirectoryPanel(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: expanded,
          child: InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 2, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        color: directoryInk,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.9,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: directoryControl,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: directoryMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: animationDuration,
          alignment: Alignment.topCenter,
          curve: Curves.easeOutCubic,
          child: expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final row in rows)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: row,
                      ),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    ),
  );
}

class DirectoryRow extends StatelessWidget {
  const DirectoryRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.onTap,
  });

  final String title, subtitle;
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(15),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        child: Row(
          children: [
            SizedBox.square(dimension: 44, child: leading),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      color: directoryInk,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      color: directoryMuted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              color: directoryMuted,
              size: 18,
            ),
          ],
        ),
      ),
    ),
  );
}

/// A directory-style row for lists that need custom actions, badges or captions.
class DirectoryListTile extends StatelessWidget {
  const DirectoryListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.dense,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 10),
  });

  final Widget title;
  final Widget? subtitle, leading, trailing;
  final VoidCallback? onTap;
  final bool selected;
  final bool? dense;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final artwork = leading;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? directoryPanel : Colors.white,
        shape: directoryRowShape,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          dense: dense,
          selected: selected,
          selectedColor: directoryInk,
          textColor: directoryInk,
          iconColor: directoryMuted,
          contentPadding: contentPadding.add(
            const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          ),
          horizontalTitleGap: 10,
          minLeadingWidth: 38,
          leading: artwork is Icon ? DirectoryTileIcon(icon: artwork) : artwork,
          title: title,
          titleTextStyle: const TextStyle(
            fontFamily: 'Inter',
            color: directoryInk,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          subtitle: subtitle,
          subtitleTextStyle: const TextStyle(
            fontFamily: 'Inter',
            color: directoryMuted,
            fontSize: 13,
          ),
          trailing: trailing == null
              ? (onTap == null
                    ? null
                    : const Icon(Icons.chevron_right_rounded, size: 18))
              : DefaultTextStyle.merge(
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    color: directoryInk,
                  ),
                  child: IconTheme.merge(
                    data: const IconThemeData(color: directoryMuted),
                    child: trailing!,
                  ),
                ),
          onTap: onTap,
        ),
      ),
    );
  }
}

class DirectoryTileIcon extends StatelessWidget {
  const DirectoryTileIcon({
    super.key,
    required this.icon,
    this.fill = const Color(0xFFDDEAFF),
    this.ink = const Color(0xFF25569A),
  });

  final Icon icon;
  final Color fill, ink;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 19,
    backgroundColor: fill,
    foregroundColor: ink,
    child: Icon(icon.icon, size: icon.size ?? 20, color: icon.color),
  );
}
