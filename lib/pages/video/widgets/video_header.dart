/*
 * This file is part of PiliPlus
 *
 * PiliPlus is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * PiliPlus is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with PiliPlus.  If not, see <https://www.gnu.org/licenses/>.
 */

// ignore_for_file: library_private_types_in_public_api

import 'dart:math' as math;

import 'package:PiliPlus/common/style.dart';
import 'package:flutter/foundation.dart'
    show clampDouble, precisionErrorTolerance;
import 'package:flutter/rendering.dart'
    show SliverGeometry, RenderSliverSingleBoxAdapter;
import 'package:material_ui/material_ui.dart';
import 'package:piliplus_share/video_box_constraints.dart';

const _kMinExtent = kToolbarHeight;

class VideoHeader extends SingleChildRenderObjectWidget {
  const VideoHeader({
    super.key,
    required this.isVertical,
    required this.isFullScreen,
    required this.padding,
    required this.isPlaying,
    required this.onPinnedHeight,
    required super.child,
  });

  final bool isVertical;
  final bool isFullScreen;
  final EdgeInsets padding;
  final bool isPlaying;
  final ValueChanged<double> onPinnedHeight;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderVideoHeader(
      isVertical: isVertical,
      isFullScreen: isFullScreen,
      padding: padding,
      isPlaying: isPlaying,
      onPinnedHeight: onPinnedHeight,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderVideoHeader renderObject,
  ) {
    renderObject
      ..padding = padding
      ..isPlaying = isPlaying
      ..onPinnedHeight = onPinnedHeight
      ..isVertical = isVertical
      ..isFullScreen = isFullScreen;
  }
}

class _RenderVideoHeader extends RenderSliverSingleBoxAdapter {
  _RenderVideoHeader({
    required this._isVertical,
    required this._isFullScreen,
    required this._padding,
    required this._isPlaying,
    required this.onPinnedHeight,
  });

  ValueChanged<double> onPinnedHeight;

  EdgeInsets _padding;
  set padding(EdgeInsets value) {
    if (_padding == value) return;
    _padding = value;
    markNeedsLayout();
  }

  bool _isPlaying;
  set isPlaying(bool value) {
    if (_isPlaying == value) return;
    _isPlaying = value;
    markNeedsLayout();
  }

  bool _isFullScreen;
  bool get isFullScreen => _isFullScreen;
  set isFullScreen(bool value) {
    if (_isFullScreen == value) return;
    _isFullScreen = value;
    markNeedsLayout();
  }

  bool _isVertical;
  bool get isVertical => _isVertical;
  set isVertical(bool value) {
    if (_isVertical == value) return;
    _isVertical = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    final width = constraints.crossAxisExtent;
    final viewportHeight = constraints.viewportMainAxisExtent;

    final double videoHeight, minVideoHeight, pinnedHeight;
    if (isFullScreen) {
      videoHeight = minVideoHeight = pinnedHeight = viewportHeight;
    } else {
      final shortestSide = math.min(width, viewportHeight + _padding.top);
      final normalHeight = math.max(
        _kMinExtent,
        shortestSide / Style.aspectRatio16x9,
      );
      if (isVertical) {
        // The top inset is already outside this viewport. Even a nearly square
        // window needs room below the player for the tabs and a scroll target.
        videoHeight = math.max(
          _kMinExtent,
          (viewportHeight - _padding.bottom) * 0.65,
        );
        minVideoHeight = math.min(normalHeight, videoHeight);
      } else {
        videoHeight = minVideoHeight = normalHeight;
      }
      pinnedHeight = _isPlaying ? minVideoHeight : _kMinExtent;
    }
    onPinnedHeight(pinnedHeight);

    // Keep the reader's offset on play/resume. Only reveal enough of a
    // collapsed player to satisfy the new minimum, without moving the list.
    final maxScroll = videoHeight - pinnedHeight;
    final offset = constraints.scrollOffset;
    if (offset - maxScroll > precisionErrorTolerance) {
      geometry = SliverGeometry(scrollOffsetCorrection: maxScroll - offset);
      return;
    }

    final childExtent = math.max(pinnedHeight, videoHeight - offset);
    child!.layout(
      VideoBoxConstraints.tightFor(
        width: width,
        height: childExtent,
        videoHeight: videoHeight,
        minVideoHeight: minVideoHeight,
      ),
    );
    final remaining = math.max(
      0.0,
      constraints.remainingPaintExtent - constraints.overlap,
    );
    final layoutExtent = clampDouble(videoHeight - offset, 0.0, remaining);
    geometry = SliverGeometry(
      scrollExtent: videoHeight,
      paintOrigin: constraints.overlap,
      paintExtent: math.min(childExtent, remaining),
      layoutExtent: layoutExtent,
      maxPaintExtent: videoHeight,
      maxScrollObstructionExtent: pinnedHeight,
      cacheExtent: layoutExtent > 0.0
          ? -constraints.cacheOrigin + layoutExtent
          : layoutExtent,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child != null && geometry!.visible) {
      context.paintChild(child!, offset);
    }
  }

  @override
  double childMainAxisPosition(RenderBox child) => 0.0;
}
