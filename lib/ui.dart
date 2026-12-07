import 'package:material_ui/material_ui.dart';

import 'app_brand.dart';

class Surface extends StatelessWidget {
  const Surface({super.key, required this.child, this.padding = 20});
  final Widget child;
  final double padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: brandBorder),
      borderRadius: BorderRadius.circular(20),
    ),
    child: child,
  );
}

class ScreenHeading extends StatelessWidget {
  const ScreenHeading(this.title, this.description, {super.key});
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.headlineMedium),
      ),
      const SizedBox(height: 7),
      Text(description, style: const TextStyle(color: brandMuted, height: 1.5)),
    ],
  );
}

class Notice extends StatelessWidget {
  const Notice(this.message, {super.key, this.error = false});
  final String message;
  final bool error;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: error ? brandTint : const Color(0xffe8f3ed),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        message,
        style: TextStyle(color: error ? brandDeepRed : const Color(0xff235644)),
      ),
    ),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        height: compact ? 32 : 40,
        width: compact ? 32 : 40,
        decoration: BoxDecoration(
          color: brandRed,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(
          Icons.water_drop_rounded,
          color: Colors.white,
          size: compact ? 19 : 23,
        ),
      ),
      SizedBox(width: compact ? 6 : 9),
      Flexible(
        child: Text(
          appName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: compact ? 17 : 20,
            fontWeight: FontWeight.w800,
            letterSpacing: -.5,
          ),
        ),
      ),
    ],
  );
}
