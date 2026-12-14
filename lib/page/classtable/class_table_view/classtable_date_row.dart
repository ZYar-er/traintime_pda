// Copyright 2023-2025 BenderBlog Rodriguez and contributors
// Copyright 2025 Traintime PDA authors.
// SPDX-License-Identifier: MPL-2.0 OR Apache-2.0

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:watermeter/generated/translations.g.dart';
import 'package:styled_widget/styled_widget.dart';
import 'package:watermeter/page/classtable/class_table_view/glass_blur.dart';
import 'package:watermeter/page/classtable/model/style_config/glass_style_config.dart';
import 'package:watermeter/page/classtable/model/classtable_constant.dart';

/// The date row of the class table: the month and the seven day headers.
///
/// The rounded panel is static; only the headers move. The headers are painted with a fractional
/// translation from the page position, so following a swipe does not drive a second scrollable.
class ClassTableDateRow extends StatefulWidget {
  const ClassTableDateRow({
    super.key,
    required this.index,
    required this.firstDayOfWeek,
    required this.timeColumnWidth,
    required this.maxWidth,
    this.pageControl,
    this.semesterLength = 1,
  });

  /// The week on show when there is no [pageControl], and the week the headers start on.
  final int index;

  /// First day of the week at the given index.
  final DateTime Function(int index) firstDayOfWeek;

  /// The width of the time column, so the month cell stays aligned with the labels underneath.
  final double timeColumnWidth;

  /// The width the row has to share between the month cell and the seven day headers.
  final double maxWidth;

  /// The week pages. When set, the headers slide with them.
  final PageController? pageControl;

  /// How many weeks the row has headers for.
  final int semesterLength;

  static Object? _lastHeightKey;
  static double _lastEstimatedHeight = 0;

  /// Estimates the laid-out height of [ClassTableDateRow] before the first layout pass, so
  /// [ClassTableSheet] can reserve its top clearance on frame 1 without a frame-2 relayout.
  static double estimateHeight(BuildContext context) {
    final defaults = DefaultTextStyle.of(context);
    final bool boldText = MediaQuery.boldTextOf(context);
    final TextScaler textScaler = MediaQuery.textScalerOf(context);
    final TextDirection direction = Directionality.of(context);
    final Locale locale = Localizations.localeOf(context);
    final String sampleMonth = context.t.classtable.month(month: '12');
    final String sampleWeekday = getWeekString(context, 0);

    final Object key = (
      defaults.style,
      boldText,
      textScaler,
      direction,
      locale,
      defaults.textHeightBehavior,
      sampleMonth,
      sampleWeekday,
    );
    if (_lastHeightKey == key && _lastEstimatedHeight > 0) {
      return _lastEstimatedHeight;
    }

    final TextStyle labelStyle = defaults.style.copyWith(
      fontSize: 14,
      fontWeight: boldText ? FontWeight.bold : defaults.style.fontWeight,
    );

    double measureHeight(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textScaler: textScaler,
        textDirection: direction,
        locale: locale,
        textHeightBehavior: defaults.textHeightBehavior,
      )..layout();
      final double h = painter.size.height;
      painter.dispose();
      return h;
    }

    final double monthHeight = measureHeight(sampleMonth);
    final double weekdayHeight = measureHeight(sampleWeekday);
    final double estimated = 10.0 + math.max(monthHeight, weekdayHeight + 20.0);
    _lastHeightKey = key;
    _lastEstimatedHeight = estimated;
    return estimated;
  }

  @override
  State<ClassTableDateRow> createState() => _ClassTableDateRowState();
}

class _ClassTableDateRowState extends State<ClassTableDateRow> {
  /// Everything baked into [_weekRowCache]: cached week rows are reused only while all of it
  /// holds, so a week offset, a reloaded semester, a font scale, a theme, a locale, or a day
  /// rollover still redraws the headers.
  Object? _cacheKey;
  final Map<int, Widget> _weekRowCache = {};

  void _ensureCacheValid(
    BuildContext context,
    double maxWidth,
    DateTime today,
  ) {
    final Object key = (
      maxWidth,
      widget.semesterLength,
      widget.timeColumnWidth,
      widget.firstDayOfWeek(0),
      Theme.of(context).colorScheme.onSurface,
      Theme.of(context).colorScheme.primary,
      Theme.of(context).colorScheme.onPrimary,
      Localizations.localeOf(context),
      MediaQuery.textScalerOf(context),
      today.year,
      today.month,
      today.day,
    );
    if (_cacheKey != key) {
      _cacheKey = key;
      _weekRowCache.clear();
    }
  }

