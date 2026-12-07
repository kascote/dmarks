/// The dmarks web UI.
///
/// Logic that does not touch the DOM (the API client, the page state, the
/// route, formatting) lives in libraries without `package:web` imports, so
/// it is tested on the VM; the views are tested in Chrome.
library;

export 'src/api.dart' show Api, ApiException, ApiRequest, Cancelled, Reply, Send;
export 'src/app.dart' show mountApp, mountStatus;
export 'src/edit.dart' show Edit;
export 'src/editor.dart' show Editor;
export 'src/format.dart' show describeCheck, describeShown, displayTitle, formatCount, formatDate, matchingTags;
export 'src/http.dart' show fetchSend;
export 'src/info.dart' show describeInfo;
export 'src/keys.dart' show bindKeys, keyHints;
export 'src/list_view.dart' show bookmarkRow, mountList, openBookmark;
export 'src/prompt.dart' show Prompt;
export 'src/route.dart' show Route, View;
export 'src/shell.dart' show mountNav, mountToast;
export 'src/state.dart' show AppState, Notice;
export 'src/tags_view.dart' show mountTags;
