import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/osmium_constants.dart';
import '../../../core/constants/osmium_strings.dart';
import '../../../core/models/osmium_settings.dart';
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
    this.gameMode = false,
    this.displayMode = DisplayMode.fit,
    this.devicePixelRatio = 1.0,
    this.sensitivity = 1.0,
    this.onEditButton,
    this.onApply,
  });

  final RemoteSessionController controller;
  final List<TouchButtonSpec> buttons;
  final bool editing;
  final ValueChanged<List<TouchButtonSpec>> onButtonsChanged;
  final bool enabled;

  /// Long press in edit mode opens the single-button editor.
  final ValueChanged<TouchButtonSpec>? onEditButton;

  /// Floating Apply button in edit mode: commits staged edits and exits.
  final VoidCallback? onApply;

  /// In game mode the free side of the screen steers with a drag (relative
  /// mouse movement) and sends a left click when tapped.
  final bool gameMode;
  final DisplayMode displayMode;
  final double devicePixelRatio;

  /// Multiplier for the right-finger look movement.
  final double sensitivity;

  @override
  State<TouchKeyOverlay> createState() => _TouchKeyOverlayState();
}

class _TouchKeyOverlayState extends State<TouchKeyOverlay> {
  /// Keys the virtual stick currently holds down.
  final Set<WinKeySpec> _stickDown = {};

  /// Button being dragged. Kept locally so a pan only rebuilds this overlay;
  /// persisting on every frame was writing SharedPreferences at 60 fps and
  /// made dragging feel heavily damped.
  TouchButtonSpec? _draggingButton;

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

    // Eight directions: a stick that only does up/down/left/right feels broken
    // in games, and a diagonal is two keys held at the same time.
    final wanted = <String>{};
    if (delta.distance >= radius * 0.22) {
      final angle = math.atan2(delta.dy, delta.dx);
      // 0 = right, 1 = down-right, 2 = down, ... 7 = up-right.
      final sector = (angle / (math.pi / 4)).round() % 8;
      switch (sector) {
        case 0:
          wanted.add(right);
          break;
        case 1:
          wanted.addAll([right, down]);
          break;
        case 2:
          wanted.add(down);
          break;
        case 3:
          wanted.addAll([left, down]);
          break;
        case 4:
          wanted.add(left);
          break;
        case 5:
          wanted.addAll([left, up]);
          break;
        case 6:
          wanted.add(up);
          break;
        case 7:
          wanted.addAll([right, up]);
          break;
      }
    }

    final wantedKeys = <WinKeySpec>{};
    for (final label in wanted) {
      final spec = resolveTouchKey(label);
      if (spec != null) wantedKeys.add(spec);
    }

    // Release only the directions that changed, so no key flickers.
    for (final key in _stickDown.toList()) {
      if (!wantedKeys.contains(key)) {
        widget.controller.sendKey(key, false);
        _stickDown.remove(key);
      }
    }
    for (final key in wantedKeys) {
      if (!_stickDown.contains(key)) {
        widget.controller.sendKey(key, true);
        _stickDown.add(key);
      }
    }
  }

  void _beginMove(TouchButtonSpec button) {
    if (_draggingButton?.id != button.id) {
      setState(() => _draggingButton = button);
    }
  }

  void _updateMove(Offset delta, Size area) {
    final current = _draggingButton;
    if (current == null) return;
    setState(() {
      _draggingButton = current.copyWith(
        x: (current.x + delta.dx / math.max(1.0, area.width))
            .clamp(0.0, 1.0)
            .toDouble(),
        y: (current.y + delta.dy / math.max(1.0, area.height))
            .clamp(0.0, 1.0)
            .toDouble(),
      );
    });
  }

  void _endMove() {
    final dropped = _draggingButton;
    if (dropped == null) return;
    setState(() => _draggingButton = null);
    final buttons = widget.buttons
        .map((b) => b.id == dropped.id ? dropped : b)
        .toList();
    widget.onButtonsChanged(buttons);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();
    if (widget.buttons.isEmpty && !widget.gameMode) {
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
            // The look/click pad sits below the virtual buttons so a stick on
            // the left and aiming on the right can be used at the same time.
            if (widget.gameMode && !widget.editing)
              Positioned.fill(
                child: _AimPad(
                  controller: widget.controller,
                  displayMode: widget.displayMode,
                  devicePixelRatio: widget.devicePixelRatio,
                  sensitivity: widget.sensitivity,
                ),
              ),
            for (final button in widget.buttons)
              _buildButton(context, _displayButton(button), area, base),
            // Explicit commit: edits stay staged until this button is tapped.
            if (widget.editing && widget.onApply != null)
              Positioned(
                top: 12,
                left: 0,
                right: 0,
                child: Center(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check, size: 18),
                    label: Text(OsmiumStrings.apply),
                    style: FilledButton.styleFrom(
                      backgroundColor: OsmiumColors.accentOnGlass,
                      foregroundColor: Colors.black,
                      minimumSize: const Size(0, 40),
                    ),
                    onPressed: widget.onApply,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  TouchButtonSpec _displayButton(TouchButtonSpec button) =>
      _draggingButton?.id == button.id ? _draggingButton! : button;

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
          onBeginMove: () => _beginMove(button),
          onMove: (delta) => _updateMove(delta, area),
          onEndMove: _endMove,
          onLongPress: () => widget.onEditButton?.call(button),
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
          onLongPress: () => widget.onEditButton?.call(button),
          onPanStart: widget.editing ? (_) => _beginMove(button) : null,
          onPanUpdate: widget.editing
              ? (details) => _updateMove(details.delta, area)
              : null,
          onPanEnd: widget.editing ? (_) => _endMove() : null,
          onPanCancel: widget.editing ? _endMove : null,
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
    // The session surface is always dark, regardless of the app theme.
    final fill = OsmiumColors.sessionGlassFill;
    final border = editing
        ? OsmiumColors.accentOnGlass.withValues(alpha: 0.9)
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
                color: Colors.white,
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
    this.onBeginMove,
    this.onEndMove,
    this.onLongPress,
  });

  final TouchButtonSpec button;
  final double diameter;
  final bool editing;
  final void Function(Offset delta, double radius) onDirection;
  final VoidCallback onRelease;
  final void Function(Offset delta) onMove;
  final VoidCallback? onBeginMove;
  final VoidCallback? onEndMove;
  final VoidCallback? onLongPress;

  @override
  State<_StickPad> createState() => _StickPadState();
}

