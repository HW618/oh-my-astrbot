import 'package:material_ui/material_ui.dart';

/// Page-level route observer shared by the app navigator.
///
/// Screens use it to react when they are revealed again, for example to focus
/// the composer when returning from Settings or the Ops panel.
final routeObserver = RouteObserver<PageRoute<dynamic>>();

/// Tracks every navigator route (pages, dialogs, bottom sheets, popup menus)
/// so native Android chrome can hide immediately whenever any overlay sits
/// above the chat surface.
class ChatOverlayObserver extends NavigatorObserver {
  final List<Route<dynamic>> _stack = [];

  /// The current topmost route in the observed [Navigator].
  final ValueNotifier<Route<dynamic>?> topRoute = ValueNotifier<Route<dynamic>?>(null);

  void _notifyTop() {
    final next = _stack.isEmpty ? null : _stack.last;
    if (topRoute.value != next) {
      topRoute.value = next;
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute != null && !_stack.contains(previousRoute)) {
      _stack.add(previousRoute);
    }
    _stack.remove(route);
    _stack.add(route);
    _notifyTop();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _stack.remove(route);
    if (_stack.isEmpty && previousRoute != null) {
      _stack.add(previousRoute);
    }
    _notifyTop();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _stack.remove(route);
    if (_stack.isEmpty && previousRoute != null) {
      _stack.add(previousRoute);
    }
    _notifyTop();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    final index = oldRoute == null ? -1 : _stack.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute != null) {
        _stack[index] = newRoute;
      } else {
        _stack.removeAt(index);
      }
    } else if (newRoute != null) {
      _stack.add(newRoute);
    }
    _notifyTop();
  }
}

final chatOverlayObserver = ChatOverlayObserver();
