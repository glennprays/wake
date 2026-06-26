/// Scan (QR) wake-proof challenge — occupies the dismiss-area seam of the
/// Dawn ringing screen when a group is configured with [WakeProofType.qr].
///
/// Shows a 184 px viewfinder with 4 corner-bracket overlays and an animated
/// scanline. The camera (via `mobile_scanner`) activates only after CAMERA
/// permission is granted; permission is requested lazily here — never at
/// install (build-spec §5, CLAUDE.md).
///
/// ## Scan model gap
/// TODO: wire [checkScanCode] once `AlarmGroup.scanCode: String?` is added to
/// the data model. Currently ANY successful scan dismisses the alarm — the
/// viewfinder detects a real QR/barcode and treats it as a pass. The stored
/// `scanCode` field will allow per-group code matching once that field lands.
///
/// ## Simulate tap
/// Tapping anywhere inside the viewfinder area (identified by
/// [Key]`('scan_viewfinder')`) triggers the success path directly — shows the
/// "✓ verified" overlay for 650 ms then calls [onStop]. This is the test and
/// demo path on a host machine without a camera.
///
/// ## Reduced motion
/// Under [MediaQueryData.disableAnimations] the scanline is rendered static
/// (pinned at 50% of the viewfinder height) rather than animated.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wake/state/ringing_controller.dart';
import 'package:wake/theme/tokens.dart' as tok;

// ─── On-dawn text palette (DESIGN_BRIEF §1 "on-dawn text") ───────────────────

const Color _onDawnEyebrow = Color.fromARGB(209, 255, 246, 239); // .82
const Color _onDawnBody = Color.fromARGB(184, 255, 246, 239); // .72
const Color _onDawnHint = Color.fromARGB(128, 255, 246, 239); // .50

/// Scanline glow color — warm-white at half opacity.
const Color _scanlineGlow = Color.fromARGB(127, 255, 246, 239);

// ─── ScanChallengeArea ────────────────────────────────────────────────────────

/// Seam-contract widget: QR viewfinder + camera permission + simulate tap.
///
/// [onStop] is called once the verified overlay completes (~650 ms after
/// a successful scan or simulate tap).
/// [onSnooze] is called when SNOOZE N is tapped.
class ScanChallengeArea extends StatefulWidget {
  const ScanChallengeArea({
    super.key,
    required this.session,
    required this.onStop,
    required this.onSnooze,
  });

  final RingingSession session;

  /// Called after the ✓ verified overlay completes.
  final VoidCallback onStop;

  /// Called when SNOOZE N is tapped.
  final VoidCallback onSnooze;

  @override
  State<ScanChallengeArea> createState() => _ScanChallengeAreaState();
}

