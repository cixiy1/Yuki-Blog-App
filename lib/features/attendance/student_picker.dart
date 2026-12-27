import 'package:flutter/material.dart';

class StudentPicker extends StatefulWidget {
  const StudentPicker({
    super.key,
    required this.roster,
    required this.initial,
    required this.multiple,
  });
  final List<String> roster;
  final List<String> initial;
  final bool multiple;

  @override
  State<StudentPicker> createState() => _StudentPickerState();
}

class _StudentPickerState extends State<StudentPicker> {
  late final Set<String> _selection = widget.initial.toSet();
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final names = {
      ...widget.roster,
      ...widget.initial,
    }.where((s) => s.contains(_query));
    final confirm = FilledButton(
      onPressed: () => Navigator.pop(context, _selection.toList()),
      child: Text('确定（${_selection.length} 人）'),
    );
    return AnimatedPadding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      duration: const Duration(milliseconds: 160),
      child: FractionallySizedBox(
        heightFactor: .91,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: LayoutBuilder(
              builder: (context, box) {
                final compact = box.maxHeight < 185;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            textInputAction: TextInputAction.done,
                            onChanged: (value) =>
                                setState(() => _query = value.trim()),
                            decoration: InputDecoration(
                              isDense: compact,
                              prefixIcon: const Icon(Icons.search),
                              hintText: '搜索姓名',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        if (widget.multiple && compact) ...[
                          const SizedBox(width: 8),
                          confirm,
                        ],
                      ],
                    ),
                    SizedBox(height: compact ? 4 : 10),
                    Expanded(
                      child: names.isEmpty
                          ? const Center(child: Text('没有找到同学'))
                          : SingleChildScrollView(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  for (final name in names)
                                    FilterChip(
                                      label: Text(name),
                                      selected: _selection.contains(name),
                                      onSelected: (selected) {
                                        if (!widget.multiple) {
                                          Navigator.pop(context, [name]);
                                          return;
                                        }
                                        setState(() {
                                          if (selected) {
                                            _selection.add(name);
                                          } else {
                                            _selection.remove(name);
                                          }
                                        });
                                      },
                                    ),
                                ],
                              ),
                            ),
                    ),
                    if (widget.multiple && !compact) confirm,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
