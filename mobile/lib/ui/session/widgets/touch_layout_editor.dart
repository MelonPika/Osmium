import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../../../core/constants/osmium_strings.dart';
import '../../../core/models/touch_key_layout.dart';
import '../../../core/theme/osmium_theme.dart';
import '../../../services/storage/touch_layout_store.dart';

/// Result of the key picker: what a new or edited button does.
class TouchBinding {
  const TouchBinding({
    required this.action,
    this.keyLabel = '',
    this.comboLabels = const <String>[],
    this.mouseButton = 0,
    this.stickLabels = const <String>[],
  });

  final TouchButtonAction action;
  final String keyLabel;
  final List<String> comboLabels;
  final int mouseButton;
  final List<String> stickLabels;

  String get label {
    switch (action) {
      case TouchButtonAction.key:
        return keyLabel;
      case TouchButtonAction.combo:
        return comboLabels.join('+');
      case TouchButtonAction.mouse:
        return mouseButton == 1
            ? OsmiumStrings.shortMouseLeft
            : mouseButton == 2
                ? OsmiumStrings.shortMouseMiddle
                : OsmiumStrings.shortMouseRight;
      case TouchButtonAction.joystick:
        return OsmiumStrings.joystick;
    }
  }
}

/// Modal routes are inserted above the session page, so they do not inherit
/// the dark Miuix theme the session uses. Without this wrapper all the plain
/// Material widgets (chips, cards, sliders) render in the app's light theme,
/// which looks like a white block on top of the dark session.
class _SessionDarkTheme extends StatelessWidget {
  const _SessionDarkTheme({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MiuixTheme(
      data: MiuixTheme.of(context).copyWith(
        colors: OsmiumTheme.darkColors(),
        brightness: Brightness.dark,
      ),
      child: Theme(
        data: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorScheme: ColorScheme.dark(
            primary: OsmiumColors.accentOnGlass,
            surface: const Color(0xFF171C26),
            onSurface: Colors.white,
          ),
          canvasColor: const Color(0xFF171C26),
          cardColor: const Color(0xFF1D2534),
          dialogTheme: const DialogThemeData(
            backgroundColor: Color(0xFF171C26),
          ),
        ),
        child: child,
      ),
    );
  }
}

/// Editor for the virtual touch buttons (#11).
///
/// It manages the presets, the bindings, the size and the opacity of every
/// button. Position is edited by dragging the button on the picture.
class TouchLayoutEditorSheet extends StatefulWidget {
  const TouchLayoutEditorSheet({
    super.key,
    required this.presets,
    required this.activeId,
    required this.editing,
    required this.enabled,
    required this.gameMode,
    required this.onChanged,
    required this.onEditingChanged,
    required this.onEnabledChanged,
    required this.onGameModeChanged,
  });

  final List<TouchLayoutPreset> presets;
  final String activeId;
  final bool editing;

  /// Whether the buttons are drawn on the remote picture.
  final bool enabled;

  /// Right finger turns the view by dragging and clicks by tapping.
  final bool gameMode;
  final void Function(List<TouchLayoutPreset> presets, String activeId) onChanged;
  final ValueChanged<bool> onEditingChanged;
  final ValueChanged<bool> onEnabledChanged;
  final ValueChanged<bool> onGameModeChanged;

  @override
  State<TouchLayoutEditorSheet> createState() => _TouchLayoutEditorSheetState();
}

class _TouchLayoutEditorSheetState extends State<TouchLayoutEditorSheet> {
  int _counter = 0;

  // Modal routes are inserted above the session page, so they keep the values
  // they were opened with even when the page rebuilds. Keep the switches bound
  // to local state instead of widget.* or they snap back after every toggle.
  late bool _enabled = widget.enabled;
  late bool _gameMode = widget.gameMode;
  late List<TouchLayoutPreset> _presets = List.of(widget.presets);
  late String _activeId = widget.activeId;

  /// Feedback shown inside the sheet; a SnackBar would be hidden behind it.
  String? _notice;

