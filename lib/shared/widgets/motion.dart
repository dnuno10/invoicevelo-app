import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared micro-animation building blocks.
///
/// Durations stay short (120–420 ms) and curves are ease-out, so motion feels
/// responsive rather than decorative. Everything respects the platform
/// "reduce motion" setting through [motionEnabled].
bool motionEnabled(BuildContext context) =>
    !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

/// Fades and slides its child in once, after `index * step` of delay.
/// Use it to cascade lists, grids and form fields.
class AppStaggered extends StatefulWidget {
  const AppStaggered({
    required this.child,
    this.index = 0,
    this.step = const Duration(milliseconds: 55),
    this.duration = const Duration(milliseconds: 420),
    this.offset = const Offset(0, 14),
    this.scaleFrom = 1,
    super.key,
  });

  final Widget child;
  final int index;
  final Duration step;
  final Duration duration;
  final Offset offset;
  final double scaleFrom;

  @override
  State<AppStaggered> createState() => _AppStaggeredState();
}

class _AppStaggeredState extends State<AppStaggered>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    final delay = widget.step * widget.index.clamp(0, 14);
    if (delay == Duration.zero) {
      _c.forward();
    } else {
      Future.delayed(delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!motionEnabled(context)) _c.value = 1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) {
        final v = _t.value;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: widget.offset * (1 - v),
            child: widget.scaleFrom == 1
                ? child
                : Transform.scale(
                    scale: widget.scaleFrom + (1 - widget.scaleFrom) * v,
                    child: child,
                  ),
          ),
        );
      },
    );
  }
}

