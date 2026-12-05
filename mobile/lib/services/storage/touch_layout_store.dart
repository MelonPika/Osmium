import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/osmium_strings.dart';
import '../../core/models/touch_key_layout.dart';

/// Persists the virtual touch button layouts (#11).
///
/// Layouts live next to the settings but in their own key: they are a list of
/// presets, not a flat setting, and they are shared by every session.
class TouchLayoutStore {
  static const _kLayouts = 'osmium_touch_layouts_v1';

  SharedPreferences? _prefs;

  Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  /// The stored presets, the active one, and whether the buttons are drawn.
  /// The buttons are opt-in: a fresh install must not cover the remote picture.
  Future<({List<TouchLayoutPreset> presets, String activeId, bool enabled, bool gameMode})> load() async {
    final prefs = await _ensurePrefs();
    final raw = prefs.getString(_kLayouts);
    if (raw == null || raw.isEmpty) {
      return (
        presets: defaultTouchLayoutPresets(),
        activeId: defaultTouchLayoutId,
        enabled: false,
        gameMode: false,
      );
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return (
          presets: defaultTouchLayoutPresets(),
          activeId: defaultTouchLayoutId,
          enabled: false,
          gameMode: false,
        );
      }
      final map = Map<String, dynamic>.from(decoded);
      final presets = <TouchLayoutPreset>[];
      final rawPresets = map['presets'];
      if (rawPresets is List) {
        for (final item in rawPresets) {
          if (item is Map) {
            presets.add(
              TouchLayoutPreset.fromJson(Map<String, dynamic>.from(item)),
            );
          }
        }
      }
      final activeId = (map['active'] ?? '').toString();
      return (
        presets: presets.isEmpty ? defaultTouchLayoutPresets() : presets,
        activeId: activeId.isEmpty ? defaultTouchLayoutId : activeId,
        enabled: map['enabled'] == true,
        gameMode: map['gameMode'] == true,
      );
    } catch (_) {
      return (
        presets: defaultTouchLayoutPresets(),
        activeId: defaultTouchLayoutId,
        enabled: false,
        gameMode: false,
      );
    }
  }

  Future<void> save(
    List<TouchLayoutPreset> presets,
    String activeId, {
    required bool enabled,
    required bool gameMode,
  }) async {
    final prefs = await _ensurePrefs();
    final payload = jsonEncode({
      'active': activeId,
      'enabled': enabled,
      'gameMode': gameMode,
      'presets': presets.map((p) => p.toJson()).toList(),
    });
    await prefs.setString(_kLayouts, payload);
  }
}

/// Id of the preset that ships with the app.
const String defaultTouchLayoutId = 'default';

/// The starter layout: a stick plus a few common keys.
List<TouchLayoutPreset> defaultTouchLayoutPresets() => [
      TouchLayoutPreset(
        id: defaultTouchLayoutId,
        name: OsmiumStrings.defaultPreset,
        buttons: [
          TouchButtonSpec(
            id: 'default-stick',
            label: OsmiumStrings.joystick,
            action: TouchButtonAction.joystick,
            stickLabels: touchStickPalette,
            x: 0.22,
            y: 0.72,
            size: 0.26,
          ),
          TouchButtonSpec(
            id: 'default-esc',
            label: 'Esc',
            action: TouchButtonAction.key,
            keyLabel: 'Esc',
            x: 0.86,
            y: 0.80,
            size: 0.13,
          ),
          TouchButtonSpec(
            id: 'default-ctrl-c',
            label: 'Ctrl+C',
            action: TouchButtonAction.combo,
            comboLabels: const ['Ctrl', 'C'],
            x: 0.72,
            y: 0.86,
            size: 0.15,
          ),
        ],
      ),
    ];
