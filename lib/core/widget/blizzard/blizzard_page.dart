import 'package:hiddify/core/widget/blizzard/blizzard_backdrop.dart';
import 'package:hiddify/core/widget/blizzard/blizzard_presentation.dart';
import 'package:material_ui/material_ui.dart';

/// A route with its own dimmed Aurora scene. Material layouts keep their original scaffold.
class BlizzardPage extends StatelessWidget {
  const BlizzardPage({
    super.key,
    this.appBar,
    required this.body,
    this.bottomNavigationBar,
    this.floatingActionButton,
    this.backdrop,
  });

  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? bottomNavigationBar;
  final Widget? floatingActionButton;
  final Widget? backdrop;

  @override
  Widget build(BuildContext context) {
    final aurora = BlizzardPresentation.isActive(context);
    final page = Scaffold(
      backgroundColor: aurora || backdrop != null ? Colors.transparent : null,
      appBar: appBar,
      body: body,
      bottomNavigationBar: bottomNavigationBar,
      floatingActionButton: floatingActionButton,
    );
    if (backdrop case final background?) {
      return Stack(fit: StackFit.expand, children: [background, page]);
    }
    return aurora ? BlizzardBackdrop(child: page) : page;
  }
}
