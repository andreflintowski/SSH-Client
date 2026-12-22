import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The program is shared. Each surface owns its uniforms and only ticks on input.
class MetalButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool titanium;
  const MetalButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.titanium = false,
  });
  @override
  State<MetalButton> createState() => _MetalButtonState();
}

class _MetalButtonState extends State<MetalButton>
    with TickerProviderStateMixin {
  static final _program = ui.FragmentProgram.fromAsset('shaders/metal.frag');
  ui.FragmentShader? shader;
  late final wave = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1120),
    value: 1,
  );
  late final heat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  Offset point = Offset.zero, origin = Offset.zero;
  bool pressed = false;
  bool get reduce => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _program.then(
      (program) {
        if (mounted) setState(() => shader = program.fragmentShader());
      },
      onError: (Object error) {
        debugPrint('Using static metal finish');
      },
    );
  }

  void move(Offset p) {
    if (reduce) return;
    final size = context.size!;
    setState(() => point = (p - size.center(Offset.zero)) * (2 / size.height));
    heat.forward();
  }

  void release() {
    if (pressed) setState(() => pressed = false);
    heat.reverse();
  }

  @override
  void dispose() {
    wave.dispose();
    heat.dispose();
    shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.titanium;
    final color = dark ? Colors.white : const Color(0xff101117);
    return RepaintBoundary(
      child: MouseRegion(
        onHover: (e) => move(e.localPosition),
        onExit: (_) => release(),
        child: Listener(
          onPointerDown: (e) {
            move(e.localPosition);
            if (!reduce) {
              origin = point;
              wave.forward(from: 0);
            }
            setState(() => pressed = true);
          },
          onPointerMove: (e) => move(e.localPosition),
          onPointerUp: (_) => release(),
          onPointerCancel: (_) => release(),
          child: AnimatedScale(
            scale: pressed && !reduce ? 0.95 : 1,
            duration: reduce
                ? Duration.zero
                : Duration(milliseconds: pressed ? 90 : 320),
            curve: pressed ? Curves.easeOut : Curves.easeOutBack,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(100),
              child: AnimatedBuilder(
                animation: Listenable.merge([wave, heat]),
                builder: (_, child) => CustomPaint(
                  painter: _MetalPaint(
                    shader,
                    dark,
                    point,
                    origin,
                    reduce ? 1.12 : wave.value * 1.12,
                    reduce ? 0 : heat.value,
                  ),
                  child: child,
                ),
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: color,
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    splashFactory: NoSplash.splashFactory,
                  ),
                  onPressed: widget.onPressed,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(widget.icon, size: 20, color: color),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          widget.label,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            shadows: [
                              Shadow(
                                color: dark ? Colors.black87 : Colors.white70,
                                blurRadius: 3,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetalPaint extends CustomPainter {
  final ui.FragmentShader? shader;
  final bool dark;
  final Offset point, origin;
  final double time, heat;
  _MetalPaint(
    this.shader,
    this.dark,
    this.point,
    this.origin,
    this.time,
    this.heat,
  );
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final effect = shader;
    if (effect != null) {
      final values = <double>[
        size.width,
        size.height,
        point.dx,
        point.dy,
        origin.dx,
        origin.dy,
        time,
        heat,
        dark ? 1 : 0,
      ];
      for (int i = 0; i < values.length; i++) {
        effect.setFloat(i, values[i]);
      }
    }
    final fallback = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [Color(0xff666a74), Color(0xff1d1e23), Color(0xff454752)]
          : const [Color(0xffb7bbc6), Color(0xfffafafa), Color(0xffb8bac5)],
    );
    canvas.drawRect(
      rect,
      Paint()..shader = effect ?? fallback.createShader(rect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(.6), const Radius.circular(100)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white70, Colors.white12, Colors.black45],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_MetalPaint old) =>
      shader != old.shader ||
      time != old.time ||
      heat != old.heat ||
      point != old.point ||
      dark != old.dark;
}