class _ScanChallengeAreaState extends State<ScanChallengeArea>
    with SingleTickerProviderStateMixin {
  bool _cameraGranted = false;
  bool _verified = false;
  bool _stopScheduled = false;

  /// Scanline animation: 0.0 (top) → 1.0 (bottom), reversed, repeating.
  late final AnimationController _scanCtrl;
  MobileScannerController? _cameraCtrl;

  @override
  void initState() {
    super.initState();
    _scanCtrl = AnimationController(
      vsync: this,
      duration: tok.scanlineDuration,
    );
    _checkCameraPermission();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Start the scanline animation once. Guard prevents re-start on re-entry.
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (!reducedMotion && !_scanCtrl.isAnimating && !_verified) {
      _scanCtrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _scanCtrl.dispose();
    _cameraCtrl?.dispose();
    super.dispose();
  }

  // ─── Camera permission ──────────────────────────────────────────────────

  /// Reads the current CAMERA status silently — no prompt.
  ///
  /// On the test host the platform channel is unavailable; errors are swallowed
  /// and the widget stays in "no-camera" state, keeping simulate-tap operative.
  Future<void> _checkCameraPermission() async {
    try {
      final status = await Permission.camera.status;
      if (mounted && status.isGranted) _enableCamera();
    } catch (_) {/* channel unavailable on test host */}
  }

  /// Prompts the user for CAMERA permission (lazily, first time only).
  Future<void> _requestCameraPermission() async {
    try {
      final status = await Permission.camera.request();
      if (mounted && status.isGranted) _enableCamera();
    } catch (_) {/* test host */}
  }

  void _enableCamera() {
    if (_cameraCtrl != null) return;
    setState(() {
      _cameraGranted = true;
      _cameraCtrl = MobileScannerController();
    });
  }

  // ─── Scan / simulate success ─────────────────────────────────────────────

  void _onBarcodeDetected(BarcodeCapture capture) {
    if (_stopScheduled || _verified) return;
    // TODO: once `AlarmGroup.scanCode: String?` lands, match with:
    //   checkScanCode(widget.session.group.scanCode ?? '', scanned)
    _triggerSuccess();
  }

  void _triggerSuccess() {
    if (_stopScheduled) return;
    _stopScheduled = true;
    _scanCtrl.stop();
    setState(() => _verified = true);
    Future<void>.delayed(const Duration(milliseconds: 650)).then((_) {
      if (mounted) widget.onStop();
    });
  }

  // ─── Build ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final snoozeMinutes = widget.session.group.snoozeDuration.inMinutes;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // ── Eyebrow ───────────────────────────────────────────────────────
        Text(
          'Scan your code to stop',
          textAlign: TextAlign.center,
          style: tok.sectionHeader(size: 11, color: _onDawnEyebrow),
        ),
        const SizedBox(height: 16),
        // ── Viewfinder — tap triggers simulate ────────────────────────────
        Center(
          child: GestureDetector(
            key: const Key('scan_viewfinder'),
            onTap: _triggerSuccess,
            behavior: HitTestBehavior.opaque,
            child: _Viewfinder(
              size: 184,
              cameraCtrl: _verified ? null : _cameraCtrl,
              onBarcodeDetected: _onBarcodeDetected,
              scanCtrl: reducedMotion ? null : _scanCtrl,
              verified: _verified,
            ),
          ),
        ),
        const SizedBox(height: 8),
        // ── Camera-enable link (shown only when permission not yet granted) ──
        if (!_cameraGranted && !_verified)
          GestureDetector(
            onTap: _requestCameraPermission,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'Enable camera ›',
                textAlign: TextAlign.center,
                style: tok.captionStyle(color: _onDawnBody),
              ),
            ),
          ),
        // ── Simulate hint ─────────────────────────────────────────────────
        Text(
          'tap viewfinder to simulate',
          textAlign: TextAlign.center,
          style: tok.captionStyle(color: _onDawnHint),
        ),
        const SizedBox(height: 16),
        // ── SNOOZE (always reachable) ─────────────────────────────────────
        SizedBox(
          height: 56,
          child: OutlinedButton(
            onPressed: widget.onSnooze,
            style: OutlinedButton.styleFrom(
              foregroundColor: tok.onDawnWarm,
              side: const BorderSide(color: tok.border16, width: 1.5),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(tok.radius11)),
              ),
              backgroundColor: Colors.transparent,
              elevation: 0,
              shadowColor: Colors.transparent,
            ),
            child: Text(
              'SNOOZE $snoozeMinutes',
              style: tok.buttonStyle(size: 13, color: tok.onDawnWarm).copyWith(
                letterSpacing: 13 * tok.lsArmedOff,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Viewfinder ───────────────────────────────────────────────────────────────

/// 184 × 184 px viewfinder: camera or dark placeholder + 4 corner brackets +
/// scanline + verified overlay.
///
/// Has no inner GestureDetectors — the parent [GestureDetector] with
/// [Key]`('scan_viewfinder')` handles ALL taps (including simulate).
class _Viewfinder extends StatelessWidget {
  const _Viewfinder({
    required this.size,
    required this.cameraCtrl,
    required this.onBarcodeDetected,
    required this.scanCtrl,
    required this.verified,
  });

  final double size;
  final MobileScannerController? cameraCtrl;
  final void Function(BarcodeCapture) onBarcodeDetected;

  /// Null when reduced-motion is active → scanline rendered static.
  final AnimationController? scanCtrl;

  final bool verified;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(tok.radius14),
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // ── Camera or dark placeholder ────────────────────────────────
            if (cameraCtrl != null)
              MobileScanner(
                controller: cameraCtrl!,
                onDetect: onBarcodeDetected,
              )
            else
              Container(color: tok.scrimScan),
            // ── Scanline ──────────────────────────────────────────────────
            if (!verified) _ScanLine(ctrl: scanCtrl, viewfinderSize: size),
            // ── Corner brackets ───────────────────────────────────────────
            if (!verified)
              CustomPaint(
                size: Size(size, size),
                painter: const _BracketPainter(),
              ),
            // ── Verified overlay ──────────────────────────────────────────
            if (verified) const _VerifiedOverlay(),
          ],
        ),
      ),
    );
  }
}

