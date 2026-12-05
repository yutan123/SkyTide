import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

Color chatHeaderSurface(Color sample, {required bool dark}) => sample;

/// Sample a narrow band behind the toolbar after BoxFit.cover. A single
/// bright detail in the image should not control the color of the whole bar.
Future<Color?> sampleChatHeaderColor(
  String path, {
  required Size viewport,
  required double toolbarCenterY,
}) async {
  ui.Codec? codec;
  ui.Image? image;
  ui.Picture? picture;
  ui.Image? thumbnail;
  try {
    if (viewport.isEmpty) return null;
    codec = await ui.instantiateImageCodec(await File(path).readAsBytes());
    image = (await codec.getNextFrame()).image;
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.cover, source, viewport);
    final crop = Alignment.center.inscribe(fitted.source, Offset.zero & source);
    final center = (toolbarCenterY / viewport.height).clamp(0.0, 1.0);
    final halfHeight = 14 / viewport.height;
    final band = Rect.fromLTRB(
      crop.left + crop.width * .15,
      crop.top + crop.height * (center - halfHeight).clamp(0.0, 1.0),
      crop.right - crop.width * .15,
      crop.top + crop.height * (center + halfHeight).clamp(0.0, 1.0),
    );
    final recorder = ui.PictureRecorder();
    const width = 16;
    const height = 4;
    ui.Canvas(recorder).drawImageRect(
      image,
      band,
      const Rect.fromLTWH(0, 0, 16, 4),
      ui.Paint()..filterQuality = ui.FilterQuality.low,
    );
    picture = recorder.endRecording();
    thumbnail = await picture.toImage(width, height);
    final data = await thumbnail.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) return null;
    final samples = <Color>[];
    for (var pixel = 0; pixel < width * height; pixel++) {
      final offset = pixel * 4;
      if (data.getUint8(offset + 3) < 128) continue;
      samples.add(
        Color.fromARGB(
          255,
          data.getUint8(offset),
          data.getUint8(offset + 1),
          data.getUint8(offset + 2),
        ),
      );
    }
    if (samples.isEmpty) return null;
    samples.sort(
      (a, b) => a.computeLuminance().compareTo(b.computeLuminance()),
    );
    return samples[samples.length ~/ 2];
  } catch (_) {
    return null;
  } finally {
    thumbnail?.dispose();
    picture?.dispose();
    image?.dispose();
    codec?.dispose();
  }
}
