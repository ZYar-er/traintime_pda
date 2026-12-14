// Copyright 2026 Traintime PDA authors.
// SPDX-License-Identifier: MPL-2.0

// The class table sheet: the static time line and date row, plus the week pages.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:watermeter/page/classtable/class_table_view/class_table_time_column_layout.dart';
import 'package:watermeter/page/classtable/class_table_view/class_table_time_line.dart';
import 'package:watermeter/page/classtable/class_table_view/class_table_view.dart';
import 'package:watermeter/page/classtable/class_table_view/classtable_date_row.dart';
import 'package:watermeter/page/classtable/class_table_view/current_time_indicator.dart';
import 'package:watermeter/page/classtable/model/classtable_constant.dart';
import 'package:watermeter/page/classtable/model/classtable_widget_state.dart';
import 'package:watermeter/page/classtable/classtable_scope.dart';

/// The class table sheet.
///
/// The time line and the date row live here rather than inside a week page, so that they stay still
/// while the weeks page horizontally. The vertical scroll is owned here too, which is both what
/// keeps the time line moving with the grid and what makes the scroll position survive a week
/// change: before, every week page had its own scrollable, so the position was lost on every swipe.
class ClassTableSheet extends StatefulWidget {
  const ClassTableSheet({
    super.key,
    required this.singleIndex,
    this.pageControl,
    this.semesterLength = 1,
    this.onPageChanged,
    this.enableVerticalScrolling = true,
    this.verticalPhysics,
    this.bottomClearance = 0,
  });

  /// The week shown when [pageControl] is null.
  final int singleIndex;

  /// When set, the sheet pages horizontally between weeks.
  final PageController? pageControl;
  final int semesterLength;
  final ValueChanged<int>? onPageChanged;
  final bool enableVerticalScrolling;

  /// Overrides the physics of the sheet's own vertical scroll.
  ///
  /// The timetable pulls against [classTableBounceOverscroll] because the pull itself is its
  /// feedback, but the settings preview is a small pane inside a page that already scrolls, so
  /// there the same pull would fight the page and it clamps instead. Null keeps the timetable's
  /// own behaviour.
  final ScrollPhysics? verticalPhysics;

  /// The room kept after the last period, for the bottom of the display.
  ///
  /// It is a blank stretch at the end of the time line rather than a padding around the sheet: the
  /// table stays borderless and reaches the edges, and the last period simply has that much empty
  /// room after it. Scrolled all the way down, the room is what holds the last time, the last class
  /// card and the current time indicator clear of the navigation bar and of the rounded corners of
  /// the screen, which curve inwards over exactly this much at the very bottom.
  final double bottomClearance;

  @override
  State<ClassTableSheet> createState() => _ClassTableSheetState();
}

class _ClassTableSheetState extends State<ClassTableSheet> {
  final ScrollController _verticalControl = ScrollController();
  final ClassTablePageDragTracker _dragTracker = ClassTablePageDragTracker();
  late final ClassTablePageScrollPhysics _pagePhysics =
      ClassTablePageScrollPhysics(tracker: _dragTracker);

  /// The floating date row, measured so the sheet can reserve its height and indicator clearance.
  ///
  /// Measuring beats a constant because the row grows with the system font scale, and the
  /// reservation is what keeps the grid aligned under the row at rest.
  final GlobalKey _dateRowKey = GlobalKey();
  double _dateRowHeight = 0;
  double _lastEffectiveDateRowHeight = 0;

  bool _allowImplicitScrolling = false;
  bool _enableImplicitScheduled = false;
  Animation<double>? _routeAnimation;

  double get _timeIndicatorTopClearance {
    /// Reserve for the largest indicator (with its mini clock label) in either mode. Keeping this
    /// independent of the indicator switches prevents toggling either the line or its label from
    /// changing the scrollable table's height or shifting the time axis.
    final double clearance = CurrentTimeIndicatorConfig.labelHeight / 2 - 3;
    return clearance > 0 ? clearance : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bindRouteAnimation();
  }