// ─── Scanline ─────────────────────────────────────────────────────────────────

/// Animated horizontal scanline that travels from top to bottom of the
/// viewfinder and back (DESIGN_BRIEF §4 `scanline` — 2.2 s ease-in-out ∞).
///
/// When [ctrl] is null (reduced motion), the line is pinned at 50% height.
class _ScanLine extends StatelessWidget {
  const _ScanLine({required this.ctrl, required this.viewfinderSize});

  final AnimationController? ctrl;
  final double viewfinderSize;

  @override
  Widget build(BuildContext context) {
    final line = Container(
      height: 2,
      decoration: BoxDecoration(
        color: tok.onDawnWarm,
        borderRadius: BorderRadius.circular(tok.radius2),
        boxShadow: const [
          BoxShadow(color: _scanlineGlow, blurRadius: 8, spreadRadius: 2),
        ],
      ),
    );

    final c = ctrl;
    if (c == null) {
      return Positioned(
        top: viewfinderSize * 0.5,
        left: 0,
        right: 0,
        child: line,
      );
    }

    return AnimatedBuilder(
      animation: c,
      builder: (_, child) {
        final topOffset = c.value * (viewfinderSize - 2);
        return Positioned(top: topOffset, left: 0, right: 0, child: child!);
      },
      child: line,
    );
  }
}

// ─── Corner brackets ──────────────────────────────────────────────────────────

/// Draws four L-shaped corner brackets in [tok.onDawnWarm] (DESIGN_BRIEF §6).
///
/// Each bracket arm is 20 px long × 2 px wide.
class _BracketPainter extends CustomPainter {
  const _BracketPainter();

  static const double _arm = 20.0;
  static const double _stroke = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = tok.onDawnWarm
      ..strokeWidth = _stroke
      ..strokeCap = StrokeCap.square
      ..style = PaintingStyle.stroke;

    final w = size.width;
    final h = size.height;

    canvas
      // Top-left
      ..drawLine(Offset.zero, const Offset(_arm, 0), paint)
      ..drawLine(Offset.zero, const Offset(0, _arm), paint)
      // Top-right
      ..drawLine(Offset(w, 0), Offset(w - _arm, 0), paint)
      ..drawLine(Offset(w, 0), Offset(w, _arm), paint)
      // Bottom-left
      ..drawLine(Offset(0, h), Offset(_arm, h), paint)
      ..drawLine(Offset(0, h), Offset(0, h - _arm), paint)
      // Bottom-right
      ..drawLine(Offset(w, h), Offset(w - _arm, h), paint)
      ..drawLine(Offset(w, h), Offset(w, h - _arm), paint);
  }

  @override
  bool shouldRepaint(_BracketPainter old) => false;
}

// ─── Verified overlay ─────────────────────────────────────────────────────────

/// Semi-transparent overlay shown for ~650 ms after a successful scan.
///
/// Scrim: [tok.scrimVerified] (`rgba(0,0,0,.42)`) + centered "✓ verified".
class _VerifiedOverlay extends StatelessWidget {
  const _VerifiedOverlay();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: tok.scrimVerified,
      alignment: Alignment.center,
      child: Text(
        '✓ verified',
        style: tok.titleStyle(size: 16, color: tok.onDawnWarm),
      ),
    );
  }
}
