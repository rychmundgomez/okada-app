import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'theme.dart';

export 'theme.dart';

bool reduceMotion(BuildContext c) => MediaQuery.disableAnimationsOf(c);

/// Text follows the phone's size setting, but big headings and fares grow less
/// than small text, so words do not break across lines.
class _SoftScaler extends TextScaler {
  const _SoftScaler(this.phone);
  final TextScaler phone;

  @override
  double scale(double fontSize) {
    final wanted = phone.scale(fontSize) / fontSize;
    final limit = fontSize >= 24
        ? 1.2
        : fontSize <= 17
            ? 1.8
            : 1.8 - (fontSize - 17) / 7 * 0.6;
    return fontSize * (wanted > limit ? limit : wanted);
  }

  @override
  double get textScaleFactor => scale(16) / 16;

  @override
  bool operator ==(Object other) => other is _SoftScaler && other.phone == phone;

  @override
  int get hashCode => phone.hashCode;
}

/// Goes in `MaterialApp.builder`.
Widget okadaTextScale(BuildContext context, Widget? child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: _SoftScaler(MediaQuery.textScalerOf(context))),
      child: child ?? const SizedBox.shrink(),
    );

/// True when the phone's text size is set very large. Pages then let the
/// buttons scroll with the content instead of pinning them to the bottom.
bool largeText(BuildContext c) => MediaQuery.textScalerOf(c).scale(16) > 22;

// ------------------------------------------------------------------ pictures

/// One of the icons in assets/icons (Lucide).
class AppIcon extends StatelessWidget {
  const AppIcon(this.name, {super.key, this.size = 24, this.color = OkadaColors.forest});

  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/icons/$name.svg',
        width: size,
        height: size,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
        excludeFromSemantics: true,
      );
}

class Illustration extends StatelessWidget {
  const Illustration(
    this.name, {
    super.key,
    this.height,
    this.width,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
  });

  final String name;
  final double? height;
  final double? width;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/illustrations/$name.svg',
        height: height,
        width: width,
        fit: fit,
        alignment: alignment,
        excludeFromSemantics: true,
      );
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.width = 104, this.white = false});

  final double width;
  final bool white;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
        'assets/logos/okada-wordmark-${white ? 'white' : 'forest'}.svg',
        width: width,
        semanticsLabel: 'OKADA',
      );
}

// ------------------------------------------------------------------- buttons

enum ButtonKind { primary, outline, text, dangerOutline, dangerText, white }

class AppButton extends StatelessWidget {
  const AppButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.kind = ButtonKind.primary,
    this.icon,
    this.busy = false,
    this.big = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final String? icon;
  final bool busy;

  /// 66 px high, for the buttons a rider presses on the road.
  final bool big;

  @override
  Widget build(BuildContext context) {
    final action = busy ? null : onPressed;
    final off = onPressed == null;
    final (fg, bg, border) = switch (kind) {
      ButtonKind.primary => (OkadaColors.white, OkadaColors.forest, null),
      ButtonKind.outline => (OkadaColors.forest, null, OkadaColors.forest),
      ButtonKind.text => (OkadaColors.forest, null, null),
      ButtonKind.dangerOutline => (OkadaColors.alert, null, OkadaColors.alert),
      ButtonKind.dangerText => (OkadaColors.alert, null, null),
      ButtonKind.white => (OkadaColors.forest, OkadaColors.white, null),
    };
    final color = off ? OkadaColors.muted : fg;
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(48, big ? 66 : 54)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
      foregroundColor: WidgetStatePropertyAll(color),
      backgroundColor: bg == null ? null : WidgetStatePropertyAll(off ? OkadaColors.neutral : bg),
      side: border == null
          ? null
          : WidgetStatePropertyAll(BorderSide(color: off ? OkadaColors.fieldBorder : border, width: 1.5)),
      textStyle: WidgetStatePropertyAll(big ? OkadaText.button.copyWith(fontSize: 19) : OkadaText.button),
    );
    final child = busy
        ? SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: fg, semanticsLabel: 'Please wait'),
          )
        : Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[AppIcon(icon!, size: big ? 24 : 22, color: color), const SizedBox(width: 10)],
            Flexible(child: Text(label, textAlign: TextAlign.center)),
          ]);
    return switch (kind) {
      ButtonKind.primary || ButtonKind.white => FilledButton(onPressed: action, style: style, child: child),
      ButtonKind.outline || ButtonKind.dangerOutline => OutlinedButton(onPressed: action, style: style, child: child),
      ButtonKind.text || ButtonKind.dangerText => TextButton(onPressed: action, style: style, child: child),
    };
  }
}