/// Hover lift + press squish for any tappable surface.
class AppPressable extends StatefulWidget {
  const AppPressable({
    required this.child,
    this.onTap,
    this.lift = 3,
    this.hoverScale = 1.015,
    this.pressScale = 0.97,
    this.cursor,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double lift;
  final double hoverScale;
  final double pressScale;
  final MouseCursor? cursor;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final scale = _pressed
        ? widget.pressScale
        : _hovered
        ? widget.hoverScale
        : 1.0;
    return MouseRegion(
      cursor:
          widget.cursor ??
          (enabled ? SystemMouseCursors.click : MouseCursor.defer),
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: widget.onTap,
        child: AnimatedSlide(
          offset: Offset(0, _hovered && !_pressed ? -widget.lift / 200 : 0),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: AnimatedScale(
            scale: scale,
            duration: Duration(milliseconds: _pressed ? 90 : 240),
            curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Hover-only lift (no tap): for cards, tiles and rows that contain their own
/// buttons.
class AppHoverRise extends StatefulWidget {
  const AppHoverRise({
    required this.child,
    this.lift = 4,
    this.scale = 1.012,
    super.key,
  });

  final Widget child;
  final double lift;
  final double scale;

  @override
  State<AppHoverRise> createState() => _AppHoverRiseState();
}

class _AppHoverRiseState extends State<AppHoverRise> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _hovered ? 1 : 0),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: widget.child,
        builder: (context, t, child) => Transform.translate(
          offset: Offset(0, -widget.lift * t),
          child: Transform.scale(
            scale: 1 + (widget.scale - 1) * t,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Animates the first number inside [text] from 0 (or the previous value) to
/// its value, keeping the prefix/suffix and the original formatting
/// ("$12,480.00", "38.5%", "1,204").
class AnimatedNumberText extends StatelessWidget {
  const AnimatedNumberText(
    this.text, {
    required this.style,
    this.duration = const Duration(milliseconds: 900),
    super.key,
  });

  final String text;
  final TextStyle style;
  final Duration duration;

  static final _number = RegExp(r'-?[\d,]*\.?\d+');

  @override
  Widget build(BuildContext context) {
    final match = _number.firstMatch(text);
    if (match == null || !motionEnabled(context)) {
      return Text(text, style: style);
    }
    final raw = match.group(0)!;
    final target = double.tryParse(raw.replaceAll(',', ''));
    if (target == null) return Text(text, style: style);
    final decimals = raw.contains('.') ? raw.split('.').last.length : 0;
    final grouped = raw.contains(',');
    final prefix = text.substring(0, match.start);
    final suffix = text.substring(match.end);

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, _) {
        final number = _format(v, decimals, grouped);
        return Text('$prefix$number$suffix', style: style);
      },
    );
  }

  static String _format(double v, int decimals, bool grouped) {
    final negative = v < 0;
    final fixed = v.abs().toStringAsFixed(decimals);
    var intPart = fixed.split('.').first;
    final frac = decimals > 0 ? '.${fixed.split('.').last}' : '';
    if (grouped) {
      final buf = StringBuffer();
      for (var i = 0; i < intPart.length; i++) {
        if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
        buf.write(intPart[i]);
      }
      intPart = buf.toString();
    }
    return '${negative ? '-' : ''}$intPart$frac';
  }
}

/// Label + arrow; the arrow glides right while the parent button is hovered.
class AppArrowButton extends StatefulWidget {
  const AppArrowButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.height = 54,
    this.icon = Icons.arrow_forward_rounded,
    this.color,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final double height;
  final IconData icon;

  /// Background override (e.g. the primary color for upgrade buttons).
  final Color? color;

  @override
  State<AppArrowButton> createState() => _AppArrowButtonState();
}

class _AppArrowButtonState extends State<AppArrowButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.loading;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed && enabled ? 0.975 : 1,
          duration: Duration(milliseconds: _pressed ? 90 : 220),
          curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
          child: SizedBox(
            height: widget.height,
            child: ElevatedButton(
              onPressed: enabled ? widget.onPressed : null,
              style: widget.color == null
                  ? null
                  : ButtonStyle(
                      foregroundColor: const WidgetStatePropertyAll(
                        Colors.white,
                      ),
                      backgroundColor: WidgetStateProperty.resolveWith((s) {
                        final c = widget.color!;
                        if (s.contains(WidgetState.disabled)) {
                          return c.withValues(alpha: 0.45);
                        }
                        if (s.contains(WidgetState.hovered) ||
                            s.contains(WidgetState.pressed)) {
                          return Color.alphaBlend(
                            Colors.black.withValues(alpha: 0.10),
                            c,
                          );
                        }
                        return c;
                      }),
                    ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.85, end: 1.0).animate(a),
                    child: c,
                  ),
                ),
                child: widget.loading
                    ? const SizedBox(
                        key: ValueKey('loading'),
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : Row(
                        key: ValueKey(widget.label),
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              widget.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 10),
                          AnimatedSlide(
                            offset: Offset(_hovered && enabled ? 0.35 : 0, 0),
                            duration: const Duration(milliseconds: 260),
                            curve: Curves.easeOutBack,
                            child: Icon(widget.icon, size: 18),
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
}

/// Pops its child in with a slight overshoot every time [trigger] changes.
class AppPopIn extends StatelessWidget {
  const AppPopIn({
    required this.child,
    this.trigger,
    this.duration = const Duration(milliseconds: 380),
    super.key,
  });

  final Widget child;
  final Object? trigger;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      key: ValueKey(trigger),
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: Curves.elasticOut,
      child: child,
      builder: (context, t, child) => Transform.scale(
        scale: 0.6 + 0.4 * t,
        child: Opacity(opacity: t.clamp(0, 1), child: child),
      ),
    );
  }
}

/// Endless, very subtle float (empty-state illustrations, hero icons).
class AppFloat extends StatefulWidget {
  const AppFloat({
    required this.child,
    this.amplitude = 4,
    this.period = const Duration(milliseconds: 2600),
    super.key,
  });

  final Widget child;
  final double amplitude;
  final Duration period;

  @override
  State<AppFloat> createState() => _AppFloatState();
}

class _AppFloatState extends State<AppFloat>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionEnabled(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, math.sin(_c.value * 2 * math.pi) * widget.amplitude),
        child: child,
      ),
    );
  }
}

/// Small square dot that breathes (live / active indicators).
class AppPulseDot extends StatefulWidget {
  const AppPulseDot({required this.color, this.size = 9, super.key});

  final Color color;
  final double size;

  @override
  State<AppPulseDot> createState() => _AppPulseDotState();
}

class _AppPulseDotState extends State<AppPulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (motionEnabled(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 2,
      height: s * 2,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_c.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + s * t,
                height: s + s * t,
                decoration: BoxDecoration(
                  color: widget.color.withValues(alpha: 0.35 * (1 - t)),
                  borderRadius: BorderRadius.circular(s * 0.35),
                ),
              ),
              Container(
                width: s,
                height: s,
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
