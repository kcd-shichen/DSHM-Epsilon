/// Common schema-1 archive inspection for pack files: a ZIP directory read
/// without extracting, strict bounded UTF-8 JSON, PNG integrity, and one
/// Unicode alias key. Shared by theme packs; nothing here knows about pets or
/// the old workshop.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as image;

import 'pack_name_alias.dart';
import 'pack_rules.g.dart';

export 'pack_rules.g.dart';

part 'pack_archive_reader.dart';
part 'pack_json.dart';
part 'pack_png.dart';

class PackValidationException implements Exception {
  const PackValidationException(this.code, [this.path]);

  final String code;
  final String? path;

  @override
  String toString() => 'PackValidationException($code${path == null ? '' : ': $path'})';
}

void _require(bool condition, String code, [String? path]) {
  if (!condition) throw PackValidationException(code, path);
}
