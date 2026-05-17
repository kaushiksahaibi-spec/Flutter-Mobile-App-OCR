import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';

/// Maps [DeviceOrientation] to rotation compensation (degrees), ML Kit example convention.
final Map<DeviceOrientation, int> kMlKitDeviceOrientationDegrees = {
  DeviceOrientation.portraitUp: 0,
  DeviceOrientation.landscapeLeft: 90,
  DeviceOrientation.portraitDown: 180,
  DeviceOrientation.landscapeRight: 270,
};

/// Builds an [InputImage] from a streaming [CameraImage].
///
/// Pass **[CameraController.imageFormatGroup] = [ImageFormatGroup.nv21]** on Android.
///
/// **CameraX quirk:** With NV21 streaming, frames often report [ImageFormatGroup.yuv420] /
/// `yuv_420_888` while the single-plane buffer is already NV21. ML Kit Android only accepts
/// NV21/YV12 byte buffers—so when the controller is configured for NV21 we **force**
/// [InputImageFormat.nv21] metadata.
///
/// Copies pixel bytes so async OCR does not read buffers reused by the next camera frame.
InputImage? mlKitInputFromCameraImage(
  CameraImage image,
  CameraController controller,
) {
  if (image.planes.isEmpty) {
    return null;
  }

  final camDesc = controller.description;
  final sensorOrientation = camDesc.sensorOrientation;

  late final InputImageRotation rotation;
  if (Platform.isIOS) {
    rotation = InputImageRotationValue.fromRawValue(sensorOrientation) ??
        InputImageRotation.rotation0deg;
  } else if (Platform.isAndroid) {
    var rotationCompensation =
        kMlKitDeviceOrientationDegrees[controller.value.deviceOrientation] ?? 0;
    if (camDesc.lensDirection == CameraLensDirection.front) {
      rotationCompensation = (sensorOrientation + rotationCompensation) % 360;
    } else {
      rotationCompensation =
          (sensorOrientation - rotationCompensation + 360) % 360;
    }
    rotation = InputImageRotationValue.fromRawValue(rotationCompensation) ??
        InputImageRotation.rotation0deg;
  } else {
    rotation = InputImageRotation.rotation0deg;
  }

  late final InputImageFormat mlFormat;
  if (Platform.isIOS) {
    final rawFmt = InputImageFormatValue.fromRawValue(image.format.raw);
    if (rawFmt != InputImageFormat.bgra8888 || image.planes.length != 1) {
      return null;
    }
    mlFormat = InputImageFormat.bgra8888;
  } else if (Platform.isAndroid) {
    final configuredNv21 = controller.imageFormatGroup == ImageFormatGroup.nv21;
    final rawFmt = InputImageFormatValue.fromRawValue(image.format.raw);
    // Single plane + NV21 requested (or already NV21): ML Kit needs nv21, not yuv_420_888.
    if (image.planes.length == 1 &&
        (configuredNv21 || rawFmt == InputImageFormat.nv21)) {
      mlFormat = InputImageFormat.nv21;
    } else {
      return null;
    }
  } else {
    return null;
  }

  final plane = image.planes.first;
  final bytesCopy = Uint8List.fromList(plane.bytes);

  return InputImage.fromBytes(
    bytes: bytesCopy,
    metadata: InputImageMetadata(
      size: Size(image.width.toDouble(), image.height.toDouble()),
      rotation: rotation,
      format: mlFormat,
      bytesPerRow: plane.bytesPerRow,
    ),
  );
}
