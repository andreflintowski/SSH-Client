import 'package:flutter/material.dart';

class HostAction extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool inline;

  const HostAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.inline = false,
  });

  @override
  State<HostAction> createState() => _HostActionState();
}

class _HostActionState extends State<HostAction> {
  final states = WidgetStatesController();

  @override
  void dispose() {
    states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final content = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(widget.icon, size: 20),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            widget.label,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
        ),
      ],
    );
    if (widget.inline) {
      return TextButton(
        style: TextButton.styleFrom(
          foregroundColor: scheme.onSurface,
          overlayColor: scheme.onSurface,
          minimumSize: const Size.fromHeight(58),
          shape: const RoundedRectangleBorder(),
          splashFactory: NoSplash.splashFactory,
          animationDuration: reduce
              ? Duration.zero
              : const Duration(milliseconds: 150),
        ),
        onPressed: widget.onPressed,
        child: content,
      );
    }
    return ValueListenableBuilder<Set<WidgetState>>(
      valueListenable: states,
      builder: (context, value, child) {
        final down = value.contains(WidgetState.pressed);
        return AnimatedScale(
          scale: down && !reduce ? 0.97 : 1,
          duration: reduce
              ? Duration.zero
              : Duration(milliseconds: down ? 80 : 180),
          curve: Curves.easeOutCubic,
          child: child,
        );
      },
      child: FilledButton(
        statesController: states,
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          splashFactory: NoSplash.splashFactory,
        ),
        onPressed: widget.onPressed,
        child: content,
      ),
    );
  }
}
