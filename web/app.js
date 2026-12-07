const list = document.querySelector('#marks');
const empty = document.querySelector('#empty');
const status = document.querySelector('#status');
const form = document.querySelector('#add-form');

async function api(method, path, body) {
  const res = await fetch(path, {
    method,
    headers: body ? { 'content-type': 'application/json' } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!res.ok) throw new Error(`${method} ${path}: ${res.status}`);
  return res.status === 204 ? null : res.json();
}

function render(marks) {
  list.replaceChildren(...marks.map((m) => {
    const li = document.createElement('li');
    const a = Object.assign(document.createElement('a'), { href: m.url, textContent: m.title, target: '_blank', rel: 'noopener' });
    const host = Object.assign(document.createElement('span'), { className: 'host', textContent: new URL(m.url).host });
    const del = Object.assign(document.createElement('button'), { className: 'del', textContent: '✕', title: 'Delete' });
    del.addEventListener('click', async () => { await api('DELETE', `/api/marks/${m.id}`); load(); });
    li.append(a, host, del);
    return li;
  }));
  empty.hidden = marks.length > 0;
}

async function load() {
  try {
    render(await api('GET', '/api/marks'));
  } catch (e) {
    status.textContent = e.message;
  }
}

form.addEventListener('submit', async (e) => {
  e.preventDefault();
  const data = Object.fromEntries(new FormData(form));
  await api('POST', '/api/marks', data);
  form.reset();
  form.title.focus();
  load();
});

api('GET', '/api/info').then((i) => { status.textContent = `v${i.version} · ${i.assets}`; });
load();
