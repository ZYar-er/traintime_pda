// Copyright 2026 Traintime PDA authors.
// SPDX-License-Identifier: MPL-2.0

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watermeter/page/classtable/class_table_view/class_table_sheet.dart';

void main() {
  const double minFlingVelocity =
      ClassTablePageScrollPhysics.flingVelocityThreshold;

  group('classTablePageTarget', () {
    test('slow drag past half advances to next page', () {
      expect(
        classTablePageTarget(
          page: 3.6,
          velocity: 0,
          minFlingVelocity: minFlingVelocity,
          dragStartPage: 3.0,
          anchorPage: 3,
        ),
        4,
      );
    });

    test('slow drag under half settles back to anchor page', () {
      expect(
        classTablePageTarget(
          page: 3.4,
          velocity: 0,
          minFlingVelocity: minFlingVelocity,
          dragStartPage: 3.0,
          anchorPage: 3,
        ),
        3,
      );
    });

    test('short quick flick from rest advances to next page', () {
      expect(
        classTablePageTarget(
          page: 3.1,
          velocity: 800,
          minFlingVelocity: minFlingVelocity,
          dragStartPage: 3.0,
          anchorPage: 3,
        ),
        4,
      );
    });

    test('mid-settle consecutive forward flick past target advances again', () {
      expect(
        classTablePageTarget(
          page: 4.02,
          velocity: 800,
          minFlingVelocity: minFlingVelocity,
          dragStartPage: 3.98,
          anchorPage: 4,
        ),
        5,
      );
    });

    test(
      'mid-settle consecutive forward flick before reaching target advances',
      () {
        expect(
          classTablePageTarget(
            page: 3.99,
            velocity: 800,
            minFlingVelocity: minFlingVelocity,
            dragStartPage: 3.98,
            anchorPage: 4,
          ),
          5,
        );
        expect(
          classTablePageTarget(
            page: 3.45,
            velocity: 800,
            minFlingVelocity: minFlingVelocity,
            dragStartPage: 3.35,
            anchorPage: 4,
          ),
          5,
        );
      },
    );

    test('dragged forward then flicked backward cancels to anchor', () {
      expect(
        classTablePageTarget(
          page: 3.4,
          velocity: -800,
          minFlingVelocity: minFlingVelocity,
          dragStartPage: 3.0,
          anchorPage: 3,
        ),
        3,
      );
    });

    test('backward flick from rest moves to previous page', () {
      expect(
        classTablePageTarget(
          page: 2.9,
          velocity: -800,
          minFlingVelocity: minFlingVelocity,
          dragStartPage: 3.0,
          anchorPage: 3,
        ),
        2,
      );
    });

    test('mid-settle reverse flick moves back from target page', () {
      expect(
        classTablePageTarget(
          page: 3.45,
          velocity: -800,
          minFlingVelocity: minFlingVelocity,
          dragStartPage: 3.55,
          anchorPage: 4,
        ),
        3,
      );
    });
  });

  group('ClassTablePageScrollPhysics PageView integration', () {
    Widget buildTrackedPageView(PageController controller) {
      final tracker = ClassTablePageDragTracker();
      final physics = ClassTablePageScrollPhysics(tracker: tracker);
      return MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 600,
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0 &&
                      notification.metrics.axis == Axis.horizontal &&
                      notification.metrics.viewportDimension > 0) {
                    final double page =
                        notification.metrics.pixels /
                        notification.metrics.viewportDimension;
                    if (notification is ScrollStartNotification &&
                        notification.dragDetails != null) {
                      tracker.dragStarted(page);
                    } else if (notification is ScrollEndNotification) {
                      tracker.scrollEndedAt(page);
                    }
                  }
                  return false;
                },
                child: PageView.builder(
                  controller: controller,
                  pageSnapping: false,
                  physics: physics,
                  itemCount: 5,
                  itemBuilder: (context, index) =>
                      Center(child: Text('$index')),
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('short quick flick flips from page 0 to page 1', (
      tester,
    ) async {
      final controller = PageController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(buildTrackedPageView(controller));

      await tester.fling(find.byType(PageView), const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();

      expect(controller.page, 1.0);
    });

    testWidgets('two rapid consecutive short flicks advance from page 0 to 2', (
      tester,
    ) async {
      final controller = PageController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(buildTrackedPageView(controller));

      await tester.fling(find.byType(PageView), const Offset(-60, 0), 1000);
      await tester.pump(const Duration(milliseconds: 60));

      // Still mid-settle toward page 1 before the second flick.
      expect(controller.page, greaterThan(0.0));
      expect(controller.page, lessThan(1.0));

      await tester.fling(find.byType(PageView), const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();

      expect(controller.page, 2.0);
    });

    testWidgets('short backward flick moves from page 2 to page 1', (
      tester,
    ) async {
      final controller = PageController(initialPage: 2);
      addTearDown(controller.dispose);

      await tester.pumpWidget(buildTrackedPageView(controller));

      await tester.fling(find.byType(PageView), const Offset(60, 0), 1000);
      await tester.pumpAndSettle();

      expect(controller.page, 1.0);
    });
  });
}
