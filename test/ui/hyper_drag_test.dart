import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_slider_tile.dart';
import 'package:flutify_app/ui/widgets/mini_player_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_ui.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    theme: ThemeData(
      extensions: [
        FlutifyTokens.from(
          const AppearanceSettings(glassMaterial: GlassMaterial.hyper),
          const Color(0xFF1ED760),
        ),
      ],
    ),
    home: Scaffold(
      body: Center(child: SizedBox(width: 306, child: child)),
    ),
  );

  testWidgets('分段控件可以拖动，松手落到最近一项', (tester) async {
    final changes = <int>[];
    await tester.pumpWidget(
      host(
        HySegmented(
          items: const ['a', 'b', 'c'],
          index: 0,
          onChanged: changes.add,
        ),
      ),
    );
    await tester.drag(find.text('a'), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(changes, [2]);
  });

  testWidgets('设置滑杆：拖动时只预览，松手才提交', (tester) async {
    final previews = <double?>[];
    final commits = <double>[];
    await tester.pumpWidget(
      host(
        SettingsSliderTile(
          title: 't',
          labelOf: (v) => v.toStringAsFixed(1),
          value: 0,
          divisions: 10,
          onPreview: previews.add,
          onChanged: commits.add,
        ),
      ),
    );
    // Fork: hyperMaterial is forced off, so the slider row uses the
    // Material Slider branch (no GestureDetector seek bar).
    final bar = find.byType(Slider);
    await tester.drag(bar, const Offset(150, 0));
    await tester.pumpAndSettle();
    expect(commits, hasLength(1));
    expect(commits.single, greaterThan(0));
    expect(previews.last, isNull);
  });

  // Fork: hyperMaterial is forced off, so MiniPlayerSwipe uses the MD3E
  // branch, which only looks at the release velocity (>= 300 px/s), not
  // the drag distance.
  testWidgets('迷你条（非玻璃）：慢拖不切歌，快甩才切歌', (tester) async {
    final swipes = <bool>[];
    await tester.pumpWidget(
      host(
        MiniPlayerSwipe(
          onSwipe: swipes.add,
          child: const SizedBox(height: 56, child: Text('row')),
        ),
      ),
    );
    await tester.timedDrag(
      find.text('row'),
      const Offset(-80, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
    expect(swipes, isEmpty);
    await tester.fling(find.text('row'), const Offset(-120, 0), 2000);
    await tester.pumpAndSettle();
    expect(swipes, [true]);
  });
}
