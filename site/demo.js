// An in-memory model shared by the sample panes. No file pickers, storage or network APIs.
(() => {
  'use strict';
  const $ = sel => document.querySelector(sel);
  const sandbox = $('[data-sandbox]');
  const search = $('#query');
  const dialog = $('.demo-preview');
  const buttons = $('.folders');
  const panes = $('.demo-panes');
  const shelf = $('.demo-shelf');
  const inspector = $('.sample-inspector');
  const actions = $('#file-actions');
  const info = $('#demo-info');
  const folderNames = ['Trip to Vis', 'Shortlist', 'Notes', 'Exports'];
  const locations = $('.compact-folders select');
  folderNames.forEach((name, id) => locations.add(new Option(name, String(id))));
  locations.addEventListener('change', () => visit(active, Number(locations.value)));
  const files = {
    glow: ['Afterglow.jpg', 'JPEG image', '1.8 MB', '17 Jun', 'postcard.jpg', 'A white sailboat crossing a bay as the sun sets.'],
    bay: ['Bay panorama.jpg', 'JPEG image', '3.2 MB', '17 Jun', 'vis.jpg', 'Sunset over Vis, with the town on the left and a sailboat in the bay.'],
    field: ['Field notes.md', 'Markdown', '129 B', '17 Jun', '<h3>Field notes</h3><h4>Island of Vis</h4><p>The last ferry left a ribbon of light across the bay. By dusk the water was still again.</p>'],
    route: ['Itinerary.csv', 'CSV document', '48 B', '16 Jun', '<table><thead><tr><th>Time</th><th>Place</th></tr></thead><tbody><tr><td>08:00</td><td>Split</td></tr><tr><td>10:30</td><td>Vis</td></tr><tr><td>18:15</td><td>Komiža</td></tr></tbody></table>'],
    packing: ['Packing list.txt', 'Plain text', '55 B', '15 Jun', '<h4>For the ferry</h4><pre>Tickets\nCamera\nNotebook\nWindbreaker</pre>'],
    tide: ['Tide log.csv', 'CSV document', '57 B', '16 Jun', '<table><thead><tr><th>Time</th><th>Depth</th></tr></thead><tbody><tr><td>07:35</td><td>1.3 m</td></tr><tr><td>14:42</td><td>1.1 m</td></tr><tr><td>19:15</td><td>1.3 m</td></tr></tbody></table>'],
    edit: ['Cover ideas.md', 'Markdown', '78 B', '18 Jun', '<h3>Cover ideas</h3><p>Choose the wide view for the book jacket. Save the sailboat for the postcard.</p>'],
    print: ['Print run.txt', 'Plain text', '48 B', '19 Jun', '<h4>Postcards</h4><pre>50 copies\n10 × 15 cm\nUncoated stock</pre>'],
    hidden: ['.location.json', 'JSON document', '45 B', '17 Jun', '<pre>{\n  "island": "Vis",\n  "country": "Croatia"\n}</pre>'],
    coast: ['Vis cover.jpg', 'JPEG image', '2.4 MB', '19 Jun', 'rove-coast.jpg?v=33', 'Rove’s blue folder and white paper arrow above the bay at sunset.']
  };
  const makePane = id => ({ id, selected: null, query: '', previous: null, ascending: true });
  const icon = id => '<svg aria-hidden="true"><use href="#' + id + '"/></svg>';
  const picture = key => !!files[key][5];
  const photo = (key, alt) => '<img draggable="false" alt="' + alt + '" src="art/' + files[key][4] + '">';
  function glyph(key) {
    if (picture(key)) return photo(key, '');
    const ext = files[key][0].split('.').pop();
    return '<span class="sample-icon ' + ext + '" aria-hidden="true">' +
           ({md:'M↓',csv:'▦',txt:'≡',json:'{}'})[ext] + '</span>';
  }
  function contents(key) {
    return picture(key) ? photo(key, files[key][5]) : '<article>' + files[key][4] + '</article>';
  }
  let directories, browser, active, stack, history, showHidden, dragging, copied, hovering, previousInfo;
  const current = () => browser[active];
  function matches(key, value) {
    const name = files[key][0].toLowerCase();
    return value.toLowerCase().trim().split(/\s+/).every(word => {
      let i = 0;
      for (const letter of word) {
        i = name.indexOf(letter, i);
        if (i < 0) return false;
        i++;
      }
      return true;
    });
  }
  function list(pane) {
    return directories[pane.id].filter(k => (showHidden || !files[k][0].startsWith('.')) && matches(k, pane.query))
      .sort((a,b) => files[a][0].localeCompare(files[b][0], 'en') * (pane.ascending ? 1 : -1));
  }
  function button(action, label, title, opts = '') {
    return '<button type="button" data-do="' + action + '" title="' + title + '" ' + opts + '>' + label + '</button>';
  }
  function paneView(pane, index) {
    const keys = list(pane);
    if (!keys.includes(pane.selected)) pane.selected = keys[0] || null;
    const name = folderNames[pane.id];
    const hideExtensions = $('#settings-extensions').checked;
    const row = k => {
      const [filename, , size, date] = files[k];
      const end = filename.lastIndexOf('.');
      const label = hideExtensions && end > 0 ? filename.slice(0, end) : filename;
      return '<div class="sample-file" id="row-' + index + '-' + k + '" data-file="' + k +
        '" role="option" aria-selected="' + (pane.selected === k) + '" draggable="true">' +
        '<span class="fname">' + glyph(k) + '<span title="' + filename + '">' + label + '</span></span>' +
        '<span class="date">' + date + '</span><span class="size">' + size + '</span></div>';
    };
    return '<section class="sample-pane ' + (active === index ? 'active' : '') + '" data-pane="' + index + '" aria-label="' + name + '">' +
      '<div class="sample-path">' + button('focus', icon('folder') + name, 'Focus ' + name) +
      (pane.query ? button('clear', 'Clear search', 'Clear search in ' + name) : '') + '</div>' +
      '<div class="sample-cols">' + button('sort', 'Name ' + (pane.ascending ? '↑' : '↓'), 'Reverse the name order in ' + name) +
      '<span class="date">Modified</span><span class="size">Size</span></div>' +
      '<div role="listbox" aria-label="Files in ' + name + '" tabindex="0"' +
      (pane.selected ? ' aria-activedescendant="row-' + index + '-' + pane.selected + '"' : '') + '>' +
      (keys.length ? keys.map(row).join('') : '<p class="no-files">' +
        (pane.query ? 'No matches' + button('wide', 'Search all folders', 'Find this name in all sample folders') : 'Copy a file here') + '</p>') + '</div></section>';
  }
  function focusList() {
    const box = $('.sample-pane.active [role=listbox]');
    box.focus({preventScroll:true});
    const selected = box.querySelector('[aria-selected=true]');
    if (!selected) return;
    if (selected.offsetTop < box.scrollTop) box.scrollTop = selected.offsetTop;
    if (selected.offsetTop + selected.offsetHeight > box.scrollTop + box.clientHeight) {
      box.scrollTop = selected.offsetTop + selected.offsetHeight - box.clientHeight;
    }
  }
  function redraw(message = '', focus = true) {
    const offsets = Array.from(panes.querySelectorAll('[role=listbox]'), node => node.scrollTop);
    const split = browser.length === 2;
    const pane = current();
    sandbox.classList.toggle('is-split', split);
    panes.innerHTML = browser.map(paneView).join('');
    panes.querySelectorAll('[role=listbox]').forEach((box, i) => { box.scrollTop = offsets[i] || 0; });
    const k = pane.selected;
    const name = folderNames[pane.id];
    sandbox.classList.toggle('stacked', stacked);
    drawTabs();
    if (search.value !== pane.query) search.value = pane.query;
    locations.value = String(pane.id);
    search.placeholder = 'Search ' + name;
    search.setAttribute('aria-label', 'Search ' + name);
    buttons.innerHTML = '<strong>Favorites</strong>' + folderNames.map((f,i) =>
      button('folder', icon('folder') + f, 'Open ' + f, 'data-folder="' + i + '" aria-pressed="' + (pane.id === i) + '"')).join('');
    $('#preview').disabled = !k;
    $('#shelf-demo').disabled = !k;
    const add = k && stack.includes(k) ? 'Remove selection from shelf' : 'Add selection to shelf';
    $('#shelf-demo').setAttribute('aria-pressed', String(!!k && stack.includes(k)));
    $('#shelf-demo').setAttribute('aria-label', add);
    $('#shelf-demo').title = add;
    $('#split-demo').setAttribute('aria-pressed', String(split));
    const splitLabel = split ? 'Separate tabs' : 'Split into two panes';
    $('#split-demo').setAttribute('aria-label', splitLabel);
    $('#split-demo').title = splitLabel;
    inspector.innerHTML = k && !split ? '<button data-do="preview" title="Enlarge preview of ' +
      files[k][0] + '">' + contents(k) + '</button><strong>' + files[k][0] + '</strong><span>' +
      files[k][1] + ' · ' + files[k][2] + '</span>' : '';
    inspector.hidden = split || !k;
    shelf.hidden = stack.length === 0;
    shelf.innerHTML = icon('shelf') + '<div>' + stack.map(key => button('remove', glyph(key) + files[key][0] +
      icon('close'), 'Remove ' + files[key][0] + ' from shelf', 'data-remove="' + key + '"')).join('') +
      '</div>' + button('place', 'Copy here', 'Copy shelf items to ' + name);
    const count = list(pane).length;
    const status = copied ? files[copied][0] + ' ready to copy' :
      count + (count === 1 ? ' file' : ' files') + (k ? ' · ' + files[k][0] : '');
    info.textContent = message || status;
    const destination = split ? folderNames[browser[1-active].id] : 'Shortlist';
    const paste = copied ? button('paste', 'Paste here', 'Paste ' + files[copied][0] + ' in ' + name) :
      split ? '' : button('collect', 'Copy', 'Copy the selected sample within this demo', k ? '' : 'disabled');
    actions.innerHTML = (history.length ? button('undo', icon('restore') + 'Undo', 'Undo last copy') : '') + paste +
      button('hidden', (showHidden ? 'Hide' : 'Show') + ' hidden', 'Toggle hidden files', 'aria-pressed="' + showHidden + '"') +
      (split ? button('copy', 'Copy to ' + destination, 'Copy selected file to ' + destination, k ? '' : 'disabled') :
        button('split', icon('split') + 'Split', 'Open a second pane'));
    if (focus && dialog.hidden && picker.hidden) focusList();
    if (!dialog.hidden) setPreview();
  }
  function filter(value, focus = false) {
    const pane = current();
    if (value && !pane.query) pane.previous = pane.selected;
    if (!value && pane.query) pane.selected = pane.previous;
    pane.query = value;
    redraw('', focus);
  }
  function move(delta) {
    const pane = current();
    const keys = list(pane);
    const pos = keys.indexOf(pane.selected);
    pane.selected = keys[Math.max(0, Math.min(pos + delta, keys.length - 1))];
    redraw();
  }
  // Two real pane objects back the two sample tabs. Joining them never
  // reconstructs a search, a selection or the user's sort order.
  const strip = $('#demo-title'), menu = $('#tab-menu'), editor = $('#sample-group');
  const groupName = $('#group-name'), form = editor.querySelector('form');
  let lead, parked, group, stacked, anchor, editingTab, tabSignature;
  const joined = () => browser.length === 2;
  const tabPane = i => i === lead ? browser[0] : (parked || browser[1]);

  function drawTabs() {
    // Typing and selection changes leave the tab controls in place.
    const signature = JSON.stringify([lead,active,joined(),stacked,tabPane(0).id,tabPane(1).id,group]);
    if (signature === tabSignature) return;
    endTabDrag();
    tabSignature = signature;
    closeMenu();
    strip.replaceChildren();
    strip.dataset.tint = group?.tint || '';
    const action = (parent, label, title) => {
      const node = document.createElement('button');
      node.type = 'button';
      node.textContent = label;
      node.title = title;
      parent.append(node);
      return node;
    };
    for (const i of joined() ? [lead] : [0,1]) {
      const member = group && (joined() || group.members.includes(i));
      if (member && !strip.querySelector('.group-chip')) {
        const verb = group.folded ? 'Expand' : 'Collapse';
        const chip = action(strip, group.name, verb + ' ' + group.name);
        chip.className = 'group-chip';
        chip.setAttribute('aria-expanded', String(!group.folded));
        chip.setAttribute('aria-label', chip.title);
        chip.onclick = () => {
          group.folded = !group.folded;
          drawTabs();
          strip.querySelector('.group-chip').focus({preventScroll:true});
        };
      }
      if (member && group.folded && i !== lead) continue;
      const tab = document.createElement('div');
      tab.className = 'sample-tab' + (i === lead ? ' current' : '') + (member ? ' grouped' : '');
      tab.dataset.tab = i;
      tab.draggable = !joined();
      const views = joined() ? browser : [tabPane(i)];
      const name = views.map(p=>folderNames[p.id]).join(' and ');
      tab.innerHTML = icon(joined() ? 'split' : 'folder');
      views.forEach((pane, side) => {
        const title = folderNames[pane.id];
        const activate = action(tab, title, 'Open ' + title);
        activate.setAttribute('aria-pressed',String(i === lead && active === side));
        activate.onclick = () => {
          if (i !== lead) {
            parked = current();
            lead = i;
            browser = [pane];
          }
          active = side;
          redraw();
        };
      });
      const more = action(tab, '', 'Tab menu for ' + name);
      more.className = 'tab-more';
      more.setAttribute('aria-label',more.title);
      more.setAttribute('aria-haspopup','menu');
      more.setAttribute('aria-expanded','false');
      more.setAttribute('aria-controls',menu.id);
      more.onclick = () => anchor === more ? closeMenu(true) : openMenu(more,i);
      tab.oncontextmenu = event => {
        event.preventDefault();
        openMenu(more,i);
      };
      tab.onkeydown = event => {
        if (event.key === 'ContextMenu' || (event.shiftKey && event.key === 'F10') ||
            (event.altKey && event.key === 'ArrowDown')) {
          event.preventDefault();
          openMenu(more,i);
        }
      };
      strip.append(tab);
    }
  }

  // Only a tab created in this demo can join its neighbor. Keep the two
  // pane objects untouched (including their search and selection) until drop.
  let tabSource, tabTarget, tabSide;
  const guide = document.createElement('div');
  guide.className = 'tab-guide';
  guide.setAttribute('aria-hidden','true');
  const sides = {left:'Split Left', right:'Split Right', top:'Split Above', bottom:'Split Below'};
  function clearTabGuide() {
    if (tabTarget) delete tabTarget.dataset.drop;
    tabTarget = tabSide = null;
    guide.remove();
  }
  function endTabDrag() {
    clearTabGuide();
    strip.classList.remove('dragging-tab');
    tabSource = null;
  }
  function sideAt(event, tab) {
    if (!tab || tab === tabSource || !tabSource?.isConnected || joined()) return null;
    const rect = tab.getBoundingClientRect();
    const x = (event.clientX - rect.left) / rect.width - 0.5;
    const y = (event.clientY - rect.top) / rect.height - 0.5;
    if (Math.abs(x)>0.5 || Math.abs(y)>0.5) return null;
    if (event.shiftKey) return 'reorder';
    if (matchMedia('(max-width:680px)').matches || Math.abs(y)>Math.max(.16,Math.abs(x))) {
      return y < 0 ? 'top' : 'bottom';
    }
    return x < 0 ? 'left' : 'right';
  }
  const firstSide = side => side === 'top' || side === 'left';
  function previewTab(event) {
    const target = event.target.closest('.sample-tab');
    const side = sideAt(event,target);
    event.dataTransfer.dropEffect = side ? 'move' : 'none';
    if (tabSide === side && tabTarget === target) return;
    clearTabGuide();
    if (!side) return;
    tabTarget = target;
    tabSide = target.dataset.drop = side;
    guide.dataset.side = side;
    guide.replaceChildren();
    if (side === 'reorder') {
      guide.textContent = 'Reorder Tabs';
    } else {
      const tabs = firstSide(side) ? [tabSource,target] : [target,tabSource];
      for (const tab of tabs) {
        const half = document.createElement('div');
        const badge = document.createElement('span');
        if (tab === tabSource) {
          half.className = 'incoming';
          const label = document.createElement('b');
          label.textContent = sides[side];
          badge.append(label);
        }
        badge.append(folderNames[tabPane(Number(tab.dataset.tab)).id]);
        half.append(badge);
        guide.append(half);
      }
      const help = document.createElement('small');
      help.textContent = 'Choose a side   ·   ⇧ Reorder';
      guide.append(help);
    }
    panes.append(guide);
  }
  function dropTab(event) {
    const target = event.target.closest('.sample-tab');
    const side = sideAt(event,target);
    if (!side || side !== tabSide || target !== tabTarget) return endTabDrag();
    const from = Number(tabSource.dataset.tab);
    endTabDrag();
    if (side === 'reorder') {
      lead = 1-lead;
      if (group) group.members = group.members.map(i=>1-i);
    } else {
      const byTab = [tabPane(0),tabPane(1)];
      lead = firstSide(side) ? from : 1-from;
      browser = [byTab[lead],byTab[1-lead]];
      parked = null;
      active = firstSide(side) ? 0 : 1;
      stacked = side === 'top' || side === 'bottom';
    }
    redraw();
  }
  strip.addEventListener('dragstart', event => {
    const tab = event.target.closest('.sample-tab');
    if (!tab || joined() || dragging) { event.preventDefault(); return; }
    closeMenu();
    tabSource = tab;
    strip.classList.add('dragging-tab');
    event.dataTransfer.effectAllowed = 'move';
    event.dataTransfer.setData('application/x-rove-demo-tab',tab.dataset.tab);
  });
  strip.addEventListener('dragenter', event => {
    if (!tabSource) return;
    event.preventDefault();
    previewTab(event);
  });
  strip.addEventListener('dragend', endTabDrag);

  function toggleSplit(second = false, stackViews = false) {
    if (joined()) {
      parked = browser[1-active];
      if (active) lead = 1-lead;
      browser = [current()];
      active = 0;
      stacked = false;
    } else {
      browser = [current(), parked];
      parked = null;
      active = second ? 1 : 0;
      stacked = stackViews;
      if (group) group.folded = false;
    }
    redraw();
  }
  function closeMenu(restore = false) {
    if (!anchor) return;
    const source = anchor;
    anchor = null;
    source.setAttribute('aria-expanded','false');
    menu.hidden = true;
    menu.replaceChildren();
    if (restore) source.focus({preventScroll:true});
  }
  function openMenu(source, index) {
    closeMenu();
    anchor = source;
    source.setAttribute('aria-expanded','true');
    const add = (title, run) => {
      const item = document.createElement('button');
      item.setAttribute('role','menuitem');
      item.tabIndex = -1;
      item.textContent = title;
      item.onclick = () => { closeMenu(true); run(); };
      menu.append(item);
      return item;
    };
    if (joined()) {
      add('Separate Tabs', () => toggleSplit());
      if (matchMedia('(min-width:681px)').matches) {
        add(stacked ? 'Side by Side' : 'Top and Bottom', () => { stacked = !stacked; redraw(); });
      }
      add('Swap Panes', () => {
        browser.reverse();
        lead = 1-lead;
        active = 1-active;
        redraw();
      });
    } else {
      const target = index === lead ? folderNames[parked.id] : 'Current Tab';
      add(index === lead ? 'Split with ' + target : 'New Split View with Current Tab', () => toggleSplit(true));
      if (matchMedia('(min-width:681px)').matches) add('Stack with ' + target, () => toggleSplit(true,true));
    }
    if (!group || joined() || group.members.includes(index)) {
      add(group ? 'Edit Group…' : 'Add Tab to New Group…', () => {
        editingTab = index;
        $('#sample-group-title').textContent = group ? 'Edit Tab Group' : 'New Tab Group';
        groupName.value = group?.name || 'Vis';
        form.elements.namedItem('tint').value = group?.tint || 'blue';
        form.querySelector('[type=submit]').textContent = group ? 'Save' : 'Create Group';
        editor.showModal();
        groupName.select();
      }).setAttribute('aria-haspopup','dialog');
      if (group) add('Ungroup', () => { group = null; redraw(); });
    } else {
      add('Add Tab to ' + group.name, () => { group.members.push(index); group.folded = false; redraw(); });
    }
    menu.hidden = false;
    positionMenu();
    menu.firstChild.focus({preventScroll:true});
  }
  function positionMenu() {
    if (!anchor) return;
    const rect = anchor.getBoundingClientRect(), box = sandbox.getBoundingClientRect();
    menu.style.left = Math.max(6,Math.min(rect.right-box.left-30,box.width-menu.offsetWidth-6)) + 'px';
    menu.style.top = rect.bottom-box.top+4 + 'px';
  }
  menu.onkeydown = event => {
    const node = document.activeElement;
    if (event.key === 'Escape' || event.key === 'Tab') {
      closeMenu(true);
      if (event.key === 'Tab') return;
    } else if (event.key === 'ArrowDown') (node.nextElementSibling || menu.firstChild).focus();
    else if (event.key === 'ArrowUp') (node.previousElementSibling || menu.lastChild).focus();
    else if (event.key === 'Home') menu.firstChild.focus();
    else if (event.key === 'End') menu.lastChild.focus();
    else return;
    event.preventDefault();
  };
  function dismiss(event) {
    if (anchor && !menu.contains(event.target) && anchor !== event.target) closeMenu();
  }
  document.addEventListener('pointerdown', dismiss, true);
  document.addEventListener('focusin', dismiss);
  window.addEventListener('resize',positionMenu);
  $('#cancel-group').onclick = () => editor.close();
  form.onsubmit = event => {
    event.preventDefault();
    const name = groupName.value.trim().replace(/\s+/g,' ');
    if (!name) { groupName.focus(); return; }
    group = {name, tint:form.elements.namedItem('tint').value, folded:false,
      members:group?.members || (joined() ? [0,1] : [editingTab])};
    editor.close();
    redraw();
  };
  // Only a sample key is held here. Browser and system clipboards are untouched.
  function collect() {
    if (!current().selected) return;
    copied = current().selected;
    redraw('Choose a folder, then Paste here');
  }
  function paste() {
    if (!copied) return;
    const key = copied;
    copied = null;
    copy([key], current());
  }
  function copy(keys, destination) {
    const dir = directories[destination.id];
    const added = keys.filter(k => k && !dir.includes(k));
    if (!added.length) { redraw('Already in ' + folderNames[destination.id]); return; }
    history.push({id:destination.id, added});
    dir.push(...added);
    destination.query = '';
    destination.selected = added[0];
    redraw('Copied ' + (added.length === 1 ? files[added[0]][0] : added.length + ' files') + ' to ' + folderNames[destination.id]);
  }
  function undo() {
    if (!history.length) return;
    const {id, added} = history.pop();
    directories[id] = directories[id].filter(k => !added.includes(k));
    redraw('Undid last copy');
  }
  function stash(k) {
    if (!k) return;
    stack = stack.includes(k) ? stack.filter(id => id !== k) : [...stack,k];
    redraw();
  }
  function setPreview() {
    const k = current().selected;
    if (!k) { closePreview(); return; }
    const position = list(current()).indexOf(k);
    const count = list(current()).length;
    dialog.innerHTML = '<div class="preview-head">' +
      button('close', icon('close'), 'Close preview', 'aria-label="Close preview"') +
      '<strong>' + files[k][0] + '</strong><span>' + (position + 1) + ' of ' + count + '</span></div>' +
      '<div class="sample-presentation">' + contents(k) + '</div><div class="preview-nav">' +
      button('prev', '← Previous', 'Previous file', position ? '' : 'disabled') +
      button('next', 'Next →', 'Next file', position < count-1 ? '' : 'disabled') + '</div>';
    dialog.focus({preventScroll:true});
  }
  function togglePreview() {
    if (!dialog.hidden) { closePreview(); return; }
    if (!current().selected) return;
    dialog.hidden = false;
    [...sandbox.children].forEach(node => { if (node !== dialog) node.inert = true; });
    setPreview();
  }
  function closePreview() {
    dialog.hidden = true;
    dialog.replaceChildren();
    [...sandbox.children].forEach(node => { node.inert = false; });
    focusList();
  }
  // The demo only searches its in-memory folders. Keep each hit paired with
  // its source folder, even when a copy shares the exact same filename.
  const picker = $('.demo-picker');
  const prompt = $('#picker-query');
  const options = $('#picker-results');
  const peek = $('.picker-peek');
  const empty = $('.picker-empty');
  let hits = [], position = 0, allFolders = false, navigated = false, origin;
  function showPicker(value, all, from) {
    if (!dialog.hidden) closePreview();
    if (picker.hidden) {
      origin = from;
      picker.hidden = false;
      for (const child of sandbox.children) if (child !== picker) child.inert = true;
    }
    peek.hidden = true;
    allFolders = all;
    prompt.value = value;
    findSamples();
    picker.scrollIntoView({block:'nearest'});
    prompt.focus({preventScroll:true});
    prompt.select();
  }
  function hidePicker(restore) {
    picker.hidden = true;
    for (const child of sandbox.children) child.inert = false;
    peek.replaceChildren();
    hits = [];
    if (restore) {
      if (origin && origin.isConnected) origin.focus({preventScroll:true});
      else focusList();
    }
    origin = null;
  }
  function findSamples() {
    const term = prompt.value.toLowerCase().trim();
    const words = term.split(/\s+/);
    position = 0;
    navigated = false;
    hits = [];
    for (const [folder, keys] of directories.entries()) {
      if (!allFolders && current().id !== folder) continue;
      for (const key of keys) {
        const name = files[key][0].toLowerCase();
        if (!showHidden && name.startsWith('.')) continue;
        if (allFolders ? !words.every(w => name.includes(w)) : !matches(key, term)) continue;
        const rank = name === term ? 0 : name.startsWith(term) ? 1 : name.includes(term) ? 2 : 3;
        hits.push({key, folder, name, rank});
      }
    }
    hits.sort((a,b) => a.rank-b.rank || a.name.localeCompare(b.name, 'en') || a.folder-b.folder);
    for (const button of picker.querySelectorAll('.picker-scope button')) {
      button.setAttribute('aria-pressed', (button.dataset.scope === 'all') === allFolders);
    }
    // Build markup only from the fixed sample data. The typed string never
    // enters the DOM as HTML, a URL or a selector.
    options.innerHTML = hits.map(({key, folder, name}, i) => {
      const file = files[key][0], start = name.indexOf(term);
      const label = start < 0 || !term ? file : file.slice(0,start) + '<mark>' +
        file.slice(start,start+term.length) + '</mark>' + file.slice(start+term.length);
      return '<div role="option" id="hit-' + i + '" data-hit="' + i + '"><span class="fname">' +
        glyph(key) + '<span>' + label + '</span></span><span>' + folderNames[folder] + '</span></div>';
    }).join('');
    options.scrollTop = 0;
    empty.hidden = hits.length !== 0;
    empty.querySelector('p').textContent = allFolders ? 'No matching sample files' : 'No matches in ' + folderNames[current().id];
    empty.querySelector('button').hidden = allFolders;
    $('.picker-foot [role=status]').textContent = hits.length + (hits.length === 1 ? ' match' : ' matches');
    $('#picker-reveal').disabled = $('#picker-preview').disabled = !hits.length;
    if (!hits.length) peek.hidden = true;
    markHit();
  }
  function markHit() {
    const row = options.children[position];
    if (row) {
      for (const item of options.children) item.setAttribute('aria-selected', item === row);
      prompt.setAttribute('aria-activedescendant', row.id);
      if (row.offsetTop < options.scrollTop) options.scrollTop = row.offsetTop;
      if (row.offsetTop + row.offsetHeight > options.scrollTop + options.clientHeight)
        options.scrollTop = row.offsetTop + row.offsetHeight - options.clientHeight;
    } else prompt.removeAttribute('aria-activedescendant');
    $('#picker-preview').setAttribute('aria-pressed', !peek.hidden);
    peek.innerHTML = !peek.hidden && row ? contents(hits[position].key) : '';
  }
  function revealHit() {
    const hit = hits[position];
    if (!hit) return;
    hidePicker(false);
    if (current().id !== hit.folder) {
      const other = browser.findIndex(pane => pane.id === hit.folder);
      if (other >= 0) active = other;
      else browser[active] = makePane(hit.folder);
    }
    const pane = current();
    if (!matches(hit.key, pane.query)) pane.query = '';
    pane.selected = hit.key;
    pane.previous = hit.key;
    redraw();
  }
  function previewHit() {
    if (!hits.length) return;
    peek.hidden = !peek.hidden;
    markHit();
    prompt.focus({preventScroll:true});
  }
  picker.addEventListener('click', event => {
    event.stopPropagation();
    const node = event.target;
    const scope = node.closest('[data-scope]');
    const row = node.closest('[data-hit]');
    if (node === picker || node.closest('#picker-close')) hidePicker(true);
    else if (node.closest('#picker-reveal')) revealHit();
    else if (node.closest('#picker-preview')) previewHit();
    else if (scope) {
      allFolders = scope.dataset.scope === 'all';
      findSamples();
      prompt.focus({preventScroll:true});
    } else if (row) {
      position = Number(row.dataset.hit);
      revealHit();
    }
  });
  picker.addEventListener('keydown', event => {
    event.stopPropagation();
    if (event.isComposing || event.defaultPrevented) return;
    const key = event.key;
    if (key === 'Escape') hidePicker(true);
    else if ((event.metaKey || event.ctrlKey) && event.shiftKey && (key === '.' || key === '>')) {
      showHidden = !showHidden;
      redraw('',false);
      findSamples();
    } else if (event.target !== prompt) return;
    else if (key === 'Enter') revealHit();
    else if ((key === 'ArrowDown' || key === 'ArrowUp') && hits.length) {
      position = Math.max(0, Math.min(hits.length-1, position + (key === 'ArrowDown' ? 1 : -1)));
      navigated = true;
      prompt.setSelectionRange(prompt.value.length,prompt.value.length);
      markHit();
    } else if (key === ' ' && navigated && prompt.selectionStart === prompt.selectionEnd) {
      if (!event.repeat) previewHit();
    } else {
      if (!event.metaKey && !event.ctrlKey) navigated = false;
      return;
    }
    event.preventDefault();
  });
  prompt.addEventListener('input',findSamples);
  prompt.addEventListener('pointerdown',() => { navigated = false; });
  $('#try-picker').addEventListener('click',event => showPicker('cover', true, event.currentTarget));
  const settings = $('#sample-settings');
  const customize = $('#sample-customize');
  const controls = settings.querySelector('form');
  const systemTheme = matchMedia('(prefers-color-scheme: dark)');
  function applyAppearance() {
    const look = controls.elements.namedItem('look').value;
    const dark = look === 'dark' || look === 'system' && systemTheme.matches;
    sandbox.classList.toggle('dark-sample', dark);
    settings.classList.toggle('dark-sample', dark);
    editor.classList.toggle('dark-sample', dark);
    const spacing = controls.elements.namedItem('spacing').value;
    sandbox.dataset.spacing = settings.dataset.spacing = spacing;
  }
  function showSettings(origin) {
    if (!picker.hidden) hidePicker(false);
    if (!dialog.hidden) closePreview();
    $('#settings-hidden').checked = showHidden;
    // Showing hidden files can replace a listbox while the dialog is open.
    settings.addEventListener('close', () => {
      if (origin.matches('[role=listbox]')) focusList();
      else origin.focus({preventScroll:true});
    }, {once:true});
    settings.showModal();
  }
  customize.addEventListener('click', () => showSettings(customize));
  systemTheme.addEventListener('change', applyAppearance);
  controls.addEventListener('change', event => {
    if (event.target.type === 'radio') applyAppearance();
    else {
      showHidden = $('#settings-hidden').checked;
      redraw('', false);
    }
  });
  settings.addEventListener('click', event => {
    if (event.target !== settings) return;
    const rect = settings.getBoundingClientRect();
    if (event.clientX < rect.left || event.clientX > rect.right ||
        event.clientY < rect.top || event.clientY > rect.bottom) settings.close();
  });
  function reset(focus) {
    controls.reset();
    applyAppearance();
    if (!picker.hidden) hidePicker(false);
    if (!dialog.hidden) closePreview();
    directories = [['glow','field','bay','route','packing','tide','hidden'], ['edit'], ['edit','print','field'], ['coast']];
    browser = [makePane(0)];
    closeMenu();
    lead = 0;
    parked = makePane(1);
    stacked = false;
    group = tabSignature = null;
    active = 0;
    showHidden = false;
    stack = [];
    history = [];
    copied = null;
    hovering = null;
    dragging = null;
    redraw('', focus);
  }
  function visit(index, id) {
    active = index;
    if (id !== current().id) browser[active] = makePane(id);
    redraw();
  }
  sandbox.addEventListener('click', event => {
    const node = event.target;
    const pane = node.closest('[data-pane]');
    if (pane) active = Number(pane.dataset.pane);
    const file = node.closest('[data-file]');
    if (file) {
      // Keep clicks on a row stable while the pane redraws.
      const wasSelected = current().selected === file.dataset.file;
      current().selected = file.dataset.file;
      redraw();
      if (event.detail === 2 && wasSelected) togglePreview();
      return;
    }
    const b = node.closest('button');
    if (!b) {
      if (pane) redraw();
      return;
    }
    switch (b.dataset.do || b.id) {
      case 'open-picker': showPicker(current().query, false, b); break;
      case 'wide': showPicker(current().query, true, b); break;
      case 'preview': togglePreview(); break;
      case 'focus': redraw(); break;
      case 'close': closePreview(); break;
      case 'prev': move(-1); break;
      case 'next': move(1); break;
      case 'split':
      case 'split-demo': toggleSplit(); break;
      case 'shelf-demo': stash(current().selected); break;
      case 'remove': stash(b.dataset.remove); break;
      case 'place': copy(stack, current()); break;
      case 'copy': copy([current().selected], browser[1-active]); break;
      case 'collect': collect(); break;
      case 'paste': paste(); break;
      case 'undo': undo(); break;
      case 'folder': visit(active, Number(b.dataset.folder)); break;
      case 'hidden': showHidden = !showHidden; redraw(); break;
      case 'sort': current().ascending = !current().ascending; redraw(); break;
      case 'clear': filter('', true); break;
    }
  });
  // Keep the text field stable through filters, including IME composition.
  search.addEventListener('input', () => filter(search.value));
  $('[data-query]').addEventListener('click', event => {
    if (!dialog.hidden) closePreview();
    if (!picker.hidden) hidePicker(false);
    // The guided example always starts in the folder containing Field notes.
    if (current().id !== 0) {
      const trip = browser.findIndex(pane => pane.id === 0);
      if (trip === -1) browser[active] = makePane(0);
      else active = trip;
    }
    filter(event.currentTarget.dataset.query);
    search.focus({preventScroll:true});
    search.select();
    sandbox.scrollIntoView({block:'nearest'});
  });
  $('#restart').addEventListener('click', () => reset(true));
  panes.addEventListener('focusin', event => {
    const pane = event.target.closest('[data-pane]');
    if (pane && event.target.matches('[role=listbox]') && active !== Number(pane.dataset.pane)) {
      active = Number(pane.dataset.pane);
      redraw();
    }
  });
  sandbox.addEventListener('keydown', event => {
    if (event.isComposing || event.defaultPrevented) return;
    const key = event.key;
    const editing = event.target === search;
    const withCommand = event.metaKey || event.ctrlKey;
    const inList = event.target.matches('[role=listbox]');
    const preview = !dialog.hidden;
    if (preview) {
      if (key === 'Escape' || key === ' ' && event.target === dialog) closePreview();
      else if (['ArrowDown', 'ArrowRight'].includes(key)) move(1);
      else if (['ArrowUp', 'ArrowLeft'].includes(key)) move(-1);
      else return;
    } else if ((inList || editing) && event.metaKey && !event.shiftKey && !event.altKey && key === ',') {
      showSettings(event.target);
    } else if (inList && event.metaKey && !event.shiftKey && !event.altKey && key.toLowerCase() === 'p') {
      showPicker(current().query, false, event.target);
    } else if ((inList || editing) && event.metaKey && event.altKey && event.code === 'KeyF') {
      showPicker(current().query, true, event.target);
    } else if (key === 'Escape' && (editing || current().query)) {
      filter('', true);
    } else if ((inList || editing) && (key === 'ArrowDown' || key === 'ArrowUp')) {
      if (editing) focusList();
      else move(key === 'ArrowDown' ? 1 : -1);
    } else if (editing && key === 'Enter') {
      focusList();
    } else if (withCommand && event.shiftKey && (key === '.' || key === '>')) {
      showHidden = !showHidden; redraw();
    } else if (withCommand && key === '\\') {
      toggleSplit();
    } else if (inList && (key === ' ' || key === 'Enter')) {
      togglePreview();
    } else if (inList && key === 'F5' && browser.length === 2) {
      if (current().selected) copy([current().selected], browser[1-active]);
    } else if (inList && withCommand && !event.altKey && !event.shiftKey && key.toLowerCase() === 'c') {
      collect();
    } else if (inList && withCommand && !event.altKey && !event.shiftKey && copied && key.toLowerCase() === 'v') {
      paste();
    } else if (inList && key === 'Escape' && copied) {
      copied = null; redraw();
    } else if (inList && withCommand && key.toLowerCase() === 'z') {
      undo();
    } else if (inList && key.length === 1 && !withCommand && !event.altKey) {
      search.focus({preventScroll:true});
      filter(current().query + key);
    } else return;
    event.preventDefault();
  });
  // A drag is valid only if it originated from one of our sample rows. External
  // files and dataTransfer payloads never enter the model.
  panes.addEventListener('dragstart', event => {
    const file = event.target.closest('[data-file]');
    if (!file) return;
    dragging = file.dataset.file;
    event.dataTransfer.effectAllowed = 'copy';
    event.dataTransfer.setData('text/plain', files[dragging][0]);
  });
  function clearHighlight() {
    if (!hovering) return;
    hovering.classList.remove('drop-here');
    hovering = null;
    info.textContent = previousInfo;
  }
  const dropTarget = event => event.target.closest('[data-pane],[data-folder]');
  sandbox.addEventListener('dragover', event => {
    event.preventDefault();
    if (tabSource) return previewTab(event);
    const target = dropTarget(event);
    if (!dragging || !target) { clearHighlight(); event.dataTransfer.dropEffect = 'none'; return; }
    event.dataTransfer.dropEffect = 'copy';
    if (target === hovering) return;
    clearHighlight();
    const id = target.hasAttribute('data-pane') ? browser[Number(target.dataset.pane)].id : Number(target.dataset.folder);
    hovering = target;
    hovering.classList.add('drop-here');
    previousInfo = info.textContent;
    info.textContent = (directories[id].includes(dragging) ? 'Already in ' : 'Copy to ') + folderNames[id];
  });
  sandbox.addEventListener('dragleave', event => {
    if (tabTarget && !tabTarget.contains(event.relatedTarget)) clearTabGuide();
    if (!hovering?.contains(event.relatedTarget)) clearHighlight();
  });
  sandbox.addEventListener('dragend', () => { dragging = null; clearHighlight(); });
  sandbox.addEventListener('drop', event => {
    event.preventDefault();
    if (tabSource) return dropTab(event);
    clearHighlight();
    const target = dropTarget(event);
    const key = dragging;
    dragging = null;
    if (!target || !key) return;
    const dest = target.hasAttribute('data-pane') ? browser[Number(target.dataset.pane)] :
      (browser.find(p => p.id === Number(target.dataset.folder)) || makePane(Number(target.dataset.folder)));
    copy([key], dest);
  });
  reset(false);
})();
