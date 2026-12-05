import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/osmium_constants.dart';
import '../../../core/models/touch_key_layout.dart';
import '../../../core/theme/osmium_theme.dart';
import '../../../services/session/remote_session_controller.dart';

/// Virtual touch buttons drawn over the remote picture (#11).
///
/// A button can send a single key, a key combination, a mouse button, or act
/// as a virtual stick mapped to the direction keys. In edit mode the buttons
/// can be dragged around; size, opacity and bindings are edited in the layout
/// editor.
class TouchKeyOverlay extends StatefulWidget {
  const TouchKeyOverlay({
    super.key,
    required this.controller,
    required this.buttons,
    required this.editing,
    required this.onButtonsChanged,
    this.enabled = true,
  });

  final RemoteSessionController controller;
  final List<TouchButtonSpec> buttons;
  final bool editing;
  final ValueChanged<List<TouchButtonSpec>> onButtonsChanged;
  final bool enabled;

  @override
  State<TouchKeyOverlay> createState() => _TouchKeyOverlayState();
}

class _TouchKeyOverlayState extends State<TouchKeyOverlay> {
  /// Keys the virtual stick currently holds down.
  final Set<WinKeySpec> _stickDown = {};

  @override
  void dispose() {
    _releaseStickKeys();
    super.dispose();
  }

  void _releaseStickKeys() {
    for (final key in _stickDown.toList()) {
      widget.controller.sendKey(key, false);
    }
    _stickDown.clear();
  }

  void _trigger(TouchButtonSpec button) {
    final controller = widget.controller;
    switch (button.action) {
      case TouchButtonAction.key:
        final spec = resolveTouchKey(button.keyLabel);
        if (spec != null) controller.tapKey(spec);
        break;
      case TouchButtonAction.combo:
        final keys = <WinKeySpec>[];
        for (final label in button.comboLabels) {
          final spec = resolveTouchKey(label);
          if (spec != null) keys.add(spec);
        }
        if (keys.isNotEmpty) controller.sendCombo(keys);
        break;
      case TouchButtonAction.mouse:
        if (button.mouseButton > 0) {
          controller.sendMouseClick(button.mouseButton);
        }
        break;
      case TouchButtonAction.joystick:
        // The stick acts while it is dragged; a tap does nothing.
        break;
    }
  }

  void _onStickDirection(TouchButtonSpec button, Offset delta, double radius) {
    final labels = button.stickLabels.isEmpty
        ? touchStickPalette
        : button.stickLabels;
    // Labels are ordered up, left, down, right.
    final up = labels.isNotEmpty ? labels[0] : '';
    final left = labels.length > 1 ? labels[1] : '';
    final down = labels.length > 2 ? labels[2] : '';
    final right = labels.length > 3 ? labels[3] : '';

    String? wanted;
    if (delta.distance < radius * 0.28) {
      wanted = null;
    } else if (delta.dx.abs() > delta.dy.abs()) {
      wanted = delta.dx > 0 ? right : left;
    } else {
      wanted = delta.dy > 0 ? down : up;
    }

    final wantedKey = wanted == null ? null : resolveTouchKey(wanted);
    if (wantedKey != null && _stickDown.contains(wantedKey)) return;

    _releaseStickKeys();
    if (wantedKey != null) {
      widget.controller.sendKey(wantedKey, true);
      _stickDown.add(wantedKey);
    }
  }

