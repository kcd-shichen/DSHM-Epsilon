// Pack archives for library tests: the same zip shapes the app imports, built
// in memory so a test never needs a fixture file on disk. Neutral names: the
// theme, pet and companion libraries all install the same way now.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dsh_app/companion/companion_pack.dart';
import 'package:image/image.dart' as image;

Uint8List packPng([int width = 32, int height = 16]) =>
    image.encodePng(image.Image(width: width, height: height, numChannels: 4));

Map<String, List<int>> packRuntime() => {
  'runtime/live2dcubismcore.min.js': utf8.encode('test core'),
  'runtime/cubism-framework.js': utf8.encode('test framework'),
  'runtime/shaders/test.vert': utf8.encode('test shader'),
};

String packRuntimeDigest() =>
    runtimeDigest({for (final e in packRuntime().entries) e.key: sha256.convert(e.value).toString()});

Map<String, List<int>> packCharacter({String name = 'Private name', int moc = 6}) => {
  'character/character.json': utf8.encode(jsonEncode({'schema': 1, 'name': name, 'persona': 'PRIVATE_PERSONA',
    'model': 'm.model3.json', 'author': 'Author', 'license': 'CC0-1.0', 'source': 'https://source.example/cat',
    'apiKey': 'PRIVATE_CHARACTER_KEY', 'tail': ['ParamTail'], 'framing': {'zoom': 1.2, 'y': 0, 'key': 'PRIVATE_FRAMING_KEY'}})),
  'character/m.model3.json': utf8.encode(jsonEncode({'Version': 3, 'FileReferences': {'Moc': 'm.moc3', 'Textures': ['texture.png'],
    'Motions': {'Idle': [{'File': 'idle.motion3.json', 'Sound': 'voice.wav'}]}, 'key': 'PRIVATE_REF_KEY'},
    'custom': {'key': 'PRIVATE_MODEL_KEY'}})),
  'character/m.moc3': [...ascii.encode('MOC3'), moc, ...List.filled(32, 0)],
  'character/texture.png': packPng(1, 1),
  'character/idle.motion3.json': utf8.encode(jsonEncode({'Version': 3, 'Meta': {'Duration': 1.0, 'Fps': 30, 'Loop': true,
    'CurveCount': 0, 'TotalSegmentCount': 0, 'TotalPointCount': 0},
    'Curves': [], 'UserData': [{'Time': 0, 'Value': 'PRIVATE_EVENT'}], 'apiKey': 'PRIVATE_MOTION_KEY'})),
  'character/voice.wav': utf8.encode('PRIVATE_AUDIO'),
  'character/notes.json': utf8.encode('{"apiKey":"PRIVATE_NOTES"}'),
  'character/LICENSE.txt': utf8.encode('Public licence text'),
};

File packZip(Directory directory, Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, bytes) => archive.add(ArchiveFile.bytes(name, bytes)));
  return File('${directory.path}/input-${DateTime.now().microsecondsSinceEpoch}.zip')
    ..writeAsBytesSync(ZipEncoder().encode(archive));
}

Map<String, Uint8List> packUnzip(File file) {
  final archive = ZipDecoder().decodeBytes(file.readAsBytesSync());
  return {
    for (final member in archive.files)
      if (member.isFile)
        member.name: (() {
          final output = OutputMemoryStream();
          member.writeContent(output);
          return output.getBytes();
        })(),
  };
}
