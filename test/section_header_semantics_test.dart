import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/home/ui/widgets/up_next_section.dart';
import 'package:xpense_traker/features/shared/grouped_section.dart';

void main() {
  // A header link must be its own button node: when it bubbled up into the
  // section's node, activating "See all" tapped a row in the middle instead.
  testWidgets('SeeAllLink is its own semantics node outside the section',
      (tester) async {
    final handle = tester.ensureSemantics();
    var linkTaps = 0;
    var rowTaps = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(
        body: GroupedSection(
          header: 'Up next',
          headerTrailing: SeeAllLink(onTap: () => linkTaps++),
          children: [
            for (var i = 0; i < 4; i++)
              SizedBox(
                height: 64,
                child: GestureDetector(
                  onTap: () => rowTaps++,
                  child: Text('Row $i'),
                ),
              ),
          ],
        ),
      ),
    ));

    final link = find.bySemanticsLabel('See all');
    expect(link, findsOneWidget);
    final node = tester.getSemantics(link);
    expect(node.label, 'See all');
    expect(node.rect.height, lessThan(64));

    tester.semantics.tap(find.semantics.byLabel('See all'));
    await tester.pump();
    expect(linkTaps, 1);
    expect(rowTaps, 0);

    expect(tester.getSemantics(find.bySemanticsLabel('Up next')).label,
        'Up next');
    handle.dispose();
  });
}
