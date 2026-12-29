import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_localizations.dart';
import '../theme.dart';

// Normalize feeds with Unix and Windows line breaks, preserving soft line breaks.
List<String> paragraphs(String text) => text
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .split(RegExp(r'\n(?:[ \t]*\n)+'))
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toList();

// Mobile reading controls follow RedPen's type size and three margin presets.
class ReadingOptions extends ChangeNotifier {
  double size = 17, line = 1.8;
  int margin = 0;
  bool book = false;
  TextStyle style(Color color, {double offset = 0}) => TextStyle(
    color: color,
    fontSize: size + offset,
    height: line,
    leadingDistribution: TextLeadingDistribution.even,
    fontFamily: book ? 'serif' : null,
    fontFamilyFallback: book ? const ['Noto Serif CJK SC', 'Noto Serif'] : null,
  );
  double paragraphGap(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(size) * .85).clamp(12.0, 24.0);
  double gap(BuildContext context) => padding(context).left;
  TextStyle headline(Color color, {bool lead = false}) => TextStyle(
    fontFamily: 'serif',
    fontFamilyFallback: const ['Noto Serif CJK SC', 'Noto Serif', 'serif'],
    color: color,
    fontWeight: FontWeight.w700,
    fontSize: size + (lead ? 12 : 10),
    letterSpacing: -.32,
    leadingDistribution: TextLeadingDistribution.even,
    height: 1.36,
  );
  TextStyle title(Color color) => style(
    color,
    offset: 2,
  ).copyWith(fontWeight: FontWeight.w600, height: 1.42);
  TextStyle subtitle(Color color) =>
      style(color, offset: -1).copyWith(height: (line - .15).clamp(1.44, 1.88));
  EdgeInsets padding(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final gap = inset(w);
    return EdgeInsets.fromLTRB(gap, 22, gap, 44);
  }

  // Let the measure follow the reader's type size on wider screens.
  double inset(double width) {
    final minGap = [21.0, 28.0, 36.0][margin];
    final measure = size * [39.0, 34.0, 29.0][margin];
    return ((width - measure) / 2).clamp(minGap, double.infinity);
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    size = (p.getDouble('reader.size') ?? 17).clamp(14, 24).toDouble();
    line = (p.getDouble('reader.line') ?? 1.8).clamp(1.4, 2.2).toDouble();
    margin = (p.getInt('reader.margin') ?? 0).clamp(0, 2);
    book = p.getBool('reader.book') ?? false;
    notifyListeners();
  }

  void update(void Function() edit) {
    edit();
    notifyListeners();
  }

  Future<void> save() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('reader.size', size);
    await p.setDouble('reader.line', line);
    await p.setInt('reader.margin', margin);
    await p.setBool('reader.book', book);
  }
}

final reading = ReadingOptions();

/// Keep the paragraph in the upper part of the page in place while reflowing.
/// Only mounted paragraphs participate, including in long, lazily built feeds.
class ReadingParagraph extends StatefulWidget {
  const ReadingParagraph({super.key, required this.child, this.last = false});
  final Widget child;
  final bool last;
  @override
  State<ReadingParagraph> createState() => _ReadingParagraphState();
}

class _ReadingParagraphState extends State<ReadingParagraph> {
  @override
  void initState() {
    super.initState();
    reading.addListener(_anchor);
  }

  @override
  void dispose() {
    reading.removeListener(_anchor);
    super.dispose();
  }

