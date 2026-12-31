import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulpitflow/core/theme/app_theme.dart';
import 'package:pulpitflow/features/editor/widgets/scripture_sheet.dart';

void main() {
  Future<List<Object?>> openGenesis3(WidgetTester tester, String tap) async {
    final opened = <Object?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            child: const Text('Open'),
            onPressed: () => showScriptureSheet(
              context: context,
              colors: PulpitColors.of(PulpitTheme.gloryDark),
              translation: 'KJV',
              sermonRefs: const [],
              onInsert: (_, _) {},
              onOpenChapter: (book, chapter, verse, _) =>
                  opened.addAll([book, chapter, verse]),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browse books'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Genesis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(find.text('24 verses'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);
    expect(find.text('25'), findsNothing);
    await tester.tap(find.text(tap));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('a chapter leads to its verses, and a verse opens there', (
    tester,
  ) async {
    expect(await openGenesis3(tester, '15'), ['Genesis', 3, 15]);
  });

  testWidgets('the whole chapter can still be opened', (tester) async {
    expect(await openGenesis3(tester, 'Read Whole Chapter'), [
      'Genesis',
      3,
      null,
    ]);
  });
}