  void _bindRouteAnimation() {
    if (_allowImplicitScrolling) return;
    final Animation<double>? nextAnimation = ModalRoute.of(context)?.animation;
    if (identical(_routeAnimation, nextAnimation)) {
      if (nextAnimation == null || nextAnimation.isCompleted) {
        _scheduleEnableImplicitScrolling();
      }
      return;
    }
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _routeAnimation = nextAnimation;
    if (nextAnimation == null || nextAnimation.isCompleted) {
      _routeAnimation = null;
      _scheduleEnableImplicitScrolling();
    } else {
      nextAnimation.addStatusListener(_onRouteAnimationStatus);
    }
  }

  void _onRouteAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
      _routeAnimation = null;
      _scheduleEnableImplicitScrolling();
    }
  }

  void _scheduleEnableImplicitScrolling() {
    if (_allowImplicitScrolling || _enableImplicitScheduled) return;
    _enableImplicitScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _enableImplicitScheduled = false;
      if (!mounted || _allowImplicitScrolling) return;
      setState(() {
        _allowImplicitScrolling = true;
      });
    });
  }

  @override
  void dispose() {
    _routeAnimation?.removeStatusListener(_onRouteAnimationStatus);
    _routeAnimation = null;
    _verticalControl.dispose();
    super.dispose();
  }

  void _measureDateRow(Duration _) {
    if (!mounted) return;
    final RenderBox? box =
        _dateRowKey.currentContext?.findRenderObject() as RenderBox?;
    final double height = box?.size.height ?? 0;
    if (height <= 0) {
      // Not laid out yet. Retry, otherwise the row would never reserve its room and the grid would
      // stay hidden underneath it.
      WidgetsBinding.instance.addPostFrameCallback(_measureDateRow);
      return;
    }
    final bool needsRebuild =
        (height - _lastEffectiveDateRowHeight).abs() > 0.5;
    _dateRowHeight = height;
    if (needsRebuild) {
      setState(() {});
    }
  }

  DateTime _firstDayOfWeek(int index) {
    final state = ClasstableScope.of(context);
    return state.startDay
        .add(Duration(days: 7 * state.offset))
        .add(Duration(days: 7 * index));
  }

  @override
  Widget build(BuildContext context) {
    /// Estimate the date row height on frame 1 so the grid starts at the right offset immediately
    /// without waiting for a post-frame relayout; once laid out, [_measureDateRow] locks in the
    /// exact measured height and only triggers a rebuild if it differed.
    final double effectiveDateRowHeight = _dateRowHeight > 0
        ? _dateRowHeight
        : ClassTableDateRow.estimateHeight(context);
    _lastEffectiveDateRowHeight = effectiveDateRowHeight;
    if (_dateRowHeight == 0) {
      WidgetsBinding.instance.addPostFrameCallback(_measureDateRow);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final double timeIndicatorTopClearance = _timeIndicatorTopClearance;
        final double topGap =
            effectiveDateRowHeight + timeIndicatorTopClearance;
        final double available = widget.enableVerticalScrolling
            ? constraints.maxHeight -
                  topGap -
                  classTableSheetEndGap -
                  widget.bottomClearance +
                  midRowHeight
            : classTableHeightReference;

        /// Measured once and handed down, so the time line, the grid and the floating indicators
        /// cannot drift apart: the column is as wide as its widest label needs, and a block is never
        /// shorter than the labels stacked inside it.
        final ClassTableTimeColumnLayout timeColumnLayout =
            ClassTableTimeColumnLayout.of(context);
        final double timeColumnWidth = timeColumnLayout.width;
        final double blockUnit = classTableBlockUnit(
          available,
          minimumUnit: timeColumnLayout.minimumBlockHeight,
        );

        /// The room the last period still needs below itself: the rounded corner of the sheet
        /// reaches in at the bottom, and without it the end of the 11th class is cut off at the
        /// very end of the scroll. [ClassTableSheet.bottomClearance] adds the room the bottom of the
        /// display itself needs, which is what keeps the last time and the current time indicator
        /// clear of the navigation bar and of the screen's own rounded corners.
        ///
        final double gridHeight =
            61 * blockUnit + classTableSheetEndGap + widget.bottomClearance;

        final Widget content = Stack(
          fit: StackFit.expand,
          children: [
            /// The sheet fills the whole area, so its content slides underneath the date row
            /// instead of being cut off at a hard edge below it.
            ///
            /// Under [_ClassTableScrollBehavior]: the platform's overscroll indicator is diverted to the
            /// glow, because the stretch scales its child and a scaled subtree breaks every backdrop
            /// filter inside it — the frost would blink out on each top and bottom pull.
            ScrollConfiguration(
              behavior: const _ClassTableScrollBehavior().copyWith(
                dragDevices: ScrollConfiguration.of(context).dragDevices,
              ),
              child: SingleChildScrollView(
                controller: _verticalControl,
                physics: !widget.enableVerticalScrolling
                    ? const NeverScrollableScrollPhysics()
                    : widget.verticalPhysics ??
                          (classTableBounceOverscroll
                              ? const BouncingScrollPhysics()
                              : null),
                child: Column(
                  children: [
                    /// Room for the floating date row and the top of the time-indicator capsule.
                    SizedBox(height: topGap),

                    SizedBox(
                      height: gridHeight,
                      child: Stack(
                        // The top-aligned indicator can overflow; the date row remains above it.
                        clipBehavior: Clip.none,
                        children: [
                          /// The classes, below everything else, so a card sliding in from the
                          /// next week passes behind the time line rather than over it.
                          _pages(
                            timeColumnWidth,
                            blockUnit,
                            constraints.maxWidth,
                          ),

                          /// Laid out once for the whole table, so it does not page with the weeks.
                          ClassTableTimeLine(
                            timeColumnWidth: timeColumnWidth,
                            blockUnit: blockUnit,
                          ),

                          /// The current-time indicator (time buoy + horizontal line) as a connected whole.
                          Positioned.fill(
                            child: _CurrentTimeIndicatorLayer(
                              pageControl: widget.pageControl,
                              singleIndex: widget.singleIndex,
                              timeColumnWidth: timeColumnWidth,
                              blockUnit: blockUnit,
                              maxWidth: constraints.maxWidth,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            /// The date row floats above the sheet and is never clipped, so scrolled content passes
            /// behind it rather than being truncated by it.
            ///
            /// Positioned rather than Align on purpose: a StackFit.expand Stack hands a
            /// non-positioned child a tight, finite height, and the row's own `Center` and
            /// space-between `Column` would then expand to fill the whole table. Leaving the height
            /// unbounded keeps it content-sized.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: NotificationListener<SizeChangedLayoutNotification>(
                onNotification: (_) {
                  WidgetsBinding.instance.addPostFrameCallback(_measureDateRow);
                  return false;
                },
                child: SizeChangedLayoutNotifier(
                  child: ClassTableDateRow(
                    key: _dateRowKey,
                    index: widget.singleIndex,
                    firstDayOfWeek: _firstDayOfWeek,
                    timeColumnWidth: timeColumnWidth,

                    /// Handed the pages so the headers can slide with them rather than flipping over
                    /// once the week has already changed.
                    pageControl: widget.pageControl,
                    semesterLength: widget.semesterLength,
                    maxWidth: constraints.maxWidth,
                  ),
                ),
              ),
            ),
          ],
        );

        if (!widget.enableVerticalScrolling) {
          /// Nothing scrolls in here, so the sheet takes its full height and the page around it does
          /// the scrolling. Confining it to the box it was given is what used to hide the last
          /// periods of the settings preview.
          return SizedBox(
            height:
                effectiveDateRowHeight + timeIndicatorTopClearance + gridHeight,
            child: content,
          );
        }

        return content;
      },
    );
  }

  Widget _pages(double timeColumnWidth, double blockUnit, double maxWidth) {
    final PageController? control = widget.pageControl;
    if (control == null) {
      return ClassTableView(
        index: widget.singleIndex,
        timeColumnWidth: timeColumnWidth,
        blockUnit: blockUnit,
        maxWidth: maxWidth,
      );
    }
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            notification.metrics.axis == Axis.horizontal &&
            notification.metrics.viewportDimension > 0) {
          final double page =
              notification.metrics.pixels /
              notification.metrics.viewportDimension;
          if (notification is ScrollStartNotification &&
              notification.dragDetails != null) {
            _dragTracker.dragStarted(page);
          } else if (notification is ScrollEndNotification) {
            _dragTracker.scrollEndedAt(page);
          }
        }
        return false;
      },
      child: PageView.builder(
        controller: control,
        // ClassTablePageScrollPhysics handles page snapping itself; PageView's default
        // pageSnapping: true would prepend a stock PageScrollPhysics that shadows its
        // createBallisticSimulation.
        pageSnapping: false,
        physics: _pagePhysics,
        allowImplicitScrolling: _allowImplicitScrolling,
        onPageChanged: widget.onPageChanged,
        itemCount: widget.semesterLength,
        itemBuilder: (context, index) => ClassTableView(
          index: index,
          timeColumnWidth: timeColumnWidth,
          blockUnit: blockUnit,
          maxWidth: maxWidth,
        ),
      ),
    );
  }
}

/// Tracks where a horizontal page drag started and which page an in-flight ballistic settle is
/// heading toward, so consecutive flings advance from the in-flight target page instead of getting
/// cancelled by a static per-page fraction check.
class ClassTablePageDragTracker {
  double? dragStartPage;
  int? anchorPage;
  int? lastSettleTarget;

  void dragStarted(double page) {
    dragStartPage = page;
    final int? target = lastSettleTarget;
    // Grabbing a page while it is still settling (< 1 page away from its target) counts as
    // starting from that target page so rapid consecutive flicks keep advancing.
    anchorPage = (target != null && (target - page).abs() < 1.0)
        ? target
        : page.round();
  }

  /// Clears transient per-drag fields once ballistic simulation reads them.
  (double? dragStartPage, int? anchorPage) consumeDrag() {
    final result = (dragStartPage, anchorPage);
    dragStartPage = null;
    anchorPage = null;
    return result;
  }

  /// Clears [lastSettleTarget] only when scrolling has genuinely come to rest on a whole page.
  ///
  /// Do NOT clear unconditionally on every [ScrollEndNotification], because touching down during
  /// a [BallisticScrollActivity] transitions through [HoldScrollActivity] (`isScrolling == false`),
  /// which dispatches a [ScrollEndNotification] at a fractional page offset right before the new
  /// drag's [ScrollStartNotification].
  void scrollEndedAt(double page) {
    if ((page - page.round()).abs() <= 0.001) {
      dragStartPage = null;
      anchorPage = null;
      lastSettleTarget = null;
    }
  }
}

/// Computes the target week page index for [ClassTablePageScrollPhysics].
@visibleForTesting
int classTablePageTarget({
  required double page,
  required double velocity,
  required double minFlingVelocity,
  double? dragStartPage,
  int? anchorPage,
}) {
  final int anchor = anchorPage ?? page.round();
  final double net = page - (dragStartPage ?? anchor.toDouble());
  if (velocity > minFlingVelocity) {
    if (net < 0) return anchor;
    return math.max(anchor + 1, page.ceil());
  }
  if (velocity < -minFlingVelocity) {
    if (net > 0) return anchor;
    return math.min(anchor - 1, page.floor());
  }
  return page.round();
}

/// Custom scroll physics for week page swiping in the class table.
///
/// Judges a fling by velocity direction from the grabbed [anchorPage] (allowing rapid consecutive
/// flicks mid-settle while cancelling if dragged back against the flick direction), and settles
/// slow drags onto the nearest page past the midpoint using Flutter's default page spring.
class ClassTablePageScrollPhysics extends PageScrollPhysics {
  const ClassTablePageScrollPhysics({this.tracker, super.parent});

  final ClassTablePageDragTracker? tracker;

  @override
  ClassTablePageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return ClassTablePageScrollPhysics(
      tracker: tracker,
      parent: buildParent(ancestor),
    );
  }

  /// Minimum fling velocity in logical pixels/second required to flip page.
  static const double flingVelocityThreshold = 250.0;

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (!position.hasPixels || position.viewportDimension <= 0) {
      return null;
    }

    if ((velocity <= 0.0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0.0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }

    final double page = position.pixels / position.viewportDimension;
    final (double? dragStart, int? anchor) =
        tracker?.consumeDrag() ?? (null, null);
    final int rawTargetPage = classTablePageTarget(
      page: page,
      velocity: velocity,
      minFlingVelocity: flingVelocityThreshold,
      dragStartPage: dragStart,
      anchorPage: anchor,
    );

    final Tolerance tolerance = toleranceFor(position);
    final double targetPixels = (rawTargetPage * position.viewportDimension)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();

    if ((targetPixels - position.pixels).abs() > precisionErrorTolerance) {
      tracker?.lastSettleTarget = (targetPixels / position.viewportDimension)
          .round();
      return ScrollSpringSimulation(
        spring,
        position.pixels,
        targetPixels,
        velocity,
        tolerance: tolerance,
      );
    }
    tracker?.lastSettleTarget = null;
    return null;
  }
}

/// Whether the table pulls out past its ends and springs back, instead of using the platform's
/// overscroll indicator.
///
/// A bounce only moves the content, which the frosted controls handle like any other scroll, so the
/// blur survives the pull and the table still answers the finger. The platform's stretch scales its
/// child instead, and a scaled subtree breaks the backdrop filters underneath it: with the stretch
/// the blur disappears for the length of the pull. Set this to false to go back to it.
const bool classTableBounceOverscroll = true;

/// The table's overscroll feedback.
///
/// With [classTableBounceOverscroll] the pull itself is the feedback, so no indicator is drawn; that
/// is also the only way the blur survives, since every platform indicator either scales the content
/// or paints a layer over it. Set the flag to false to get the platform default back.
class _ClassTableScrollBehavior extends MaterialScrollBehavior {
  const _ClassTableScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    if (classTableBounceOverscroll) {
      return child;
    }
    return super.buildOverscrollIndicator(context, child, details);
  }
}

