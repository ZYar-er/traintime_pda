// Copyright 2026 Traintime PDA authors.
// SPDX-License-Identifier: MPL-2.0

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watermeter/page/classtable/class_table_view/class_table_page_view.dart';

const double _fling = 250;

int _target(
  double page,
  double velocity, {
  double? dragStartPage,
  int? anchorPage,
}) => classTablePageTarget(
  page: page,
  velocity: velocity,
  minFlingVelocity: _fling,
  dragStartPage: dragStartPage,
  anchorPage: anchorPage,
);

void main() {
  group('classTablePageTarget', () {
    test('slow drag settles on the nearest page', () {
      expect(_target(3.4, 0, dragStartPage: 3, anchorPage: 3), 3);
      expect(_target(3.6, 0, dragStartPage: 3, anchorPage: 3), 4);
      expect(_target(2.6, -100, dragStartPage: 3, anchorPage: 3), 3);
      expect(_target(2.4, 100, dragStartPage: 3, anchorPage: 3), 2);
    });

    test('a short fling turns one page in its direction', () {
      expect(_target(3.05, 800, dragStartPage: 3, anchorPage: 3), 4);
      expect(_target(2.95, -800, dragStartPage: 3, anchorPage: 3), 2);
    });

    test('a fling against the drag cancels back to the anchor', () {
      expect(_target(3.4, -800, dragStartPage: 3, anchorPage: 3), 3);
      expect(_target(2.6, 800, dragStartPage: 3, anchorPage: 3), 3);
    });

    test('a fling caught mid-settle counts from the settle target', () {
      // Settling 3 -> 4, grabbed at 3.7 and flung forward again: goes on to 5, not back to 4.
      expect(_target(3.75, 800, dragStartPage: 3.7, anchorPage: 4), 5);
      // Same, but flung backward: goes to 3.
      expect(_target(3.65, -800, dragStartPage: 3.7, anchorPage: 4), 3);
    });

    test('a long drag past the next page is not pulled back', () {
      expect(_target(4.3, 800, dragStartPage: 3, anchorPage: 3), 5);
      expect(_target(1.7, -800, dragStartPage: 3, anchorPage: 3), 1);
    });

    test('without drag info it falls back to the nearest page', () {
      expect(_target(3.0, 0), 3);
      expect(_target(3.2, 800), 4);
      expect(_target(3.8, -800), 3);
    });
  });

  group('ClassTablePageView', () {
    Future<PageController> pump(WidgetTester tester) async {
      final controller = PageController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ClassTablePageView(
            controller: controller,
            itemCount: 20,
            itemBuilder: (context, index) => Center(child: Text('week $index')),
          ),
        ),
      );
      return controller;
    }

    testWidgets('a quick flick turns one page', (tester) async {
      final controller = await pump(tester);
      await tester.fling(find.byType(PageView), const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();
      expect(controller.page, 1);
    });

    testWidgets('a slow short drag springs back', (tester) async {
      final controller = await pump(tester);
      await tester.drag(find.byType(PageView), const Offset(-100, 0));
      await tester.pumpAndSettle();
      expect(controller.page, 0);
    });

    testWidgets('a second flick during the settle is not swallowed', (
      tester,
    ) async {
      final controller = await pump(tester);
      final pager = find.byType(PageView);
      await tester.fling(pager, const Offset(-60, 0), 1000);
      await tester.pump(const Duration(milliseconds: 50));
      expect(controller.page, lessThan(1));
      await tester.fling(pager, const Offset(-60, 0), 1000);
      await tester.pumpAndSettle();
      expect(controller.page, 2);
    });

    testWidgets('flicking back during the settle returns to the start', (
      tester,
    ) async {
      final controller = await pump(tester);
      final pager = find.byType(PageView);
      await tester.fling(pager, const Offset(-60, 0), 1000);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.fling(pager, const Offset(60, 0), 1000);
      await tester.pumpAndSettle();
      expect(controller.page, 0);
    });
  });
}
