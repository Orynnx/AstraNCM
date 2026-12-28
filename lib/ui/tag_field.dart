import 'package:flutter/material.dart';

class TagField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final bool enabled;
  final bool multiline;
  final bool highlighted;
  final ValueChanged<String> onChanged;
  final Key? inputKey;
  final String hint;
  final TextInputType? keyboardType;
  const TagField({
    super.key,
    this.inputKey,
    this.hint = '未填写',
    this.keyboardType,
    required this.controller,
    required this.label,
    required this.enabled,
    required this.onChanged,
    this.multiline = false,
    this.highlighted = false,
  });
  @override
  State<TagField> createState() => _TagFieldState();
}

class _TagFieldState extends State<TagField> {
  final focus = FocusNode();
  @override
  void initState() {
    super.initState();
    focus.addListener(changed);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 120),
      height: widget.multiline
          ? 192
          : (15 +
                    MediaQuery.textScalerOf(context).scale(12) * 16 / 12 +
                    MediaQuery.textScalerOf(context).scale(15) * 22 / 15)
                .clamp(52.0, 160.0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: widget.highlighted
            ? scheme.primaryContainer
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: focus.hasFocus ? scheme.primary : Colors.transparent,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 16 / 12,
              color: focus.hasFocus ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
          Expanded(
            child: TextField(
              key: widget.inputKey,
              keyboardType: widget.keyboardType,
              controller: widget.controller,
              focusNode: focus,
              enabled: widget.enabled,
              onChanged: widget.onChanged,
              style: const TextStyle(fontSize: 15, height: 22 / 15),
              minLines: widget.multiline ? null : 1,
              maxLines: widget.multiline ? null : 1,
              expands: widget.multiline,
              textAlignVertical: TextAlignVertical.top,
              decoration: InputDecoration(
                hintText: widget.hint,
                isCollapsed: true,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
