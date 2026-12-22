import 'package:flutter/material.dart';

/// Windows at least this wide (desktop, large tablets) get the side menu.
const double kWideLayout = 840;

/// Keeps a page that was designed for a phone at a readable width on wide
/// windows, centred on [background]. Narrower windows are left untouched.
///
/// Descendants see the column's width in MediaQuery, so sizes worked out
/// from the screen (chat bubbles, for one) follow the column instead.
class PageColumn extends StatelessWidget {
  const PageColumn({
    super.key,
    required this.child,
    this.maxWidth = 760,
    this.background,
  });

  final Widget child;
  final double maxWidth;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth > maxWidth ? maxWidth : box.maxWidth;
        final mq = MediaQuery.of(context);
        // The tree keeps one shape at every width, so resizing a window
        // never resets the page inside it.
        return ColoredBox(
          color: background ?? Theme.of(context).scaffoldBackgroundColor,
          child: Center(
            child: SizedBox(
              width: width,
              height: box.maxHeight,
              child: MediaQuery(
                data: mq.copyWith(size: Size(width, mq.size.height)),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
