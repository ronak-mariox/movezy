import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

Future<dynamic> pushTo(BuildContext context, Widget name) async {
  return await Navigator.push(
    context,
    CupertinoPageRoute(builder: (context) => name),
  );
}

void replaceRoute(BuildContext context, Widget name){
  Navigator.pushAndRemoveUntil(
    context,
    CupertinoPageRoute(builder: (context) => name),
        (Route<dynamic> route) => false,
  );
}
/// Back from a screen that may be the ONLY route on the stack — onboarding
/// steps are opened with [replaceRoute], which clears everything below them.
/// A plain Navigator.pop there removed the last route and left a black screen.
///
/// - Something to go back to → normal pop.
/// - Otherwise → open [fallback] (the previous onboarding step) if given.
/// - Otherwise (first step) → leave the app, like Android's own back button.
void safeBack(BuildContext context, {Widget Function()? fallback}) {
  final navigator = Navigator.of(context);
  if (navigator.canPop()) {
    navigator.pop();
    return;
  }
  if (fallback != null) {
    replaceRoute(context, fallback());
    return;
  }
  SystemNavigator.pop();
}