  void _moveButton(TouchButtonSpec button, Offset delta, Size area) {
    final next = button.copyWith(
      x: (button.x + delta.dx / math.max(1.0, area.width)).clamp(0.0, 1.0).toDouble(),
      y: (button.y + delta.dy / math.max(1.0, area.height)).clamp(0.0, 1.0).toDouble(),
    );
    final buttons = widget.buttons
        .map((b) => b.id == button.id ? next : b)
        .toList();
    widget.onButtonsChanged(buttons);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.buttons.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final area = Size(constraints.maxWidth, constraints.maxHeight);
        if (area.width <= 0 || area.height <= 0) return const SizedBox.shrink();
        final base = math.min(area.width, area.height);

        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final button in widget.buttons)
              _buildButton(context, button, area, base),
          ],
        );
      },
    );
  }

  Widget _buildButton(
    BuildContext context,
    TouchButtonSpec button,
    Size area,
    double base,
  ) {
    final diameter = button.size * base;
    final left = button.x * area.width - diameter / 2;
    final top = button.y * area.height - diameter / 2;

    if (button.action == TouchButtonAction.joystick) {
      return Positioned(
        left: left,
        top: top,
        width: diameter,
        height: diameter,
        child: _StickPad(
          button: button,
          diameter: diameter,
          editing: widget.editing,
          onDirection: (delta, radius) =>
              _onStickDirection(button, delta, radius),
          onRelease: _releaseStickKeys,
          onMove: (delta) => _moveButton(button, delta, area),
        ),
      );
    }

    return Positioned(
      left: left,
      top: top,
      width: diameter,
      height: diameter,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.editing ? null : () => _trigger(button),
        onPanUpdate: widget.editing
            ? (details) => _moveButton(button, details.delta, area)
            : null,
        child: _ButtonFace(
          label: button.label,
          opacity: button.opacity,
          editing: widget.editing,
          diameter: diameter,
        ),
      ),
    );
  }
}

class _ButtonFace extends StatelessWidget {
  const _ButtonFace({
    required this.label,
    required this.opacity,
    required this.editing,
    required this.diameter,
  });

  final String label;
  final double opacity;
  final bool editing;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final theme = OsmiumTheme.darkColors();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = isDark
        ? Colors.white.withValues(alpha: 0.16 * opacity)
        : Colors.black.withValues(alpha: 0.10 * opacity);
    final border = editing
        ? theme.primary.withValues(alpha: 0.9)
        : Colors.white.withValues(alpha: 0.35 * opacity);

    return Opacity(
      opacity: opacity.clamp(0.2, 1.0).toDouble(),
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: fill,
          border: Border.all(color: border, width: editing ? 2 : 1),
        ),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Text(
              label,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isDark ? Colors.white : Colors.black87,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StickPad extends StatefulWidget {
  const _StickPad({
    required this.button,
    required this.diameter,
    required this.editing,
    required this.onDirection,
    required this.onRelease,
    required this.onMove,
  });

  final TouchButtonSpec button;
  final double diameter;
  final bool editing;
  final void Function(Offset delta, double radius) onDirection;
  final VoidCallback onRelease;
  final void Function(Offset delta) onMove;

  @override
  State<_StickPad> createState() => _StickPadState();
}

class _StickPadState extends State<_StickPad> {
  Offset _knob = Offset.zero;

  void _update(Offset local) {
    final radius = widget.diameter / 2;
    var delta = local - Offset(radius, radius);
    final max = radius * 0.62;
    if (delta.distance > max) {
      delta = delta / delta.distance * max;
    }
    setState(() => _knob = delta);
    widget.onDirection(delta, max);
  }

  @override
  Widget build(BuildContext context) {
    final theme = OsmiumTheme.darkColors();
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: widget.editing
          ? null
          : (details) => _update(details.localPosition),
      onPanUpdate: widget.editing
          ? (details) => widget.onMove(details.delta)
          : (details) => _update(details.localPosition),
      onPanEnd: widget.editing ? null : (_) => widget.onRelease(),
      onTapCancel: widget.editing ? null : widget.onRelease,
      child: Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.08),
          border: Border.all(
            color: widget.editing
                ? theme.primary.withValues(alpha: 0.9)
                : Colors.white.withValues(alpha: 0.3),
            width: widget.editing ? 2 : 1,
          ),
        ),
        child: Align(
          alignment: Alignment(_knob.dx / (widget.diameter / 2), _knob.dy / (widget.diameter / 2)),
          child: Container(
            width: widget.diameter * 0.38,
            height: widget.diameter * 0.38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.35),
            ),
          ),
        ),
      ),
    );
  }
}