  @override
  void didUpdateWidget(covariant TouchLayoutEditorSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) _enabled = widget.enabled;
    if (oldWidget.gameMode != widget.gameMode) _gameMode = widget.gameMode;
    if (!_samePresets(oldWidget.presets, widget.presets)) {
      _presets = List.of(widget.presets);
    }
    if (oldWidget.activeId != widget.activeId) _activeId = widget.activeId;
  }

  static bool _samePresets(List<TouchLayoutPreset> a, List<TouchLayoutPreset> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id ||
          a[i].name != b[i].name ||
          a[i].buttons.length != b[i].buttons.length) {
        return false;
      }
    }
    return true;
  }

  TouchLayoutPreset get _active {
    for (final preset in _presets) {
      if (preset.id == _activeId) return preset;
    }
    return _presets.isEmpty
        ? TouchLayoutPreset(id: 'default', name: OsmiumStrings.defaultPreset)
        : _presets.first;
  }

  void _emit(List<TouchLayoutPreset> presets, String activeId) {
    setState(() {
      _presets = List.of(presets);
      _activeId = activeId;
    });
    widget.onChanged(presets, activeId);
  }

  Future<void> _addButton() async {
    final binding = await showModalBottomSheet<TouchBinding>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _KeyPickerSheet(),
    );
    if (binding == null || !mounted) return;

    _counter++;
    final button = TouchButtonSpec(
      id: 'btn-${DateTime.now().microsecondsSinceEpoch}',
      label: binding.label,
      action: binding.action,
      keyLabel: binding.keyLabel,
      comboLabels: binding.comboLabels,
      mouseButton: binding.mouseButton,
      stickLabels: binding.stickLabels,
      // Spread new buttons over a grid so they never stack in one spot.
      x: 0.28 + (_counter % 5) * 0.11,
      y: 0.32 + ((_counter ~/ 5) % 5) * 0.11,
      size: binding.action == TouchButtonAction.joystick ? 0.24 : 0.13,
    );
    final presets = _presets
        .map((p) => p.id == _active.id
            ? p.copyWith(buttons: [...p.buttons, button])
            : p)
        .toList();
    _emit(presets, _activeId);
    // Enter edit mode so the new button can be dragged into place at once.
    widget.onEditingChanged(true);
    _showNotice(OsmiumStrings.placementHint);
  }

  void _removeButton(String buttonId) {
    final presets = _presets
        .map((p) => p.id == _active.id
            ? p.copyWith(
                buttons: p.buttons.where((b) => b.id != buttonId).toList(),
              )
            : p)
        .toList();
    _emit(presets, _activeId);
  }

  void _updateButton(TouchButtonSpec updated) {
    final presets = _presets
        .map((p) => p.id == _active.id
            ? p.copyWith(
                buttons: p.buttons
                    .map((b) => b.id == updated.id ? updated : b)
                    .toList(),
              )
            : p)
        .toList();
    _emit(presets, _activeId);
  }

  Future<void> _createPreset() async {
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => _NameDialog(
        initial: '${OsmiumStrings.presetNumberPrefix}${_presets.length + 1}',
      ),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    final preset = TouchLayoutPreset(
      id: 'preset-${DateTime.now().microsecondsSinceEpoch}',
      name: name.trim(),
    );
    _emit([..._presets, preset], preset.id);
  }

  Future<void> _deletePreset() async {
    if (_presets.length <= 1) return;
    final presets = _presets.where((p) => p.id != _activeId).toList();
    _emit(presets, presets.first.id);
  }

  void _showNotice(String message) {
    if (!mounted) return;
    setState(() => _notice = message);
  }

  /// Writes every preset plus the current switches to a local JSON file.
  Future<void> _exportConfig() async {
    final config = TouchLayoutConfig(
      presets: _presets,
      activeId: _activeId,
      enabled: _enabled,
      gameMode: _gameMode,
    );
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: OsmiumStrings.exportDialogTitle,
        fileName: OsmiumStrings.configFileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: utf8.encode(config.encode()),
      );
      if (path != null) _showNotice(OsmiumStrings.exportSuccess);
    } catch (_) {
      _showNotice(OsmiumStrings.exportFailed);
    }
  }

  /// Restores presets and switches from a JSON file exported by this app.
  Future<void> _importConfig() async {
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: OsmiumStrings.importDialogTitle,
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    final path = result?.files.firstOrNull?.path;
    if (path == null) return;
    try {
      final config = TouchLayoutConfig.decode(await File(path).readAsString());
      if (!mounted) return;
      setState(() {
        _presets = List.of(config.presets);
        _activeId = config.activeId;
        _enabled = config.enabled;
        _gameMode = config.gameMode;
        _notice = OsmiumStrings.importSuccess;
      });
      widget.onChanged(config.presets, config.activeId);
      if (config.enabled != widget.enabled) {
        widget.onEnabledChanged(config.enabled);
      }
      if (config.gameMode != widget.gameMode) {
        widget.onGameModeChanged(config.gameMode);
      }
    } catch (_) {
      _showNotice(OsmiumStrings.importFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = OsmiumTheme.darkColors();
    final preset = _active;

    return _SessionDarkTheme(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.68,
        ),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xEE151A24),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(
                color: OsmiumColors.sessionGlassBorder,
                width: 0.8,
              ),
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  OsmiumStrings.touchLayoutTitle,
                  style: TextStyle(
                    color: colors.onSurface,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  OsmiumStrings.showButtons,
                  style: TextStyle(color: colors.onSurfaceVariantSummary),
                ),
                Switch(
                  value: _enabled,
                  onChanged: (v) {
                    setState(() => _enabled = v);
                    widget.onEnabledChanged(v);
                  },
                ),
                Text(
                  OsmiumStrings.gameMode,
                  style: TextStyle(color: colors.onSurfaceVariantSummary),
                ),
                Switch(
                  value: _gameMode,
                  onChanged: (v) {
                    setState(() => _gameMode = v);
                    widget.onGameModeChanged(v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final p in _presets)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(p.name),
                        selected: p.id == _activeId,
                        onSelected: (_) => _emit(_presets, p.id),
                      ),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: Text(OsmiumStrings.newPreset),
                    onPressed: _createPreset,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_presets.length > 1)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(OsmiumStrings.deletePreset),
                  onPressed: _deletePreset,
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final button in preset.buttons)
                    _ButtonRow(
                      button: button,
                      onRemove: () => _removeButton(button.id),
                      onChanged: _updateButton,
                    ),
                  if (preset.buttons.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        OsmiumStrings.emptyPreset,
                        style: TextStyle(color: colors.onSurfaceVariantSummary),
                      ),
                    ),
                ],
              ),
            ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.add),
                        label: Text(OsmiumStrings.addButton),
                        onPressed: _addButton,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: Text(OsmiumStrings.editPictureButtons),
                        onPressed: () {
                          widget.onEditingChanged(true);
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: Text(OsmiumStrings.exportConfig),
                        onPressed: _exportConfig,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.folder_open_outlined, size: 18),
                        label: Text(OsmiumStrings.importConfig),
                        onPressed: _importConfig,
                      ),
                    ),
                  ],
                ),
                if (_notice != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      _notice!,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.primary,
                      ),
                    ),
                  ),
              ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ButtonRow extends StatelessWidget {
  const _ButtonRow({
    required this.button,
    required this.onRemove,
    required this.onChanged,
  });

  final TouchButtonSpec button;
  final VoidCallback onRemove;
  final ValueChanged<TouchButtonSpec> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = OsmiumTheme.darkColors();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.primary.withValues(alpha: 0.18),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    button.label,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        button.label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        describeTouchButton(button),
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSurfaceVariantSummary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: onRemove,
                ),
              ],
            ),
            Row(
              children: [
                Text(OsmiumStrings.size, style: const TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    min: 0.06,
                    max: 0.34,
                    value: button.size.clamp(0.06, 0.34).toDouble(),
                    onChanged: (v) => onChanged(button.copyWith(size: v)),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Text(OsmiumStrings.opacity, style: const TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    min: 0.2,
                    max: 1.0,
                    value: button.opacity.clamp(0.2, 1.0).toDouble(),
                    onChanged: (v) => onChanged(button.copyWith(opacity: v)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial});

  final String initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SessionDarkTheme(
      child: AlertDialog(
        title: Text(OsmiumStrings.presetName),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: OsmiumStrings.name),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(OsmiumStrings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(OsmiumStrings.confirm),
        ),
      ],
      ),
    );
  }
}

