import 'package:material_ui/material_ui.dart';

/// Page-level route observer shared by the app navigator.
///
/// Screens use it to react when they are revealed again, for example to focus
/// the composer when returning from Settings or the Ops panel.
final routeObserver = RouteObserver<PageRoute<dynamic>>();
