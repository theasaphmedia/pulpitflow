import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:pulpitflow/data/local/sermon_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('pf_sermons_test');
    Hive.init(dir.path);
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    await dir.delete(recursive: true);
  });

  test('starter sermons survive editing one of them', () async {
    final first = await SermonStorage().loadSermons();
    expect(first, isNotEmpty);

    // Edit one starter sermon, as the editor's autosave does.
    await SermonStorage().saveSermon(first.first.copyWith(title: 'Edited'));

    final after = await SermonStorage().loadSermons();
    expect(after.length, first.length);
    expect(after.map((s) => s.id).toSet(), first.map((s) => s.id).toSet());
    expect(after.any((s) => s.title == 'Edited'), isTrue);
  });

  test('starter sermons keep the same ids between launches', () async {
    final a = await SermonStorage().loadSermons();
    final b = await SermonStorage().loadSermons();
    expect(b.map((s) => s.id).toSet(), a.map((s) => s.id).toSet());
  });

  test('deleting every sermon does not bring the starters back', () async {
    final storage = SermonStorage();
    final starters = await storage.loadSermons();
    for (final s in starters) {
      await storage.deleteSermonById(s.id);
    }
    expect(await SermonStorage().loadSermons(), isEmpty);
  });
}
