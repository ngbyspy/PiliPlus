import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Retains the existing sidebar column and consumes each safe inset once.
/// The drawer's destinations start below its 4:5 header, while the narrow
/// rail keeps the original groupAlignment of 0.5.
class IpadGlassSidebarLayout extends StatelessWidget {
  const IpadGlassSidebarLayout({
    super.key,
    required this.header,
    required this.buttons,
    required this.drawer,
    required this.hideLabels,
    required this.viewPadding,
  });

  final Widget header;
  final Widget buttons;
  final bool drawer;
  final bool hideLabels;
  final EdgeInsets viewPadding;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: (drawer && !hideLabels ? 130.0 : 80.0) + viewPadding.left,
    child: Padding(
      padding: EdgeInsets.only(top: drawer ? 25 : 0),
      child: Padding(
        padding: EdgeInsets.only(
          left: viewPadding.left,
          top: viewPadding.top,
          bottom: drawer ? 0 : viewPadding.bottom,
        ),
        child: drawer
            ? Column(
                children: [
                  Expanded(
                    flex: 4,
                    child: SingleChildScrollView(child: header),
                  ),
                  Expanded(
                    flex: 5,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: buttons,
                    ),
                  ),
                ],
              )
            : LayoutBuilder(
                builder: (context, constraints) => Column(
                  children: [
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: math.max(0, constraints.maxHeight - 60),
                      ),
                      child: SingleChildScrollView(child: header),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Align(
                        alignment: const Alignment(0, .5),
                        child: buttons,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    ),
  );
}
