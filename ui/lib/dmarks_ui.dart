/// The dmarks web UI.
///
/// Logic that does not touch the DOM lives under `src/state/` and is
/// exported by `state.dart`, so it is tested on the VM; the views and
/// dialogs are tested in Chrome.
library;

export 'src/app.dart' show mountApp, mountStatus;
export 'src/dialogs/editor.dart' show Editor;
export 'src/dialogs/help.dart' show KeyHelp;
export 'src/dialogs/merge_dialog.dart' show MergeDialog;
export 'src/dialogs/prompt.dart' show Prompt;
export 'src/dialogs/retag_dialog.dart' show RetagDialog;
export 'src/http.dart' show fetchSend;
export 'src/keys.dart' show bindKeys, keyGroups;
export 'src/tag_field.dart' show TagField;
export 'src/views/add_view.dart' show mountAdd;
export 'src/views/alike_view.dart' show mountAlike, notAlikeKey;
export 'src/views/bookmarklet_view.dart' show mountBookmarklet;
export 'src/views/list_view.dart' show bookmarkRow, mountList, openBookmark;
export 'src/views/shell.dart' show mountToast;
export 'src/views/sidebar.dart' show mountSidebar;
export 'src/views/tags_view.dart' show mountTags;
export 'state.dart';