/// QWERTY-inspired rows for the picker, sized like a phone soft keyboard.
const List<List<String>> _keyboardRows = <List<String>>[
  ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'],
  ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'],
  ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'],
  ['Z', 'X', 'C', 'V', 'B', 'N', 'M'],
  ['F1', 'F2', 'F3', 'F4', 'F5', 'F6'],
  ['F7', 'F8', 'F9', 'F10', 'F11', 'F12'],
  ['Space', 'Esc', 'Enter', 'Tab', 'Backspace'],
  ['Delete', 'Up', 'Down', 'Left', 'Right'],
];

/// Picks what a button does: one key, a combination, a mouse button or a stick.
class _KeyPickerSheet extends StatefulWidget {
  const _KeyPickerSheet();

  @override
  State<_KeyPickerSheet> createState() => _KeyPickerSheetState();
}

class _KeyPickerSheetState extends State<_KeyPickerSheet> {
  final Set<String> _modifiers = <String>{};

  @override
  Widget build(BuildContext context) {
    final colors = OsmiumTheme.darkColors();
    return _SessionDarkTheme(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xEE151A24),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(
                color: OsmiumColors.sessionGlassBorder,
                width: 0.8,
              ),
            ),
          ),
          // A TabBar without a controller renders an empty strip in release
          // builds (the assertion is compiled out), which is why "add button"
          // looked like an empty sheet.
          child: DefaultTabController(
            length: 4,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      OsmiumStrings.pickKey,
                      style: TextStyle(
                        color: colors.onSurface,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TabBar(
                      tabs: [
                        Tab(text: OsmiumStrings.singleKey),
                        Tab(text: OsmiumStrings.comboKey),
                        Tab(text: OsmiumStrings.mouse),
                        Tab(text: OsmiumStrings.joystick),
                      ],
                    ),
                    Flexible(
                      child: TabBarView(
                        children: [
                          _keyGrid(),
                          _comboGrid(),
                          _mouseGrid(),
                          _stickGrid(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Rows mirror a soft keyboard: ten compact keys per row, shorter rows
  /// centred by indentation instead of being stretched to full width.
  Widget _keyGrid({void Function(String label)? onKey}) {
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(top: 10),
      children: [
        for (final row in _keyboardRows)
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: row.length < 10 ? 14 : 0,
              vertical: 1,
            ),
            child: Row(
              children: [
                for (final label in row)
                  Expanded(
                    child: _KeyChip(
                      label: label,
                      onTap: () {
                        final picked = onKey;
                        if (picked != null) {
                          picked(label);
                        } else {
                          Navigator.of(context).pop(
                            TouchBinding(
                              action: TouchButtonAction.key,
                              keyLabel: label,
                            ),
                          );
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _comboGrid() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final modifier in touchModifierPalette)
              FilterChip(
                label: Text(modifier),
                selected: _modifiers.contains(modifier),
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _modifiers.add(modifier);
                    } else {
                      _modifiers.remove(modifier);
                    }
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Flexible(
          child: _keyGrid(onKey: (label) {
            Navigator.of(context).pop(
              TouchBinding(
                action: TouchButtonAction.combo,
                comboLabels: <String>[..._modifiers, label],
              ),
            );
          }),
        ),
      ],
    );
  }

  Widget _mouseGrid() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in const [
          (1, OsmiumStrings.mouseLeft),
          (2, OsmiumStrings.mouseMiddle),
          (3, OsmiumStrings.mouseRight),
        ])
          ListTile(
            leading: const Icon(Icons.mouse),
            title: Text(entry.$2),
            onTap: () => Navigator.of(context).pop(
              TouchBinding(
                action: TouchButtonAction.mouse,
                mouseButton: entry.$1,
              ),
            ),
          ),
      ],
    );
  }

  Widget _stickGrid() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final set in const [
          ['W', 'A', 'S', 'D'],
          ['Up', 'Left', 'Down', 'Right'],
        ])
          ListTile(
            leading: const Icon(Icons.gamepad),
            title: Text(set.join(' / ')),
            onTap: () => Navigator.of(context).pop(
              TouchBinding(
                action: TouchButtonAction.joystick,
                stickLabels: set,
              ),
            ),
          ),
      ],
    );
  }
}