  Widget _cachedWeekRow(
    BuildContext context,
    int weekIndex,
    double maxWidth,
    double dayWidth,
    DateTime today,
  ) {
    return _weekRowCache.putIfAbsent(
      weekIndex,
      () => RepaintBoundary(
        child: SizedBox(
          width: maxWidth,
          child: _weekRow(context, weekIndex, dayWidth, today),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        /// The floating panel, matching the time line beside it.
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.all(timeLineInset),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(timeLineRadius),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: timeLineShadowAlpha),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: GlassBlur(
                borderRadius: BorderRadius.circular(timeLineRadius),
                sigma: GlassStyleConfig.dateRowSigma,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh
                        .withValues(alpha: timeLineSurfaceAlpha),
                    borderRadius: BorderRadius.circular(timeLineRadius),
                  ),
                ),
              ),
            ),
          ),
        ),

        /// The cells size the row and span the table width, so they stay aligned with the columns
        /// underneath even though the panel is inset.
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: ClipRect(
            clipper: const _HeaderClip(),
            child: _headers(context),
          ),
        ),
      ],
    );
  }

  /// The headers, one week wide each, sliding with the pages when there are pages to follow.
  Widget _headers(BuildContext context) => widget.maxWidth.isFinite
      ? _buildHeadersWithWidth(context, widget.maxWidth)
      : LayoutBuilder(
          builder: (context, constraints) =>
              _buildHeadersWithWidth(context, constraints.maxWidth),
        );

  Widget _buildHeadersWithWidth(BuildContext context, double maxWidth) {
    final double dayWidth = (maxWidth - widget.timeColumnWidth) / 7;
    if (widget.pageControl == null) {
      final DateTime now = DateTime.now();
      final DateTime today = DateTime(now.year, now.month, now.day);
      return _weekRow(context, widget.index, dayWidth, today);
    }

    final PageController pages = widget.pageControl!;
    return ClipRect(
      child: AnimatedBuilder(
        animation: pages,
        builder: (context, _) {
          final DateTime now = DateTime.now();
          final DateTime today = DateTime(now.year, now.month, now.day);
          _ensureCacheValid(context, maxWidth, today);
          if (widget.semesterLength <= 0) {
            return const SizedBox.shrink();
          }
          final int maxWeekIndex = math.max(0, widget.semesterLength - 1);
          final double rawPage =
              pages.positions.length == 1 &&
                  pages.position.hasPixels &&
                  pages.position.hasViewportDimension &&
                  pages.position.viewportDimension > 0
              ? pages.position.pixels / pages.position.viewportDimension
              : widget.index.toDouble();
          final double clampedPage = rawPage.clamp(
            0.0,
            maxWeekIndex.toDouble(),
          );
          final int leftWeek = clampedPage.floor();
          final double fraction = clampedPage - leftWeek;
          final bool showRight =
              fraction > 0.0001 && leftWeek + 1 < widget.semesterLength;

          return Stack(
            children: [
              Transform.translate(
                key: ValueKey<int>(leftWeek),
                offset: Offset(-fraction * maxWidth, 0),
                child: _cachedWeekRow(
                  context,
                  leftWeek,
                  maxWidth,
                  dayWidth,
                  today,
                ),
              ),
              if (showRight)
                Transform.translate(
                  key: ValueKey<int>(leftWeek + 1),
                  offset: Offset((1.0 - fraction) * maxWidth, 0),
                  child: _cachedWeekRow(
                    context,
                    leftWeek + 1,
                    maxWidth,
                    dayWidth,
                    today,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// One week: the month of its first day and the seven day headers.
  Widget _weekRow(
    BuildContext context,
    int weekIndex,
    double dayWidth,
    DateTime today,
  ) {
    final DateTime firstDay = widget.firstDayOfWeek(weekIndex);
    final List<DateTime> dateList = List.generate(
      7,
      (i) => firstDay.add(Duration(days: i)),
    );

    return Row(
      children: [
        Text(
          context.t.classtable.month(month: firstDay.month.toString()),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ).center().constrained(width: widget.timeColumnWidth),
        ...List.generate(
          7,
          (index) => WeekInfomation(
            time: dateList[index],
            width: dayWidth,
            today: today,
          ),
        ),
      ],
    );
  }
}

/// The week index info, shows the day and the week.
class WeekInfomation extends StatelessWidget {
  final DateTime time;
  final double width;
  final DateTime? today;
  const WeekInfomation({
    super.key,
    required this.time,
    required this.width,
    this.today,
  });

  @override
  Widget build(BuildContext context) {
    final DateTime now = today ?? DateTime.now();
    bool isToday = (time.month == now.month && time.day == now.day);
    return SizedBox(
      width: width,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            getWeekString(context, time.weekday - 1),
            style: TextStyle(
              fontSize: 14,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          Text(
                time.day.toString(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isToday ? FontWeight.bold : null,
                  color: isToday
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.onSurface,
                ),
              )
              .center()
              .constrained(width: 26, height: 20)
              .decorated(
                color: isToday
                    ? Theme.of(context).colorScheme.onPrimary
                    : Colors.transparent,
              )
              .clipRRect(all: 8),
        ],
      ),
    );
  }
}

/// Keeps the headers inside the panel while they slide.
///
/// The panel sits [timeLineInset] inside the row while the cells keep the table's full width so the
/// columns stay aligned with the grid, so the clip has to be pulled in by that same inset: without
/// it a month or a date sliding out of the way hangs outside the panel's edge.
class _HeaderClip extends CustomClipper<Rect> {
  const _HeaderClip();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(timeLineInset, 0, size.width - timeLineInset, size.height);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}
