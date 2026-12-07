/// The dmarks web UI (browser only).
///
/// Logic that does not touch the DOM lives in libraries without
/// `package:web` imports (such as `src/info.dart`), so it is tested on the VM;
/// DOM behaviour is tested in Chrome.
library;

export 'src/app.dart' show fetchJson, mountStatus;
export 'src/info.dart' show describeInfo;
