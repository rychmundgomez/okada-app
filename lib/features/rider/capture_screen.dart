import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/ui.dart';
import 'rider_repository.dart';

/// Takes or picks the photo of one document and uploads it.
/// Returns true when it was saved.
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({super.key, required this.type});
  final String type;

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  static const _panel = Color(0xFF2B3B32);

  XFile? _file;
  Uint8List? _bytes;
  bool _busy = false;
  String? _error;

  bool get _selfie => widget.type == 'photo';

  Future<void> _pick(ImageSource source) async {
    setState(() => _error = null);
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 80,
        preferredCameraDevice: _selfie ? CameraDevice.front : CameraDevice.rear,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (mounted) {
        setState(() {
          _file = file;
          _bytes = bytes;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open it. Allow access to the camera and photos.');
    }
  }

  Future<void> _use() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await RiderRepository().uploadDocument(widget.type, _file!);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not send the photo. Check your network and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kLightStatusBar,
      child: Scaffold(
        backgroundColor: OkadaColors.ink,
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TopBar(title: docLabels[widget.type], close: true, color: OkadaColors.white),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(kButtonRadius),
                  child: ColoredBox(
                    color: _panel,
                    child: Stack(fit: StackFit.expand, children: [
                      if (bytes != null)
                        Padding(padding: const EdgeInsets.all(14), child: Image.memory(bytes, fit: BoxFit.contain))
                      else
                        Center(child: AppIcon(docIcons[widget.type]!, size: 72, color: OkadaColors.travelled)),
                      const Padding(padding: EdgeInsets.all(14), child: CustomPaint(painter: _CornersPainter())),
                    ]),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 0),
              child: Text(
                _error ??
                    (bytes != null
                        ? 'Can you read every word?'
                        : _selfie
                            ? 'Look at the camera in good light. No helmet, no sunglasses.'
                            : 'Fit all four corners. The expiry date must be readable.'),
                textAlign: TextAlign.center,
                style: archivo(16, weight: _error == null ? 400 : 600, color: OkadaColors.white, height: 1.45),
              ),
            ),
            if (bytes == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 34),
                child: Row(children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: 'Choose from your photos',
                        constraints: const BoxConstraints(minWidth: 60, minHeight: 60),
                        icon: const AppIcon('image', color: OkadaColors.white, size: 28),
                        onPressed: () => _pick(ImageSource.gallery),
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Take photo',
                    child: InkResponse(
                      radius: 52,
                      onTap: () => _pick(ImageSource.camera),
                      child: Container(
                        width: 92,
                        height: 92,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: OkadaColors.white, width: 4),
                        ),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(shape: BoxShape.circle, color: OkadaColors.white),
                          child: Center(child: AppIcon('camera', color: OkadaColors.ink, size: 28)),
                        ),
                      ),
                    ),
                  ),
                  const Expanded(child: SizedBox.shrink()),
                ]),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AppButton('Use this photo', kind: ButtonKind.white, busy: _busy, onPressed: _use),
                  const SizedBox(height: 10),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: OkadaColors.white,
                      minimumSize: const Size(48, 54),
                      textStyle: OkadaText.button,
                    ),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _file = null;
                              _bytes = null;
                              _error = null;
                            }),
                    child: const Text('Take new photo'),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

class _CornersPainter extends CustomPainter {
  const _CornersPainter();

  @override
  void paint(Canvas canvas, Size s) {
    const l = 38.0;
    final p = Paint()
      ..color = OkadaColors.reflective
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4;
    canvas.drawPath(
      Path()
        ..moveTo(0, l)
        ..lineTo(0, 0)
        ..lineTo(l, 0)
        ..moveTo(s.width - l, 0)
        ..lineTo(s.width, 0)
        ..lineTo(s.width, l)
        ..moveTo(s.width, s.height - l)
        ..lineTo(s.width, s.height)
        ..lineTo(s.width - l, s.height)
        ..moveTo(l, s.height)
        ..lineTo(0, s.height)
        ..lineTo(0, s.height - l),
      p,
    );
  }

  @override
  bool shouldRepaint(_CornersPainter old) => false;
}