  void _anchor() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final scroll = Scrollable.of(context).position;
    if (!scroll.hasContentDimensions ||
        scroll.pixels <= 0 ||
        scroll.isScrollingNotifier.value) {
      return;
    }
    final viewport = RenderAbstractViewport.of(box);
    double top() => viewport.getOffsetToReveal(box, 0).offset;
    final oldTop = top();
    final depth = scroll.pixels + scroll.viewportDimension * .14 - oldTop;
    if (depth < 0 || depth >= box.size.height) return;
    final oldHeight = box.size.height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !box.attached || scroll.isScrollingNotifier.value) return;
      final shift = oldHeight > scroll.viewportDimension
          ? depth * (box.size.height / oldHeight - 1)
          : 0.0;
      final target = (scroll.pixels + top() - oldTop + shift).clamp(
        scroll.minScrollExtent,
        scroll.maxScrollExtent,
      );
      if ((target - scroll.pixels).abs() > .5) scroll.jumpTo(target);
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      bottom: widget.last ? 0 : reading.paragraphGap(context),
    ),
    child: widget.child,
  );
}

Future<void> readingPanel(BuildContext context, {String? preview}) async {
  final sample = preview?.trim();
  final excerpt = sample != null && sample.isNotEmpty
      ? sample.split('\n').first.trimRight()
      : tr(context, '早上 7 点，第一班渡轮从码头出发。过了海峡，船上的人陆续收起报纸。');
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => ListenableBuilder(
      listenable: reading,
      builder: (context, _) {
        final p = AppPalette.of(context);
        Widget segments(
          List<String> labels,
          int selected,
          void Function(int) choose,
        ) => Row(
          children: [
            for (int i = 0; i < labels.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Semantics(
                    selected: selected == i,
                    button: true,
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      constraints: const BoxConstraints(minHeight: 48),
                      decoration: BoxDecoration(
                        color: selected == i
                            ? p.selectionFill
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () => reading.update(() => choose(i)),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  labels[i],
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: selected == i
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: selected == i ? p.ink : p.secondary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
        Widget slider(
          String name,
          double value,
          double min,
          double max,
          int steps,
          void Function(double) set,
        ) => Row(
          children: [
            Text(name, style: TextStyle(color: p.ink, fontSize: 15)),
            Expanded(
              child: Slider(
                semanticFormatterCallback: (v) =>
                    '$name ${v.toStringAsFixed(max > 10 ? 0 : 1)}',
                value: value,
                min: min,
                max: max,
                divisions: steps,
                onChanged: (v) => reading.update(() => set(v)),
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                value.toStringAsFixed(max > 10 ? 0 : 1),
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 15,
                  color: p.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        );
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, '阅读排版'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => reading.update(() {
                        reading.size = 17;
                        reading.line = 1.8;
                        reading.margin = 0;
                        reading.book = false;
                      }),
                      child: Text(tr(context, '恢复默认')),
                    ),
                  ],
                ),
                LayoutBuilder(
                  builder: (context, box) {
                    final inset = reading.inset(box.maxWidth + 40);
                    return SizedBox(
                      height: 124,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: (inset - 20).clamp(
                              0.0,
                              box.maxWidth / 4,
                            ),
                          ),
                          child: Text(
                            excerpt,
                            maxLines:
                                (112 /
                                        (MediaQuery.textScalerOf(context)
                                                .scale(reading.size) *
                                            reading.line))
                                    .floor()
                                    .clamp(1, 3),
                            overflow: TextOverflow.ellipsis,
                            style: reading.style(p.ink),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                segments(
                  [tr(context, '黑体'), tr(context, '衬线')],
                  reading.book ? 1 : 0,
                  (i) => reading.book = i == 1,
                ),
                slider(
                  tr(context, '字号'),
                  reading.size,
                  14,
                  24,
                  10,
                  (v) => reading.size = v,
                ),
                slider(
                  tr(context, '行距'),
                  reading.line,
                  1.4,
                  2.2,
                  8,
                  (v) => reading.line = v,
                ),
                segments(
                  [tr(context, '宽行'), tr(context, '适中'), tr(context, '窄行')],
                  reading.margin,
                  (i) => reading.margin = i,
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  await reading.save();
}

class ReadingButton extends StatelessWidget {
  const ReadingButton({super.key, this.preview});
  final String? preview;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tr(context, '阅读排版'),
    icon: const Icon(Icons.text_fields_rounded, size: 22),
    onPressed: () => readingPanel(context, preview: preview),
  );
}
