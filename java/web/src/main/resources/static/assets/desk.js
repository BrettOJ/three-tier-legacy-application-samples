'use strict';

const find = selector => document.querySelector(selector);
const tbody = find('tbody');
const dialog = find('dialog');
const form = find('#create');
const search = find('#search');
const tabs = [...document.querySelectorAll('[data-filter]')];
const actions = { New: 'Start work', 'In progress': 'Complete', Completed: 'Reopen' };
const pageSize = 10;
let page = 0;
let statusFilter = '';
let saving = false;

function render() {
  const rows = [...tbody.rows];
  const query = search.value.trim().toLowerCase();
  const matches = rows.filter(row =>
    (!statusFilter || row.dataset.status === statusFilter) &&
    [...row.cells].slice(0, 3).some(cell => cell.textContent.toLowerCase().includes(query)));
  page = Math.max(0, Math.min(page, Math.ceil(matches.length / pageSize) - 1));
  const start = page * pageSize;
  const visible = new Set(matches.slice(start, start + pageSize));
  for (const row of rows) {
    row.hidden = !visible.has(row);
    const button = row.querySelector('.advance');
    button.hidden = false;
    button.textContent = actions[row.dataset.status];
    button.setAttribute('aria-label', button.textContent + ' on order ' + row.dataset.id);
  }
  for (const tab of tabs) {
    const value = tab.dataset.filter;
    tab.setAttribute('aria-pressed', String(statusFilter === value));
    tab.querySelector('b').textContent = rows.filter(row => !value || value === row.dataset.status).length;
  }
  find('#empty').hidden = matches.length > 0;
  find('#count').textContent = matches.length
    ? (start + 1) + '–' + (start + visible.size) + ' of ' + matches.length
    : '0 orders';
  find('#previous').disabled = page === 0;
  find('#next').disabled = start + pageSize >= matches.length;
}

function filter(status) {
  page = 0;
  statusFilter = status;
  render();
}

for (const tab of tabs) tab.onclick = () => filter(tab.dataset.filter);
search.oninput = () => filter(statusFilter);
find('#clear').onclick = () => { search.value = ''; filter(''); };
find('#previous').onclick = () => { page--; render(); };
find('#next').onclick = () => { page++; render(); };

function message(target, text, error = false) {
  target.hidden = !text;
  target.classList.toggle('warning', error);
  target.textContent = text;
}

find('#open').onclick = () => {
  message(find('#error'), '');
  dialog.showModal();
};
find('#cancel').onclick = () => dialog.close();
dialog.oncancel = event => { if (saving) event.preventDefault(); };

async function save(path, data, button, success) {
  if (saving) return;
  saving = true;
  button.disabled = find('#open').disabled = find('#cancel').disabled = true;
  const creating = path === '/orders';
  let written = false;
  try {
    const response = await fetch(path, {
      method: 'POST', headers: {'Content-Type': 'application/json'}, body: JSON.stringify(data)
    });
    if (response.status === 400) {
      message(creating ? find('#error') : find('#notice'),
        'Check the task (3–120 characters), location and priority.', true);
      return;
    }
    const stale = response.status === 409 || response.status === 404;
    if (!response.ok && !stale) throw new Error('Save failed');
    written = response.ok;
    if (creating && written) {
      dialog.close();
      form.reset();
      search.value = statusFilter = '';
      page = 0;
    }
    // Read the server-rendered table again. Retain filters when advancing an order.
    const fresh = await fetch('/', {cache: 'no-store'});
    if (!fresh.ok) throw new Error('Refresh failed');
    const doc = new DOMParser().parseFromString(await fresh.text(), 'text/html');
    tbody.replaceChildren(...doc.querySelector('tbody').children);
    render();
    message(find('#notice'), stale ? 'This order changed elsewhere. The list has been refreshed.' : success, stale);
  } catch {
    message(dialog.open ? find('#error') : find('#notice'), written
      ? 'Saved. Reload the page to see the changes.'
      : 'Could not confirm the change. Reload the page before retrying.', true);
  } finally {
    saving = false;
    button.disabled = find('#open').disabled = find('#cancel').disabled = false;
  }
}

form.onsubmit = event => {
  event.preventDefault();
  save('/orders', Object.fromEntries(new FormData(form)), form.querySelector('[type=submit]'), 'Order created.');
};
tbody.onclick = event => {
  const button = event.target.closest('.advance');
  if (!button) return;
  const {id, version} = button.closest('tr').dataset;
  save('/orders/' + id + '/advance', {version: Number(version)}, button, 'Order #' + id + ' updated.');
};
render();
