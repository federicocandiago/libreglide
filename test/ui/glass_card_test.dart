import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libreglide/ui/glide_style.dart';

void main() {
  Future<ShapeBorder?> cardShape(WidgetTester tester, int? level) async {
    const card = FlatCard(child: SizedBox(width: 100, height: 40));
    await tester.pumpWidget(
      MaterialApp(
        home: level == null ? card : Glass(level: level, child: card),
      ),
    );
    final material = tester.widget<Material>(
      find
          .descendant(of: find.byType(FlatCard), matching: find.byType(Material))
          .first,
    );
    return material.shape;
  }

  BorderSide side(ShapeBorder? s) => (s! as RoundedRectangleBorder).side;

  testWidgets('without glass, or with the reduced glass, no edge', (
    tester,
  ) async {
    expect(side(await cardShape(tester, null)), BorderSide.none);
    expect(side(await cardShape(tester, 0)), BorderSide.none);
    expect(side(await cardShape(tester, 2)), BorderSide.none);
  });

  testWidgets('with glass the card has a light edge', (tester) async {
    final edge = side(await cardShape(tester, 1));
    expect(edge.style, BorderStyle.solid);
    expect(edge.width, 1);
    expect(edge.color.a, greaterThan(0));
  });

  test('glass cards are more opaque than before, still translucent', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.green);
    final light = GlideColors.glassCard(scheme, 1);
    expect(light.a, closeTo(0.92, 0.01));
    expect(GlideColors.glassCard(scheme, 0).a, 1);
  });
}
