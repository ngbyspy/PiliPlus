import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show BouncingScrollPhysicsExt;
import 'package:PiliPlus/pages/video/widgets/player_overlay_layout.dart';
import 'package:PiliPlus/pages/video/widgets/video_cover_layout.dart';
import 'package:PiliPlus/pages/video/widgets/video_header.dart';
import 'package:PiliPlus/pages/video/widgets/video_layout_v.dart';
import 'package:extended_nested_scroll_view/extended_nested_scroll_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

const _phone = Size(360, 800);
const _tablet = Size(780, 834);
const _player = Key('player');
const _comments = Key('comments');

class _Page {
  final scrollKey = GlobalKey<ExtendedNestedScrollViewState>();
  final vertical = false.obs;
  final playing = false.obs;
  final fullscreen = false.obs;
  double pinned = kToolbarHeight;

  ScrollPosition get inner => scrollKey.currentState!.innerController.position;
  ScrollPosition get outer => scrollKey.currentState!.outerController.position;
  double height(WidgetTester tester) =>
      tester.getSize(find.byKey(_player)).height;

  Future<void> open(
    WidgetTester tester,
    Size size, {
    bool isTablet = false,
    bool startOnIntro = false,
  }) async {
    final padding = EdgeInsets.only(top: isTablet ? 32 : 36, bottom: 20);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Obx(
          () => VideoVLayout(
            isFullScreen: fullscreen.value,
            padding: padding,
            appBar: const SizedBox(),
            body: ExtendedNestedScrollView(
              key: scrollKey,
              onlyOneScrollInBody: true,
              physics: isTablet
                  ? const BouncingScrollPhysicsExt()
                  : const ClampingScrollPhysics(),
              pinnedHeaderSliverHeightBuilder: (_) => pinned,
              headerSliverBuilder: (_, _) => [
                Obx(
                  () => VideoHeader(
                    isVertical: vertical.value,
                    isPlaying: playing.value,
                    isFullScreen: fullscreen.value,
                    padding: padding,
                    onPinnedHeight: (height) => pinned = height,
                    child: Stack(
                      key: _player,
                      fit: .passthrough,
                      children: [
                        if (!playing.value)
                          VideoCoverLayout(
                            cover: const SizedBox.expand(),
                            playIcon: const SizedBox(),
                            toolbar: const SizedBox(),
                            onPlay: () => playing.value = true,
                          )
                        else
                          const ColoredBox(color: Colors.black),
                        PlayerOverlayLayout(
                          leading: const SizedBox(),
                          content: const SizedBox(),
                          action: const SizedBox(),
                          color: Colors.black,
                          onPlay: () => playing.value = true,
                          onScrollRatioChanged: (_) {},
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              body: DefaultTabController(
                initialIndex: startOnIntro ? 0 : 1,
                length: 2,
                child: Material(
                  child: Column(
                    children: [
                      const SizedBox(
                        height: 45,
                        child: TabBar(
                          tabs: [
                            Tab(text: '简介'),
                            Tab(text: '评论'),
                          ],
                        ),
                      ),
                      Expanded(
                        child: TabBarView(
                          children: [
                            const Center(child: Text('Intro')),
                            ListView.builder(
                              key: _comments,
                              itemExtent: 60,
                              itemCount: 100,
                              itemBuilder: (_, i) => Text('Reply $i'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> swipe(WidgetTester tester, double distance) async {
    await tester.drag(find.byKey(_comments), Offset(0, -distance));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'late portrait metadata lets comments collapse the unplayed cover',
    (tester) async {
      final page = _Page();
      await page.open(tester, _phone);
      final landscape = page.height(tester);
      page.vertical.value = true;
      await tester.pumpAndSettle();
      final expanded = page.height(tester);
      expect(expanded, greaterThan(landscape));
      await page.swipe(tester, 160);
      expect(page.height(tester), lessThan(expanded));
      expect(page.inner.pixels, 0);
      await page.swipe(tester, 550);
      expect(page.height(tester), closeTo(kToolbarHeight, 0.01));
      expect(page.inner.pixels, greaterThan(0));
      final readingOffset = page.inner.pixels;
      await tester.tap(find.byKey(_player));
      await tester.pumpAndSettle();
      expect(page.playing.value, isTrue);
      expect(page.height(tester), closeTo(landscape, 0.01));
      expect(page.inner.pixels, closeTo(readingOffset, 0.01));
    },
  );

  testWidgets(
    'iPad window retains a tappable tab and scrollable replies while playing',
    (tester) async {
      final page = _Page()..vertical.value = true;
      await page.open(tester, _tablet, isTablet: true);
      final expanded = page.height(tester);
      expect(expanded, lessThanOrEqualTo((_tablet.height - 32 - 20) * 0.65));
      expect(tester.getSize(find.byKey(_comments)).height, greaterThan(180));
      await page.swipe(tester, 50);
      final partial = page.height(tester);
      expect(partial, lessThan(expanded));
      await tester.tap(find.byKey(_player));
      await tester.pumpAndSettle();
      expect(page.playing.value, isTrue);
      expect(page.height(tester), closeTo(partial, 0.01));
      expect(find.text('评论').hitTestable(), findsOneWidget);
      await page.swipe(tester, 200);
      expect(page.height(tester), closeTo(_tablet.width * 9 / 16, 0.01));
      expect(page.inner.pixels, greaterThan(0));
      final readingOffset = page.inner.pixels;
      page.playing.value = false;
      await tester.pumpAndSettle();
      await page.swipe(tester, 100);
      expect(page.height(tester), lessThan(_tablet.width * 9 / 16));
      page.playing.value = true;
      await tester.pumpAndSettle();
      expect(page.height(tester), closeTo(_tablet.width * 9 / 16, 0.01));
      expect(page.inner.pixels, closeTo(readingOffset, 0.01));
      await page.swipe(tester, 120);
      expect(page.inner.pixels, greaterThan(readingOffset));
    },
  );

  testWidgets(
    'iPad can switch from intro to comments during playback at full header height',
    (tester) async {
      final page = _Page()..vertical.value = true;
      await page.open(tester, _tablet, isTablet: true, startOnIntro: true);
      final expanded = page.height(tester);
      await tester.tap(find.byKey(_player));
      await tester.pumpAndSettle();
      expect(page.playing.value, isTrue);
      expect(page.height(tester), closeTo(expanded, 0.01));
      expect(find.text('Intro').hitTestable(), findsOneWidget);
      await tester.tap(find.text('评论'));
      await tester.pumpAndSettle();
      expect(find.text('Reply 0').hitTestable(), findsOneWidget);
      await page.swipe(tester, 60);
      expect(page.height(tester), lessThan(expanded));
      await page.swipe(tester, -80);
      expect(page.height(tester), closeTo(expanded, 0.01));
    },
  );

  testWidgets(
    'portrait playback handles resizing, fullscreen and a landscape next item',
    (tester) async {
      final page = _Page()
        ..vertical.value = true
        ..playing.value = true;
      await page.open(tester, _phone);
      await page.swipe(tester, 260);
      tester.view.physicalSize = _tablet;
      await tester.pumpAndSettle();
      expect(page.height(tester), closeTo(_tablet.width * 9 / 16, 0.01));
      expect(find.text('评论').hitTestable(), findsOneWidget);
      page.fullscreen.value = true;
      await tester.pumpAndSettle();
      expect(page.height(tester), _tablet.height - 36);
      expect(page.outer.maxScrollExtent, 0);
      expect(find.text('评论').hitTestable(), findsNothing);
      page.fullscreen.value = false;
      await tester.pumpAndSettle();
      expect(page.outer.maxScrollExtent, greaterThan(0));
      expect(find.text('评论').hitTestable(), findsOneWidget);
      page.vertical.value = false;
      await tester.pumpAndSettle();
      expect(page.height(tester), closeTo(_tablet.width * 9 / 16, 0.01));
      expect(page.outer.maxScrollExtent, closeTo(0, 0.01));
      page.playing.value = false;
      await tester.pumpAndSettle();
      await page.swipe(tester, 540);
      expect(page.height(tester), closeTo(kToolbarHeight, 0.01));
    },
  );
}
