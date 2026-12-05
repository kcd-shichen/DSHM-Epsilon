// Several characters installed at once: `pack/` is the active one, the others
// wait on the shelf until the person switches to them.

import 'dart:convert';
import 'dart:io';

import 'package:dsh_app/companion/companion_pack.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/pack_fixtures.dart';

Map<String, String> _bytes(Directory root) => {
  for (final file in root.listSync(recursive: true).whereType<File>())
    if (!file.path.endsWith('.companion-shelved'))
      file.path.substring(root.path.length).replaceAll(r'\', '/'): base64Encode(file.readAsBytesSync()),
};

void main() {
  late Directory temp;
  late CompanionPackStore store;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('companion-roster');
    store = CompanionPackStore(Directory('${temp.path}/home'), expectedRuntime: packRuntimeDigest());
  });
  tearDown(() => temp.deleteSync(recursive: true));

  Directory shelf() => Directory('${store.root.path}/shelf');
  File note() => File('${store.root.path}/pack.fallback');
  List<String> folders() => shelf().existsSync()
      ? [for (final d in shelf().listSync().whereType<Directory>()) d.path.substring(shelf().path.length + 1)]
      : const [];
  CompanionPackStore restarted() => CompanionPackStore(store.root, expectedRuntime: packRuntimeDigest());

  Future<String> add(String name) async {
    await store.install(packZip(temp, {...packRuntime(), ...packCharacter(name: name)}).path);
    return (await store.characterKey())!;
  }

  Future<List<(String?, bool)>> names([CompanionPackStore? from]) async => [
    for (final entry in await (from ?? store).roster()) (entry.character.name, entry.active),
  ];

  test('installing a second character shelves the first, identity and all', () async {
    final ann = await add('Ann');
    final bea = await add('Bea');
    expect((await store.character()).name, 'Bea');
    expect(await store.characterKey(), bea);
    expect(folders(), hasLength(1));
    final shelved = Directory('${shelf().path}/${folders().single}');
    expect(jsonDecode(File('${shelved.path}/.companion-character.json').readAsStringSync())['key'], ann);
    expect(jsonDecode(File('${shelved.path}/character/character.json').readAsStringSync())['name'], 'Ann');
    expect(File('${shelved.path}/runtime/live2dcubismcore.min.js').existsSync(), isTrue);
    expect(await names(), [('Bea', true), ('Ann', false)]);
    expect(Directory('${store.root.path}/pack.previous').existsSync(), isFalse);
    expect(note().existsSync(), isFalse);
  });

  test('a failed install of another character leaves the active one where it was', () async {
    await add('Ann');
    final broken = {...packRuntime(), 'runtime/cubism-framework.js': utf8.encode('changed'), ...packCharacter()};
    await expectLater(store.install(packZip(temp, broken).path), throwsA(isA<CompanionPackException>()));
    expect(await names(), [('Ann', true)]);
    expect(folders(), isEmpty);
  });

  test('the roster lists the active one, then the most recently shelved', () async {
    final ann = await add('Ann');
    final cat = await add('Cat');
    final bea = await add('Bea');
    // Something that isn't a pack is passed over.
    Directory('${shelf().path}/junk').createSync();
    File('${shelf().path}/junk/notes.txt').writeAsStringSync('x');

    final roster = await store.roster();
    expect([for (final e in roster) e.key], [bea, cat, ann]);
    expect([for (final e in roster) e.active], [true, false, false]);
    expect([for (final e in roster) e.character.name], ['Bea', 'Cat', 'Ann']);
    expect(roster[0].character.author, 'Author');
    expect(roster[0].cover, isNull);
    expect(roster[2].cover, isNull);
  });

  test('activate swaps both ways and keeps every byte', () async {
    final ann = await add('Ann');
    final bea = await add('Bea');
    final annBytes = _bytes(Directory('${shelf().path}/${folders().single}'));
    final beaBytes = _bytes(store.pack);

    final base = store.revision, revisions = <int>[];
    final sub = store.revisions.listen(revisions.add);
    addTearDown(sub.cancel);
    var stops = 0;
    addTearDown(store.beforeChanges(() async => stops++));

    await store.activate(ann);
    expect(revisions, [base + 1, base + 2]);
    expect(stops, 1);
    expect(
      await store.characterIdentity(),
      isA<({CompanionCharacter character, String? key})>()
          .having((i) => i.key, 'key', ann)
          .having((i) => i.character.name, 'name', 'Ann'),
    );
    expect(await names(), [('Ann', true), ('Bea', false)]);
    expect(_bytes(store.pack), annBytes);
    expect(_bytes(Directory('${shelf().path}/${folders().single}')), beaBytes);

    await store.activate(bea);
    expect(await store.characterKey(), bea);
    expect(await names(), [('Bea', true), ('Ann', false)]);
    expect(_bytes(store.pack), beaBytes);
    expect(await store.unavailableReason(), isNull);
    expect(note().existsSync(), isFalse);
  });

  test('activate refuses a key that is not on the shelf', () async {
    final ann = await add('Ann');
    for (final key in [ann, 'local:${'x' * 24}']) {
      await expectLater(
        store.activate(key),
        throwsA(isA<CompanionPackException>().having((e) => e.detail, 'detail', 'companion_not_shelved')),
      );
    }
    expect(await names(), [('Ann', true)]);
  });

  test('with nothing active, activate just brings the shelved one up', () async {
    final ann = await add('Ann');
    await add('Bea');
    await store.remove();
    await store.activate(ann);
    expect(await names(), [('Ann', true)]);
    expect(folders(), isEmpty);
  });

  test('the bundled character again replaces her instead of shelving a copy', () async {
    final bundled = packZip(temp, {...packRuntime(), ...packCharacter(name: 'Whale')}).path;
    await store.installBundled(bundled);
    await store.installBundled(bundled);
    expect(await store.characterKey(), companionBundledCharacterKey);
    expect(await names(), [('Whale', true)]);
    expect(folders(), isEmpty);
  });

  test('removeShelved deletes only that one and leaves the stage alone', () async {
    final ann = await add('Ann');
    final bea = await add('Bea');
    final cat = await add('Cat');
    var stops = 0;
    addTearDown(store.beforeChanges(() async => stops++));
    final base = store.revision;

    await store.removeShelved(ann);
    expect(store.revision, greaterThan(base));
    expect(stops, 0);
    expect([for (final e in await store.roster()) e.key], [cat, bea]);
    expect(folders(), hasLength(1));
    await store.removeShelved(ann);
    expect(await store.characterKey(), cat);
  });

  test('remove() takes the active one only and activates nobody in her place', () async {
    final ann = await add('Ann');
    await add('Bea');
    await store.remove();
    expect(await store.installed(), isFalse);
    expect(await names(), [('Ann', false)]);
    expect(await restarted().installed(), isFalse);
    expect(await names(restarted()), [('Ann', false)]);
    await store.activate(ann);
    expect(await store.installed(), isTrue);
  });

  group('recovery', () {
    // Ann and Bea with their shelf folders known: Ann active, Bea shelved.
    Future<({String ann, String bea, String annFolder, String beaFolder})> pair() async {
      final ann = await add('Ann');
      final bea = await add('Bea');
      final annFolder = folders().single;
      await store.activate(ann);
      return (ann: ann, bea: bea, annFolder: annFolder, beaFolder: folders().single);
    }

    test('an activate cut short after the active pack was shelved finishes', () async {
      final p = await pair();
      final annBytes = _bytes(store.pack);
      note().writeAsStringSync(p.beaFolder);
      store.pack.renameSync('${shelf().path}/${p.annFolder}');

      final next = restarted();
      expect(await next.installed(), isTrue);
      expect(await next.characterKey(), p.bea);
      expect(await names(next), [('Bea', true), ('Ann', false)]);
      expect(_bytes(Directory('${shelf().path}/${p.annFolder}')), annBytes);
      expect(note().existsSync(), isFalse);
    });

    test('an activate cut short before anything moved changes nothing', () async {
      final p = await pair();
      note().writeAsStringSync(p.beaFolder);
      // Recovery runs with the store's next real step; the roster only reads.
      final next = restarted();
      expect(await next.installed(), isTrue);
      expect(await names(next), [('Ann', true), ('Bea', false)]);
      expect(note().existsSync(), isFalse);
    });

    test('an activate cut short after the swap only drops the note', () async {
      final p = await pair();
      note().writeAsStringSync(p.beaFolder);
      store.pack.renameSync('${shelf().path}/${p.annFolder}');
      Directory('${shelf().path}/${p.beaFolder}').renameSync(store.pack.path);
      final next = restarted();
      expect(await next.installed(), isTrue);
      expect(await names(next), [('Bea', true), ('Ann', false)]);
      expect(note().existsSync(), isFalse);
    });

    test('an install cut short after shelving the active pack brings her back', () async {
      final ann = await add('Ann');
      // Her folder name doesn't matter here: she comes back by the note.
      note().writeAsStringSync('feedface');
      shelf().createSync();
      store.pack.renameSync('${shelf().path}/feedface');
      Directory('${store.root.path}/pack.staging/character').createSync(recursive: true);

      final next = restarted();
      expect(await next.characterKey(), ann);
      expect(await names(next), [('Ann', true)]);
      expect(Directory('${store.root.path}/pack.staging').existsSync(), isFalse);
      expect(note().existsSync(), isFalse);
    });

    test('readers that will not stop leave the swap for the next try', () async {
      final p = await pair();
      note().writeAsStringSync(p.beaFolder);
      store.pack.renameSync('${shelf().path}/${p.annFolder}');
      final next = restarted();
      final unregister = next.beforeChanges(() async => throw StateError('renderer still open'));
      await expectLater(next.installed(), throwsA(isA<CompanionPackException>()));
      expect(note().existsSync(), isTrue);
      expect(store.pack.existsSync(), isFalse);
      unregister();
      expect(await next.installed(), isTrue);
      expect(await names(next), [('Bea', true), ('Ann', false)]);
    });
  });
}