/// The current-time indicator layer: combines the time buoy on the timeline with the horizontal line
/// as a single connected whole, visible only on the current week.
///
/// Hidden while the week page moves or rests on another week. It appears only once the current
/// week page has settled.
class _CurrentTimeIndicatorLayer extends StatefulWidget {
  static const Duration _fadeDuration = Duration(milliseconds: 100);

  const _CurrentTimeIndicatorLayer({
    required this.pageControl,
    required this.singleIndex,
    required this.timeColumnWidth,
    required this.blockUnit,
    required this.maxWidth,
  });

  final PageController? pageControl;
  final int singleIndex;
  final double timeColumnWidth;
  final double blockUnit;
  final double maxWidth;

  @override
  State<_CurrentTimeIndicatorLayer> createState() =>
      _CurrentTimeIndicatorLayerState();
}

class _CurrentTimeIndicatorLayerState
    extends State<_CurrentTimeIndicatorLayer> {
  ClasstableWidgetState? _controllers;
  ValueListenable<bool>? _scrollingNotifier;
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    widget.pageControl?.addListener(_onPageTick);
    if (widget.pageControl != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _onPageTick();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant _CurrentTimeIndicatorLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageControl != widget.pageControl) {
      oldWidget.pageControl?.removeListener(_onPageTick);
      _detachScrollingNotifier();
      widget.pageControl?.addListener(_onPageTick);
      _syncPositionListener();
      _settled = _computeSettled();
      if (widget.pageControl != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _onPageTick();
          }
        });
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ClasstableWidgetState nextControllers = ClasstableScope.of(context);
    if (_controllers?.now != nextControllers.now) {
      _controllers?.now.removeListener(_onNowTick);
      nextControllers.now.addListener(_onNowTick);
    }
    _controllers = nextControllers;
    _syncPositionListener();
    _settled = _computeSettled();
  }

  @override
  void dispose() {
    widget.pageControl?.removeListener(_onPageTick);
    _detachScrollingNotifier();
    _controllers?.now.removeListener(_onNowTick);
    super.dispose();
  }

  void _detachScrollingNotifier() {
    _scrollingNotifier?.removeListener(_onPageTick);
    _scrollingNotifier = null;
  }

  void _syncPositionListener() {
    final PageController? pages = widget.pageControl;
    final ValueListenable<bool>? nextNotifier =
        (pages != null && pages.positions.length == 1)
        ? pages.position.isScrollingNotifier
        : null;
    if (_scrollingNotifier != nextNotifier) {
      _scrollingNotifier?.removeListener(_onPageTick);
      _scrollingNotifier = nextNotifier;
      _scrollingNotifier?.addListener(_onPageTick);
    }
  }

  bool _computeSettled() {
    final PageController? pages = widget.pageControl;
    final ClasstableWidgetState? controllers = _controllers;
    if (pages == null || controllers == null || pages.positions.length != 1) {
      return false;
    }
    final ScrollPosition pos = pages.position;
    if (!pos.hasPixels ||
        !pos.hasViewportDimension ||
        pos.viewportDimension <= 0) {
      return false;
    }
    if (pos.isScrollingNotifier.value) {
      return false;
    }
    final double page = pos.pixels / pos.viewportDimension;
    return (page - controllers.currentWeek).abs() <= 0.001;
  }

  void _onPageTick() {
    if (!mounted) return;
    _syncPositionListener();
    final bool nextSettled = _computeSettled();
    if (nextSettled != _settled) {
      setState(() => _settled = nextSettled);
    }
  }

  void _onNowTick() {
    if (!mounted) return;
    _settled = _computeSettled();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ClasstableWidgetState controllers =
        _controllers ?? ClasstableScope.of(context);

    if (widget.pageControl == null) {
      return ListenableBuilder(
        listenable: controllers.now,
        builder: (context, _) {
          final int currentWeek = controllers.currentWeek;
          final indicator = _buildIndicator(
            context: context,
            controllers: controllers,
            currentWeek: currentWeek,
          );
          if (indicator == null) return const SizedBox.shrink();
          return _fadeIndicator(
            indicator,
            visible: widget.singleIndex == currentWeek,
          );
        },
      );
    }

    final int currentWeek = controllers.currentWeek;
    final Positioned? indicator = _buildIndicator(
      context: context,
      controllers: controllers,
      currentWeek: currentWeek,
    );

    if (indicator == null) {
      return const SizedBox.shrink();
    }

    return _fadeIndicator(indicator, visible: _settled);
  }

  Widget _fadeIndicator(Positioned indicator, {required bool visible}) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: _CurrentTimeIndicatorLayer._fadeDuration,
      child: IgnorePointer(
        child: Stack(clipBehavior: Clip.none, children: [indicator]),
      ),
    );
  }

  Positioned? _buildIndicator({
    required BuildContext context,
    required ClasstableWidgetState controllers,
    required int currentWeek,
  }) {
    final DateTime weekStart = controllers.startDay
        .add(Duration(days: 7 * controllers.offset))
        .add(Duration(days: 7 * currentWeek));

    return CurrentTimeIndicator.build(
      context: context,
      now: controllers.currentTime,
      weekStart: weekStart,
      leftRow: widget.timeColumnWidth,
      blockWidth: (widget.maxWidth - widget.timeColumnWidth) / 7,

      /// The first period starts at the top of the grid, matching the class cards and time labels.
      blockHeight: (double count) => count * widget.blockUnit,
    );
  }
}