/// Two buttons side by side, or stacked when the text is too large to share a row.
class ButtonPair extends StatelessWidget {
  const ButtonPair(this.first, this.second, {super.key});
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    if (largeText(context)) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [first, const SizedBox(height: 10), second]);
    }
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: first),
        const SizedBox(width: 10),
        Expanded(child: second),
      ]),
    );
  }
}

/// Square leaf-green button for Call and Message.
class SquareButton extends StatelessWidget {
  const SquareButton({super.key, required this.icon, required this.label, required this.onPressed});
  final String icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: OkadaColors.leaf,
          borderRadius: BorderRadius.circular(kButtonRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: SizedBox(width: 48, height: 48, child: Center(child: AppIcon(icon))),
          ),
        ),
      );
}

/// White button that sits on the map.
class MapButton extends StatelessWidget {
  const MapButton({super.key, required this.icon, required this.label, required this.onPressed, this.color});
  final String icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: MapCard(
          onTap: onPressed,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(child: AppIcon(icon, color: color ?? OkadaColors.ink)),
          ),
        ),
      );
}

/// White card with the soft map shadow.
class MapCard extends StatelessWidget {
  const MapCard({super.key, required this.child, this.onTap, this.color = OkadaColors.white});
  final Widget child;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kButtonRadius),
          boxShadow: const [BoxShadow(color: Color(0x2904331D), blurRadius: 10, offset: Offset(0, 2))],
        ),
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(kButtonRadius),
          clipBehavior: Clip.antiAlias,
          child: onTap == null ? child : InkWell(onTap: onTap, child: child),
        ),
      );
}

/// The OKADA name on the map.
class WordmarkChip extends StatelessWidget {
  const WordmarkChip({super.key});

  @override
  Widget build(BuildContext context) => const MapCard(
        child: Padding(padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: Wordmark()),
      );
}

/// Plain green text that can be tapped, lined up with the text around it.
class TextLink extends StatelessWidget {
  const TextLink(this.label, {super.key, required this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: Text(label, style: archivo(16, weight: 650, color: OkadaColors.forest)),
          ),
        ),
      );
}

// --------------------------------------------------------------------- pages

/// Back arrow, title and an optional action.
class TopBar extends StatelessWidget {
  const TopBar({super.key, this.title, this.onBack, this.trailing, this.close = false, this.color = OkadaColors.ink});

  final String? title;
  final VoidCallback? onBack;
  final Widget? trailing;
  final bool close;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final back = onBack ?? () => Navigator.of(context).maybePop();
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 12, 0),
        child: Row(children: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: close ? 'Close' : 'Back',
            icon: AppIcon(close ? 'x' : 'arrow-left', color: color),
            onPressed: back,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: title == null
                ? const SizedBox.shrink()
                : Text(title!,
                    style: OkadaText.bar.copyWith(color: color), maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          if (trailing != null) trailing!,
        ]),
      ),
    );
  }
}

/// A plain page: header, scrolling content and buttons at the bottom.
class PinnedPage extends StatelessWidget {
  const PinnedPage({
    super.key,
    this.header,
    required this.children,
    this.actions = const [],
    this.color = OkadaColors.white,
    this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 20),
    this.onRefresh,
    this.actionPadding = const EdgeInsets.fromLTRB(20, 12, 20, 20),
  });

  final Widget? header;
  final List<Widget> children;
  final List<Widget> actions;
  final Color color;
  final EdgeInsets padding;
  final EdgeInsets actionPadding;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final buttons = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(height: 10), actions[i]],
      ],
    );
    final scrollButtons = largeText(context);
    Widget list = ListView(
      padding: EdgeInsets.zero,
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      children: [
        Padding(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
        if (scrollButtons && actions.isNotEmpty) Padding(padding: actionPadding, child: buttons),
      ],
    );
    if (onRefresh != null) list = RefreshIndicator(onRefresh: onRefresh!, child: list);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ThemeData.estimateBrightnessForColor(color) == Brightness.dark ? kLightStatusBar : kDarkStatusBar,
      child: Scaffold(
        backgroundColor: color,
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (header != null) header!,
            Expanded(child: list),
            if (!scrollButtons && actions.isNotEmpty) Padding(padding: actionPadding, child: buttons),
          ]),
        ),
      ),
    );
  }
}