class _StickPadState extends State<_StickPad> {
  Offset _knob = Offset.zero;

  void _reset() {
    if (_knob != Offset.zero) setState(() => _knob = Offset.zero);
    widget.onRelease();
  }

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
    final accent = OsmiumColors.accentOnGlass;
    final active = _knob.distance > 0.5;
    final radius = widget.diameter / 2;
    final knobSize = widget.diameter * 0.38;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: widget.onLongPress,
      onPanStart: widget.editing
          ? (_) => widget.onBeginMove?.call()
          : (details) => _update(details.localPosition),
      onPanUpdate: widget.editing
          ? (details) => widget.onMove(details.delta)
          : (details) => _update(details.localPosition),
      onPanEnd: widget.editing
          ? (_) => widget.onEndMove?.call()
          : (_) => _reset(),
      onPanCancel:
          widget.editing ? () => widget.onEndMove?.call() : _reset,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 90),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: OsmiumColors.sessionGlassFill,
          border: Border.all(
            color: widget.editing || active
                ? accent.withValues(alpha: 0.9)
                : Colors.white.withValues(alpha: 0.28),
            width: widget.editing || active ? 2 : 1.2,
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Rest position of the stick.
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.3),
              ),
            ),
            Positioned(
              left: radius + _knob.dx - knobSize / 2,
              top: radius + _knob.dy - knobSize / 2,
              child: Container(
                width: knobSize,
                height: knobSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: active
                      ? accent.withValues(alpha: 0.85)
                      : Colors.white.withValues(alpha: 0.22),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.55),
                    width: 1,
                  ),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: accent.withValues(alpha: 0.45),
                            blurRadius: 10,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// The free-hand side of the screen in game mode: dragging turns the host
/// cursor (relative mouse deltas, like a mouse-look pad) and tapping clicks the
/// point under the finger.
class _AimPad extends StatelessWidget {
  const _AimPad({
    required this.controller,
    required this.displayMode,
    required this.devicePixelRatio,
    required this.sensitivity,
  });

  final RemoteSessionController controller;
  final DisplayMode displayMode;
  final double devicePixelRatio;
  final double sensitivity;

  Rect _videoRect(Size area) {
    final stats = controller.stats;
    final host = controller.hostStatus;
    final vw = (stats.videoWidth > 0 ? stats.videoWidth : host.streamWidth)
        .toDouble();
    final vh = (stats.videoHeight > 0 ? stats.videoHeight : host.streamHeight)
        .toDouble();
    if (vw <= 0 || vh <= 0) return Offset.zero & area;

    switch (displayMode) {
      case DisplayMode.stretch:
        return Offset.zero & area;
      case DisplayMode.original:
        final dpr = devicePixelRatio > 0 ? devicePixelRatio : 1.0;
        return Rect.fromCenter(
          center: Offset(area.width / 2, area.height / 2),
          width: vw / dpr,
          height: vh / dpr,
        );
      case DisplayMode.fit:
        final aspect = vw / vh;
        final viewAspect = area.width / math.max(1.0, area.height);
        if (viewAspect > aspect) {
          final w = area.height * aspect;
          return Rect.fromCenter(
            center: Offset(area.width / 2, area.height / 2),
            width: w,
            height: area.height,
          );
        }
        final h = area.width / aspect;
        return Rect.fromCenter(
          center: Offset(area.width / 2, area.height / 2),
          width: area.width,
          height: h,
        );
    }
  }

  void _turn(Offset delta) {
    final gain = (sensitivity > 0 ? sensitivity : 1.0) * 1.6;
    controller.sendRelativeMouse(delta.dx * gain, delta.dy * gain);
  }

  void _click(Offset local, Size area) {
    final rect = _videoRect(area);
    final nx = ((local.dx - rect.left) / math.max(1.0, rect.width))
        .clamp(0.0, 1.0)
        .toDouble();
    final ny = ((local.dy - rect.top) / math.max(1.0, rect.height))
        .clamp(0.0, 1.0)
        .toDouble();
    controller.sendAbsoluteMouse(nx, ny);
    controller.sendMouseClick(1);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final area = Size(constraints.maxWidth, constraints.maxHeight);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) => _turn(details.delta),
          onTapUp: (details) => _click(details.localPosition, area),
        );
      },
    );
  }
}
