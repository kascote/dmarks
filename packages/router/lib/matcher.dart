/// Pure Dart path matching, specificity precedence and URL building.
///
/// Import this library when you only need route matching without `package:web`
/// (for example in VM tests or server code).
library;

export 'src/matcher.dart'
    show
        Allow,
        Cancel,
        Guard,
        NavGuard,
        Navigation,
        Redirect,
        Route,
        RouteLocation,
        RouteMatch,
        RouteMatcher,
        buildPath,
        buildUrl,
        normalizePath;
