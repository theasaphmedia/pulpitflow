import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/core/theme/app_theme.dart';

void main() {
  group('PulpitThemeExtension.fromSaved', () {
    test('maps retired dark themes to Glory Dark', () {
      expect(PulpitThemeExtension.fromSaved('sacredDark'), PulpitTheme.gloryDark);
      expect(PulpitThemeExtension.fromSaved('graceDark'), PulpitTheme.gloryDark);
    });

    test('maps retired light themes to Glory Light', () {
      expect(PulpitThemeExtension.fromSaved('sacredLight'), PulpitTheme.gloryLight);
      expect(PulpitThemeExtension.fromSaved('graceLight'), PulpitTheme.gloryLight);
    });

    test('reads current names and rejects unknown ones', () {
      for (final t in PulpitTheme.values) {
        expect(PulpitThemeExtension.fromSaved(t.name), t);
      }
      expect(PulpitThemeExtension.fromSaved('nope'), isNull);
      expect(PulpitThemeExtension.fromSaved(null), isNull);
    });
  });

  test('flipped keeps the palette and switches brightness', () {
    expect(PulpitTheme.heavenlyLight.flipped, PulpitTheme.heavenlyDark);
    expect(PulpitTheme.gloryDark.flipped, PulpitTheme.gloryLight);
  });
}
