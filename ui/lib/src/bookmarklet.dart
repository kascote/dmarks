/// The `javascript:` URL of a bookmarklet for the dmarks server at [origin]
/// (such as `http://localhost:8080`): clicked on a page, it opens that
/// server's `/add` page in a popup with the page's URL, title and selected
/// text. With [later], the popup starts with to-read checked and Save
/// focused, so Enter saves it to read later.
///
/// The popup only fills a form: nothing is saved until it is submitted, so
/// a website that opens `/add` itself cannot add bookmarks. The script
/// only reads the page and calls `window.open`, which a page's
/// Content-Security-Policy does not restrict; the form is dmarks' own page,
/// under dmarks' policy.
String bookmarklet(String origin, {bool later = false}) {
  final extra = later ? "+'&later=1'" : '';
  return [
    'javascript:(()=>{',
    "const s=String(window.getSelection()||'').trim().slice(0,$maxSelection);",
    "window.open('$origin/add?'+new URLSearchParams({url:location.href,title:document.title,text:s})$extra,",
    "'dmarks','popup,width=$popupWidth,height=$popupHeight')",
    '})()',
  ].join();
}

/// The most selected text the bookmarklet sends, in UTF-16 units, so the
/// popup URL stays short.
const maxSelection = 1000;

const popupWidth = 560;
const popupHeight = 640;
