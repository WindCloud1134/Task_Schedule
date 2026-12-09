import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../layout_preferences.dart';

class LayoutSettingsPanel extends StatefulWidget {
  const LayoutSettingsPanel({
    super.key,
    required this.initialSettings,
    required this.enabled,
  });

  final TaskLayoutSettings initialSettings;
  final bool enabled;

  @override
  LayoutSettingsPanelState createState() => LayoutSettingsPanelState();
}

class LayoutSettingsPanelState extends State<LayoutSettingsPanel> {
  final _form = GlobalKey<FormState>();
  late final _horizontal = _controller(widget.initialSettings.horizontal);
  late final _vertical = _controller(widget.initialSettings.vertical);
  late final _boxWidth = _controller(widget.initialSettings.boxWidth);
  late final _entryWidth = _controller(widget.initialSettings.entryWidth);

  TextEditingController _controller(double? value) =>
      TextEditingController(text: value?.toInt().toString());

  @override
  void dispose() {
    _horizontal.dispose();
    _vertical.dispose();
    _boxWidth.dispose();
    _entryWidth.dispose();
    super.dispose();
  }

  void reset() => _applyPreset(TaskLayoutPreset.standard);

  String _fieldText(double? value) => value?.toInt().toString() ?? '';

  void _applyPreset(TaskLayoutPreset preset) {
    final settings = preset.settings;
    setState(() {
      _horizontal.text = _fieldText(settings.horizontal);
      _vertical.text = _fieldText(settings.vertical);
      _boxWidth.text = _fieldText(settings.boxWidth);
      _entryWidth.text = _fieldText(settings.entryWidth);
      _form.currentState!.clearError();
    });
  }

  bool _matchesPreset(TaskLayoutPreset preset) {
    final settings = preset.settings;
    return _horizontal.text.trim() == _fieldText(settings.horizontal) &&
        _vertical.text.trim() == _fieldText(settings.vertical) &&
        _boxWidth.text.trim() == _fieldText(settings.boxWidth) &&
        _entryWidth.text.trim() == _fieldText(settings.entryWidth);
  }

  TaskLayoutSettings? validatedSettings() {
    if (!_form.currentState!.validate()) {
      return null;
    }
    return (
      horizontal: int.parse(_horizontal.text.trim()).toDouble(),
      vertical: int.parse(_vertical.text.trim()).toDouble(),
      boxWidth: double.tryParse(_boxWidth.text.trim()),
      entryWidth: double.tryParse(_entryWidth.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.only(top: 6, bottom: 8, right: 16),
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              SegmentedButton<TaskLayoutPreset>(
                segments: [
                  for (final preset in TaskLayoutPreset.values)
                    ButtonSegment(value: preset, label: Text(preset.label)),
                ],
                selected: {
                  for (final preset in TaskLayoutPreset.values)
                    if (_matchesPreset(preset)) preset,
                },
                emptySelectionAllowed: true,
                showSelectedIcon: false,
                onSelectionChanged: !widget.enabled
                    ? null
                    : (selection) {
                        if (selection.isNotEmpty) {
                          _applyPreset(selection.single);
                        }
                      },
              ),
              _spacingField(
                'Horizontal spacing',
                _horizontal,
                LayoutPreferences.horizontalMin,
                LayoutPreferences.horizontalMax,
              ),
              _spacingField(
                'Vertical spacing',
                _vertical,
                LayoutPreferences.verticalMin,
                LayoutPreferences.verticalMax,
              ),
              _spacingField(
                'Task box width',
                _boxWidth,
                LayoutPreferences.boxWidthMin,
                LayoutPreferences.boxWidthMax,
                optional: true,
              ),
              _spacingField(
                'Task entry width',
                _entryWidth,
                LayoutPreferences.entryWidthMin,
                LayoutPreferences.entryWidthMax,
                optional: true,
                mustFitBox: true,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _spacingField(
    String label,
    TextEditingController controller,
    int min,
    int max, {
    bool optional = false,
    bool mustFitBox = false,
  }) => TextFormField(
    controller: controller,
    enabled: widget.enabled,
    onChanged: (_) => setState(() {}),
    keyboardType: TextInputType.number,
    decoration: InputDecoration(
      labelText: label,
      helperText: optional
          ? '$min–$max px or blank for Auto'
          : '$min–$max px at 100% zoom',
      hintText: optional ? 'Auto' : null,
    ),
    validator: (value) {
      final text = value?.trim() ?? '';
      if (optional && text.isEmpty) {
        return null;
      }
      final number = int.tryParse(text);
      if (number == null || number < min || number > max) {
        return 'Enter a whole number from $min to $max.';
      }
      if (mustFitBox) {
        final boxWidth = int.tryParse(_boxWidth.text.trim());
        final padding = (AppMetrics.boxPadding * 2).toInt();
        if (boxWidth != null && number > boxWidth - padding) {
          return 'Leave $padding px for padding inside the box.';
        }
      }
      return null;
    },
  );
}
