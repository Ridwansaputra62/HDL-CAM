import 'package:flutter/material.dart';

/// Global RouteObserver to monitor route navigation across the app
/// allowing CameraScreen to cleanly pause/resume camera hardware when covered by other screens.
final RouteObserver<PageRoute> appRouteObserver = RouteObserver<PageRoute>();