/// Single-button editor, opened by long-pressing a button in edit mode.
/// Position, binding, size and opacity can all be changed without going back
/// to the list, and the change is saved on every adjustment.
class TouchButtonEditorSheet extends StatefulWidget {
  const TouchButtonEditorSheet({
    super.key,
    required this.button,
    required this.onChanged,
    required this.onDelete,
  });

  final TouchButtonSpec button;
  final ValueChanged<TouchButtonSpec> onChanged;
  final VoidCallback onDelete;

  @override
  State<TouchButtonEditorSheet> createState() => _TouchButtonEditorSheetState();
}

class _TouchButtonEditorSheetState extends State<TouchButtonEditorSheet> {
  late TouchButtonSpec _button = widget.button;

  void _emit(TouchButtonSpec next) {
    setState(() => _button = next);
    widget.onChanged(next);
  }

  Future<void> _changeBinding() async {
    final binding = await showModalBottomSheet<TouchBinding>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _KeyPickerSheet(),
    );
    if (binding == null || !mounted) return;
    _emit(_button.copyWith(
      label: binding.label,
      action: binding.action,
      keyLabel: binding.keyLabel,
      comboLabels: binding.comboLabels,
      mouseButton: binding.mouseButton,
      stickLabels: binding.stickLabels,
      size: binding.action == TouchButtonAction.joystick && _button.size < 0.20
          ? 0.20
          : _button.size,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = OsmiumTheme.darkColors();
    return _SessionDarkTheme(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xEE151A24),
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(
              top: BorderSide(
                color: OsmiumColors.sessionGlassBorder,
                width: 0.8,
              ),
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    OsmiumStrings.editButton,
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    describeTouchButton(_button),
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariantSummary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.keyboard_outlined, size: 18),
                      label: Text(OsmiumStrings.changeBinding),
                      onPressed: _changeBinding,
                    ),
                  ),
                  _sliderRow(
                    label: OsmiumStrings.horizontalPosition,
                    value: _button.x,
                    onChanged: (v) => _button.copyWith(x: v),
                  ),
                  _sliderRow(
                    label: OsmiumStrings.verticalPosition,
                    value: _button.y,
                    onChanged: (v) => _button.copyWith(y: v),
                  ),
                  _sliderRow(
                    label: OsmiumStrings.size,
                    value: _button.size,
                    min: 0.06,
                    max: 0.34,
                    onChanged: (v) => _button.copyWith(size: v),
                  ),
                  _sliderRow(
                    label: OsmiumStrings.opacity,
                    value: _button.opacity,
                    min: 0.2,
                    max: 1.0,
                    onChanged: (v) => _button.copyWith(opacity: v),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(OsmiumStrings.deleteButton),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                      ),
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onDelete();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required TouchButtonSpec Function(double value) onChanged,
    double min = 0.0,
    double max = 1.0,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            value: value.clamp(min, max).toDouble(),
            // Only update this sheet while dragging; persist once on release.
            onChanged: (v) => setState(() => _button = onChanged(v)),
            onChangeEnd: (_) => widget.onChanged(_button),
          ),
        ),
      ],
    );
  }
}

class _KeyChip extends StatelessWidget {
  const _KeyChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          minimumSize: const Size(0, 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 11),
        ),
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    );
  }
}
