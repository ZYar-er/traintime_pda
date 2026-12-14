// Copyright 2026 Traintime PDA authors.
// SPDX-License-Identifier: MPL-2.0

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watermeter/generated/translations.g.dart';
import 'package:watermeter/model/xidian_ids/classtable.dart';
import 'package:watermeter/page/classtable/class_page/classtable_status_hint.dart';
import 'package:watermeter/page/classtable/model/classtable_file_constants.dart';
import 'package:watermeter/page/classtable/model/classtable_snapshot.dart';
import 'package:watermeter/page/classtable/model/classtable_source.dart';
import 'package:watermeter/page/classtable/model/classtable_status_source.dart';
import 'package:watermeter/page/classtable/model/classtable_widget_state.dart';

class _FakeClasstableDataSource extends ClasstableDataSource {
  _FakeClasstableDataSource(ClasstableSnapshot initial)
    : _snapshot = ValueNotifier<ClasstableSnapshot>(initial),
      _now = ValueNotifier<DateTime>(DateTime(2026, 9, 14, 10));

  final ValueNotifier<ClasstableSnapshot> _snapshot;
  final ValueNotifier<DateTime> _now;

  @override
  ValueListenable<ClasstableSnapshot> get snapshot => _snapshot;

  @override
  ValueListenable<DateTime> get now => _now;

  @override
  String get decorationFileName => classTableDecorationFileName;

  void emit(ClasstableSnapshot next) {
    _snapshot.value = next;
  }

  @override
  void dispose() {
    _snapshot.dispose();
    _now.dispose();
  }
}

ClasstableSnapshot _buildSnapshot({
  required ClassTableData classTableData,
  ClassSourceStatus classTable = const ClassSourceStatus(),
  ClassSourceStatus exam = const ClassSourceStatus(),
  int weekOffset = 0,
}) {
  return ClasstableSnapshot(
    classTableData: classTableData,
    classTable: classTable,
    exam: exam,
    physicsExperiment: const ClassSourceStatus(hasArrangement: false),
    otherExperiment: const ClassSourceStatus(hasArrangement: false),
    subjects: const [],
    experiments: const [],
    customClasses: const [],
    weekOffset: weekOffset,
    hasExamArrangement: false,
    havePhysicsExperiment: false,
    haveOtherExperiment: false,
  );
}

void main() {
  test(
    'ClasstableWidgetState status-only updates notify statusNotifier without rebuilding grid',
    () {
      final baseData = ClassTableData(
        semesterLength: 16,
        termStartDay: '2026-09-07',
      );
      final source = _FakeClasstableDataSource(
        _buildSnapshot(classTableData: baseData),
      );
      final state = ClasstableWidgetState(
        source: source,
        loadStyleSettings: false,
      );
      addTearDown(state.dispose);

      int gridNotifications = 0;
      int statusNotifications = 0;
      state.addListener(() => gridNotifications++);
      state.statusNotifier.addListener(() => statusNotifications++);

      // Loading transition with unchanged grid data must not rebuild the grid.
      source.emit(
        _buildSnapshot(
          classTableData: baseData,
          classTable: const ClassSourceStatus(isLoading: true),
        ),
      );
      expect(statusNotifications, 1);
      expect(gridNotifications, 0);

      // Error status transition with unchanged grid data must not rebuild the grid.
      source.emit(
        _buildSnapshot(
          classTableData: baseData,
          exam: const ClassSourceStatus(hasError: true),
        ),
      );
      expect(statusNotifications, 2);
      expect(gridNotifications, 0);

      // Changing weekOffset changes grid layout, so both listeners are notified.
      source.emit(_buildSnapshot(classTableData: baseData, weekOffset: 1));
      expect(statusNotifications, 3);
      expect(gridNotifications, 1);

      // Replacing ClassTableData changes grid contents, so both listeners are notified.
      source.emit(
        _buildSnapshot(
          classTableData: ClassTableData(
            semesterLength: 18,
            termStartDay: '2026-09-07',
          ),
          weekOffset: 1,
        ),
      );
      expect(statusNotifications, 4);
      expect(gridNotifications, 2);
    },
  );

  testWidgets(
    'ClassTableStatusHint isolates CircularProgressIndicator inside a RepaintBoundary',
    (tester) async {
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Scaffold(
              appBar: AppBar(
                actions: const [
                  ClassTableStatusHint(
                    loadingSources: [ClasstableStatusSource.classTable],
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      final indicator = find.byType(CircularProgressIndicator);
      expect(indicator, findsOneWidget);

      final boundary = find.ancestor(
        of: indicator,
        matching: find.byType(RepaintBoundary),
      );
      expect(
        find.descendant(
          of: find.byType(ClassTableStatusHint),
          matching: boundary,
        ),
        findsOneWidget,
      );
    },
  );
}