/// White sheet at the bottom of a map. Long content scrolls, buttons stay.
class SheetPanel extends StatelessWidget {
  const SheetPanel(
      {super.key,
      required this.child,
      this.actions,
      this.maxHeightFactor = 0.72,
      this.safeBottom = true,
      this.alwaysPin = false});

  final Widget child;
  final Widget? actions;
  final double maxHeightFactor;
  final bool safeBottom;

  /// Keep the buttons in view even with very large text (riders on the road).
  final bool alwaysPin;

  @override
  Widget build(BuildContext context) {
    final pinned = actions != null && (alwaysPin || !largeText(context));
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor),
      decoration: const BoxDecoration(
        color: OkadaColors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(kSheetRadius)),
        boxShadow: [BoxShadow(color: Color(0x2404331D), blurRadius: 20, offset: Offset(0, -4))],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          top: false,
          bottom: safeBottom,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(20, 20, 20, pinned ? 0 : 16),
                child:
                    Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  child,
                  if (actions != null && !pinned) ...[const SizedBox(height: 14), actions!],
                ]),
              ),
            ),
            if (pinned) Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 16), child: actions!),
          ]),
        ),
      ),
    );
  }
}

/// Map behind, sheet in front. Tells the map how tall the sheet is so pins,
/// routes and the Google logo stay visible above it.
class MapWithSheet extends StatefulWidget {
  const MapWithSheet({super.key, required this.map, required this.sheet, this.top = const [], this.aboveSheet});

  final Widget Function(EdgeInsets padding) map;
  final Widget sheet;

  /// Placed at the top of the map, inside the safe area.
  final List<Widget> top;

  /// Placed just above the sheet, on the right.
  final Widget? aboveSheet;

  @override
  State<MapWithSheet> createState() => _MapWithSheetState();
}

class _MapWithSheetState extends State<MapWithSheet> {
  double _sheet = 0;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final bottom = (_sheet - kSheetRadius).clamp(0.0, double.infinity);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: kDarkStatusBar,
      child: Stack(children: [
        Positioned.fill(child: widget.map(EdgeInsets.only(top: top + 56, bottom: bottom))),
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.top),
          ),
        ),
        if (widget.aboveSheet != null && _sheet > 0)
          Positioned(right: 16, bottom: _sheet + 16, child: widget.aboveSheet!),
        Align(
          alignment: Alignment.bottomCenter,
          child: _SizeReporter(
            onHeight: (h) {
              if (mounted && (h - _sheet).abs() > 1) setState(() => _sheet = h);
            },
            child: widget.sheet,
          ),
        ),
      ]),
    );
  }
}

class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onHeight, required super.child});
  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeReporter(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderSizeReporter renderObject) => renderObject.onHeight = onHeight;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onHeight);
  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (size.height == _last) return;
    _last = size.height;
    final h = size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) => onHeight(h));
  }
}

// ---------------------------------------------------------------------- rows

/// Icon, title, subtitle and something on the right, with a thin line below.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.divider = true,
    this.iconColor = OkadaColors.forest,
    this.chevron = true,
  });

  final String? icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool divider;
  final Color iconColor;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final stack = trailing != null && largeText(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: divider ? const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))) : null,
        child: Row(children: [
          if (icon != null) ...[AppIcon(icon!, size: 22, color: iconColor), const SizedBox(width: 16)],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: OkadaText.row),
                if (subtitle != null && subtitle!.isNotEmpty) Text(subtitle!, style: OkadaText.small),
                if (stack) Padding(padding: const EdgeInsets.only(top: 6), child: trailing!),
              ],
            ),
          ),
          if (trailing != null && !stack) ...[const SizedBox(width: 12), trailing!],
          if (trailing == null && onTap != null && chevron) ...[
            const SizedBox(width: 8),
            const AppIcon('chevron-right', size: 22, color: OkadaColors.muted),
          ],
        ]),
      ),
    );
  }
}

/// Muted label on the left, value on the right.
class ValueRow extends StatelessWidget {
  const ValueRow(this.label, this.value, {super.key, this.strong = false, this.divider = true});

