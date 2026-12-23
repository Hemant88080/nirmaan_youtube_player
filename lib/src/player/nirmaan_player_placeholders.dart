// lib/src/player/nirmaan_player_placeholders.dart
//
// Flutter-side surfaces shown instead of the WebView: the loading state while
// the local server starts, and the message box used for errors and for
// unsupported platforms.
//
// Everything here is built on `package:flutter/widgets.dart` only. The package
// deliberately does not depend on Material:
//
//   • `package:flutter/material.dart` was deprecated after Flutter 3.47 in
//     favour of the standalone `material_ui` package. Depending on that would
//     add a dependency and force a Flutter SDK floor on every consumer.
//   • A video player has no business dragging Material into an app that uses
//     Cupertino or its own design system.
//
// So `CircularProgressIndicator` and `Colors` are replaced by the spinner and
// constants below. Keep new player chrome Material-free for the same reasons.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Backdrop behind the player surfaces.
const Color kNirmaanPlayerBackground = Color(0xFF000000);

/// Text and spinner colour on that backdrop.
const Color kNirmaanPlayerForeground = Color(0xFFFFFFFF);

/// Full-bleed black surface with a centred message.
///
/// Used for load failures and for platforms the player cannot run on.
class NirmaanPlayerMessage extends StatelessWidget {
  const NirmaanPlayerMessage(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: kNirmaanPlayerBackground,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: kNirmaanPlayerForeground,
              fontSize: 14,
              height: 1.4,
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown while the local HTTP server binds and the WebView is created.
class NirmaanPlayerLoading extends StatelessWidget {
  const NirmaanPlayerLoading({super.key});

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: kNirmaanPlayerBackground,
      child: Center(child: NirmaanLoadingSpinner()),
    );
  }
}

/// A Material-free indeterminate spinner.
///
/// Stands in for `CircularProgressIndicator`, which lives in Material.
class NirmaanLoadingSpinner extends StatefulWidget {
  const NirmaanLoadingSpinner({
    super.key,
    this.size = 36,
    this.color = kNirmaanPlayerForeground,
    this.strokeWidth = 3,
  });

  final double size;
  final Color color;
  final double strokeWidth;

  @override
  State<NirmaanLoadingSpinner> createState() => _NirmaanLoadingSpinnerState();
}

class _NirmaanLoadingSpinnerState extends State<NirmaanLoadingSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(
      turns: _controller,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _SpinnerArcPainter(
            color: widget.color,
            strokeWidth: widget.strokeWidth,
          ),
        ),
      ),
    );
  }
}

class _SpinnerArcPainter extends CustomPainter {
  const _SpinnerArcPainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // A partial arc, so the rotation is visible on a plain colour.
    canvas.drawArc(
      (Offset.zero & size).deflate(strokeWidth / 2),
      0,
      math.pi * 1.4,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_SpinnerArcPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}
