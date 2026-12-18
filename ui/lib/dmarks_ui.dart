/// The dmarks web UI.
///
/// Logic that does not touch the DOM (the API client, the page state, the
/// route, formatting) lives in libraries without `package:web` imports, so
/// it is tested on the VM; the views are tested in Chrome.
library;

export 'src/add.dart' show AddForm, AddPhase, AddRequest, AddState, mergeForm;
export 'src/add_view.dart' show mountAdd;
export 'src/alike_view.dart' show mountAlike, notAlikeKey;
export 'src/api.dart' show Api, ApiException, ApiRequest, Cancelled, Reply, Send;
export 'src/app.dart' show mountApp, mountStatus;
export 'src/bookmarklet.dart' show bookmarklet, maxSelection;
export 'src/bookmarklet_view.dart' show mountBookmarklet;
export 'src/edit.dart' show Edit;
export 'src/editor.dart' show Editor;
export 'src/format.dart'
    show
        describeCheck,
        describeCount,
        describeCut,
        describeMerge,
        describeRetag,
        describeTags,
        displayTitle,
        formatCount,
        formatDate,
        matchingTags;
export 'src/help.dart' show KeyHelp;
export 'src/http.dart' show fetchSend;
export 'src/info.dart' show describeInfo;
export 'src/keys.dart' show bindKeys, keyGroups;
export 'src/list_view.dart' show bookmarkRow, mountList, openBookmark;
export 'src/merge_dialog.dart' show MergeDialog;
export 'src/prompt.dart' show Prompt;
export 'src/retag_dialog.dart' show RetagDialog, tagsAmong;
export 'src/route.dart' show Route, View;
export 'src/shell.dart' show mountToast;
export 'src/sidebar.dart' show mountSidebar;
export 'src/state.dart' show AppState, Notice;
export 'src/tag_field.dart' show TagField;
export 'src/tags_view.dart' show mountTags;