  final String label;
  final String value;
  final bool strong;
  final bool divider;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minHeight: 45),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: divider ? const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))) : null,
        child: LayoutBuilder(
          builder: (context, box) => Row(children: [
            Expanded(child: Text(label, style: strong ? OkadaText.money : OkadaText.bodyMuted.copyWith(height: 1.3))),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * 0.66),
              child: Text(value, style: OkadaText.money, textAlign: TextAlign.right),
            ),
          ]),
        ),
      );
}

/// Heading of a group in a list, e.g. "This week".
class GroupLabel extends StatelessWidget {
  const GroupLabel(this.text, {super.key, this.top = 20});
  final String text;
  final double top;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: EdgeInsets.only(top: top, bottom: 6), child: Text(text, style: OkadaText.group));
}

enum Tone { good, waiting, alert, neutral, solid }

/// Small status label, e.g. "Added" or "Payment due".
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.label, {super.key, this.tone = Tone.good});
  final String label;
  final Tone tone;

  @override
  Widget build(BuildContext context) {
    final (fg, bg) = switch (tone) {
      Tone.good => (OkadaColors.forest, OkadaColors.leaf),
      Tone.waiting => (OkadaColors.waiting, OkadaColors.waitingSoft),
      Tone.alert => (OkadaColors.alert, OkadaColors.alertSoft),
      Tone.neutral => (const Color(0xFF3B4A41), OkadaColors.neutral),
      Tone.solid => (OkadaColors.white, OkadaColors.forest),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
      child: Text(label, style: archivo(13, weight: 650, color: fg, height: 1.3)),
    );
  }
}

class PlateChip extends StatelessWidget {
  const PlateChip(this.plate, {super.key, this.big = false});
  final String plate;
  final bool big;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Number plate $plate',
        excludeSemantics: true,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: big ? 7 : 5),
          decoration: BoxDecoration(
            color: OkadaColors.white,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: OkadaColors.ink, width: 2),
          ),
          child: Text(
            plate.toUpperCase(),
            style: archivo(big ? 23 : 19, weight: 700, width: 92, height: 1.2, spacing: 0.5, tabular: true),
          ),
        ),
      );
}

class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.size = 56});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    final initials = parts.isEmpty ? '' : (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: OkadaColors.forest),
      child: initials.isEmpty
          ? AppIcon('user-round', color: OkadaColors.white, size: size * 0.45)
          : Text(
              initials,
              textScaler: TextScaler.noScaling,
              style: archivo(size * 0.34, weight: 650, color: OkadaColors.white, height: 1),
            ),
    );
  }
}

/// "4.8 from 120 rides", or "New" when nobody has rated yet.
class RatingLine extends StatelessWidget {
  const RatingLine({super.key, required this.rating, required this.count});
  final Object? rating;
  final Object? count;

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse('$count') ?? 0;
    if (n == 0) return Text('No ratings yet', style: OkadaText.small);
    final avg = (num.tryParse('$rating') ?? 0).toStringAsFixed(1);
    final text = Text('$avg from $n ${n == 1 ? 'rating' : 'ratings'}', style: OkadaText.small);
    final large = largeText(context);
    final row = Row(mainAxisSize: MainAxisSize.min, children: [
      const AppIcon('star-filled', size: 14),
      const SizedBox(width: 6),
      large ? Flexible(child: text) : text,
    ]);
    return large ? row : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: row);
  }
}

/// Small label with a bold value under it.
class StatCell extends StatelessWidget {
  const StatCell(this.label, this.value, {super.key, this.note});
  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: OkadaText.small),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: archivo(20, weight: 700, height: 1.3, tabular: true)),
        ),
        if (note != null) Text(note!, style: archivo(13, color: OkadaColors.muted)),
      ]);
}

/// Stats side by side; they wrap when the text is large.
class StatRow extends StatelessWidget {
  const StatRow(this.cells, {super.key});
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) {
    if (largeText(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final c in cells) Padding(padding: const EdgeInsets.only(bottom: 10), child: c),
      ]);
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < cells.length; i++) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: cells[i])],
    ]);
  }
}

/// One choice in a list, with a round mark.
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: Material(
          color: OkadaColors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kButtonRadius),
            side: BorderSide(color: selected ? OkadaColors.forest : OkadaColors.fieldBorder, width: selected ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 58),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Container(
                    width: 21,
                    height: 21,
                    padding: const EdgeInsets.all(3.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: selected ? OkadaColors.forest : OkadaColors.muted, width: 1.4),
                    ),
                    child: selected
                        ? const DecoratedBox(
                            decoration: BoxDecoration(shape: BoxShape.circle, color: OkadaColors.forest))
                        : null,
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: Text(label, style: OkadaText.row)),
                ]),
              ),
            ),
          ),
        ),
      );
}

