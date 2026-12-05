// Pack archives for library tests: PNG bytes built in memory, so a test never
// needs a fixture file on disk.

import 'dart:typed_data';

import 'package:image/image.dart' as image;

Uint8List packPng([int width = 32, int height = 16]) =>
    Uint8List.fromList(image.encodePng(image.Image(width: width, height: height, numChannels: 4)));
