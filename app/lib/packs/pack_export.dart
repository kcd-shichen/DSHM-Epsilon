import 'dart:io';
import 'dart:math';

/// A pack could not be written to the place the person chose. [code] is a
/// stable word the UI turns into a sentence; no path or OS text goes in it.
class PackExportException implements Exception {
  const PackExportException(this.code);

  final String code;

  @override
  String toString() => 'PackExportException($code)';
}

/// Resolve the existing parent, including aliases, without following the
/// destination itself. A dangling destination link is still an existing item.
Future<File> packExportTarget(File destination) async {
  try {
    final target = File(destination.absolute.uri.normalizePath().toFilePath());
    var parent = target.parent;
    final tail = <String>[target.uri.pathSegments.last];
    while (!await parent.exists()) {
      final next = parent.parent;
      if (next.path == parent.path) throw const PackExportException('pack_storage');
      tail.insert(0, parent.uri.pathSegments.lastWhere((part) => part.isNotEmpty));
      parent = next;
    }
    return File([await parent.resolveSymbolicLinks(), ...tail].join(Platform.pathSeparator));
  } on FileSystemException catch (error) {
    throw _storage(error);
  }
}

Future<void> _exportTail = Future<void>.value();

/// Pet, theme and companion export call this on the owning App isolate,
/// before compute starts. One queue covers every kind and destination,
/// including different spellings that the filesystem treats as the same
/// target. Distinct targets also wait; this is not a cross-isolate or
/// cross-process lock. The writer must only produce its staging file, not
/// await another export.
Future<void> packCommitExport(File target, Future<void> Function(File staging) write) {
  final Future<void> run = _exportTail.then((_) async {
    File? staging;
    try {
      Future<void> absent() async {
        if (await FileSystemEntity.type(target.path, followLinks: false) != FileSystemEntityType.notFound) {
          throw const PackExportException('pack_export_exists');
        }
      }
      await absent();
      await target.parent.create(recursive: true);
      final random = Random.secure();
      final nonce = List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      final temporary = File('${target.parent.path}/.pack-export-$nonce.part');
      staging = temporary;
      await write(temporary);
      if (await FileSystemEntity.type(temporary.path, followLinks: false) != FileSystemEntityType.file) {
        throw const PackExportException('pack_storage');
      }
      // Check at commitment as well: another owner may have created the path
      // while the archive was being generated. Never replace that file.
      await absent();
      await temporary.rename(target.path);
    } on FileSystemException catch (error) {
      throw _storage(error);
    } finally {
      final temporary = staging;
      try { if (temporary != null && await temporary.exists()) await temporary.delete(); }
      on FileSystemException { /* Only the private staging file may remain. */ }
    }
  });
  _exportTail = run.then<void>((_) {}, onError: (_) {});
  return run;
}

PackExportException _storage(FileSystemException error) => PackExportException(
  const {28, 122}.contains(error.osError?.errorCode) ? 'pack_no_space' : 'pack_storage',
);