/// Label above a text field.
class LabeledField extends StatelessWidget {
  const LabeledField({super.key, required this.label, required this.child, this.help});
  final String label;
  final Widget child;
  final String? help;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(label, style: OkadaText.label),
        const SizedBox(height: 7),
        child,
        if (help != null) ...[const SizedBox(height: 6), Text(help!, style: OkadaText.small)],
      ]);
}

// -------------------------------------------------- loading, empty and errors

class ErrorLine extends StatelessWidget {
  const ErrorLine(this.message, {super.key, this.top = 12});
  final String? message;
  final double top;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: OkadaColors.alertSoft, borderRadius: BorderRadius.circular(kButtonRadius)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const AppIcon('circle-alert', size: 20, color: OkadaColors.alert),
            const SizedBox(width: 10),
            Expanded(child: Text(message!, style: archivo(15, weight: 500, color: OkadaColors.alert))),
          ]),
        ),
      ),
    );
  }
}

/// Empty or failed list.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.text, this.onRetry});
  final String icon;
  final String title;
  final String? text;
  final VoidCallback? onRetry;

  factory EmptyState.error(String title, VoidCallback onRetry) =>
      EmptyState(icon: 'cloud-off', title: title, text: 'Check your network and try again.', onRetry: onRetry);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AppIcon(icon, size: 30, color: OkadaColors.muted),
          const SizedBox(height: 12),
          Text(title, style: OkadaText.section),
          if (text != null) ...[const SizedBox(height: 4), Text(text!, style: OkadaText.bodyMuted)],
          if (onRetry != null) ...[
            const SizedBox(height: 16),
            AppButton('Try again', kind: ButtonKind.outline, onPressed: onRetry),
          ],
        ]),
      );
}

/// Grey shape that stands in for content while it loads.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height = 16, this.radius = 5});
  final double? width;
  final double height;
  final double radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(OkadaColors.neutral, OkadaColors.line, reduceMotion(context) ? 0 : _c.value),
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        ),
      );
}

/// Rows shaped like a list that is loading.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 5});
  final int rows;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Loading',
        child: Column(children: [
          for (var i = 0; i < rows; i++)
            Container(
              height: 76,
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))),
              child: const Row(children: [
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Skeleton(width: 170), SizedBox(height: 9), Skeleton(width: 110, height: 12)],
                  ),
                ),
                Skeleton(width: 70),
              ]),
            ),
        ]),
      );
}

void showMessage(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Asks before something that cannot be undone. True when confirmed.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String text,
  required String confirm,
  String cancel = 'Go back',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actionsOverflowButtonSpacing: 4,
      actions: [
        AppButton(cancel, kind: ButtonKind.text, onPressed: () => Navigator.pop(context, false)),
        AppButton(confirm, kind: ButtonKind.dangerOutline, onPressed: () => Navigator.pop(context, true)),
      ],
    ),
  );
  return ok == true;
}

/// Asks for a short text. Null when closed.
Future<String?> askText(BuildContext context, {required String title, required String confirm, String? hint}) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, maxLines: 3, decoration: InputDecoration(hintText: hint)),
      actionsOverflowButtonSpacing: 4,
      actions: [
        AppButton('Cancel', kind: ButtonKind.text, onPressed: () => Navigator.pop(context)),
        AppButton(confirm, onPressed: () => Navigator.pop(context, c.text.trim())),
      ],
    ),
  );
}

/// Text tabs with a line under the chosen one.
class UnderlineTabs extends StatelessWidget {
  const UnderlineTabs({super.key, required this.labels, required this.index, required this.onTap});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: OkadaColors.line))),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (var i = 0; i < labels.length; i++)
              Semantics(
                button: true,
                selected: i == index,
                child: InkWell(
                  onTap: () => onTap(i),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                    margin: const EdgeInsets.only(right: 20),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(width: 3, color: i == index ? OkadaColors.forest : Colors.transparent),
                      ),
                    ),
                    child: Text(
                      labels[i],
                      style: archivo(
                        15,
                        weight: i == index ? 700 : 500,
                        color: i == index ? OkadaColors.forest : OkadaColors.muted,
                        height: 1.3,
                      ),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
}
