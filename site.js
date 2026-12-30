(() => {
  'use strict';
  const $ = sel => document.querySelector(sel);
  const navbar = $('#nav');
  const menu = $('.nav-toggle');
  function toggle(open) {
    navbar.toggleAttribute('data-open', open);
    menu.setAttribute('aria-expanded', String(open));
    menu.textContent = open ? 'Close' : 'Menu';
    if (open) navbar.querySelector('a').focus({preventScroll:true});
  }
  menu.addEventListener('click', () => toggle(!navbar.hasAttribute('data-open')));
  document.addEventListener('click', event => { if (!menu.contains(event.target)) toggle(false); });
  document.addEventListener('focusin', event => {
    if (!navbar.contains(event.target) && event.target !== menu) toggle(false);
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && navbar.hasAttribute('data-open')) {
      toggle(false);
      menu.focus();
    }
  });
  const video = $('#story');
  const play = $('.play-film');
  function nativePlayer() {
    play.hidden = true;
    video.controls = true;
  }
  if (video.canPlayType('video/mp4')) {
    play.hidden = false;
    video.controls = false;
    play.addEventListener('click', () => {
      nativePlayer();
      video.focus({preventScroll:true});
      video.play().catch(() => { play.hidden = false; });
    });
    video.addEventListener('click', () => { if (!video.controls) play.click(); });
    video.addEventListener('play', nativePlayer);
    video.addEventListener('ended', () => { play.hidden = false; });
  } else nativePlayer();

  const img = $('#feature-img');
  const caption = $('#feature-description');
  const slides = [
    ['split', img.alt, caption.textContent],
    ['quick-open', 'Quick Open matching parts of a path with Subfolders selected',
      'Press ⌘P to search this Mac. To match paths and initials under the current folder, press ⇧Tab. Use the arrows to choose a file and Space to preview it.'],
    ['markdown', 'A formatted Markdown preview beside the file list',
      'Read Markdown with headings and lists, or switch to the source. Press Space to preview the selection in any file view.'],
    ['selection', 'Rove showing a selection of files',
      'Carry a selection between folders on the shelf. When you clear a search, Rove returns to the file you were browsing.'],
    ['settings', 'Rove Settings with appearance previews, window material and row spacing',
      'Press ⌘, to open Settings. Type a setting or a shortcut in the sidebar. Choose how Rove looks and switch between Rove and Finder shortcuts.'],
    ['tab-groups', 'Studio tab group with Photos and Shortlist side by side, a pinned Archive and a collapsed Production group',
      'Right-click another tab and choose New Split View with Current Tab. Click either folder name to focus it. Group related tabs and fold them away when you’re done.']
  ];
  const slideButtons = document.querySelectorAll('[data-slide]');
  for (const button of slideButtons) {
    button.addEventListener('click', () => {
      for (const b of slideButtons) b.setAttribute('aria-pressed', String(b === button));
      const [src, alt, text] = slides[Number(button.dataset.slide)];
      img.src = 'art/' + src + '.png' + (src === 'quick-open' ? '?v=34' : src === 'settings' ? '?v=39' : '');
      img.alt = alt;
      const [width, height] = src === 'settings' ? [740, 520] :
        src === 'quick-open' ? [2240, 1504] : src === 'tab-groups' ? [2560, 1624] : [2700, 1720];
      img.width = width;
      img.height = height;
      caption.textContent = text;
    });
  }

  const chart = $('.bench');
  const editions = Array.from(document.querySelectorAll('#edition button'));
  const runs = window.roveRuns;
  if (!runs || editions.some(b => runs[b.dataset.edition]?.build !== Number(b.dataset.edition))) {
    chart.hidden = true;
    $('#evidence-note').textContent = 'See the raw tables linked below.';
    return;
  }
  const task = $('#task');
  const stat = $('#stat');
  const sizes = document.querySelectorAll('#quantity button');
  const bars = $('#bars');
  const labels = {
    open: ['first open', 'repeat opens', 'repeat opens at p95'],
    up: ['first return', 'repeat returns', 'repeat returns at p95'],
    lookup: ['first match', 'repeat matches', 'repeat matches at p95']
  };
  const decimal = new Intl.NumberFormat('en-US', {minimumFractionDigits:2, maximumFractionDigits:2});
  // Match the two-place precision in the raw-sample report before grouping.
  const time = ms => decimal.format(Number(ms.toFixed(2))) + ' ms';
  const reveal = $('#compare-finder');
  let timings;
  let best;
  function showBuild(number) {
    timings = runs[number];
    chart.dataset.build = number;
    for (const b of editions) b.setAttribute('aria-pressed', String(b.dataset.edition === number));
    $('#raw-run').href = 'https://github.com/zcuric/Rove/tree/main/benchmarks/archive/build-' + number;
    $('#bench-build').textContent = 'Rove build ' + number + ' · ';
    const {wins, total, target} = timings.score;
    $('#score').textContent = 'Rove was quicker than Finder in ' + wins + ' of ' + total + ' measures and at least 3× as fast in ' + target + '.';
    best = Object.entries(timings.series).flatMap(([operation, folders]) =>
      Object.entries(folders).flatMap(([n, values]) =>
        values.Rove.map((duration, metric) => ({
          operation, n, metric, ratio: duration / values.Finder[metric]
        }))
      )
    ).sort((a, b) => b.ratio - a.ratio)[0];
    refresh();
  }
  const metrics = ['first','median','p95'];
  const isBest = () => task.value === best.operation && stat.value === metrics[best.metric] &&
    $('#quantity [aria-pressed=true]').dataset.val === best.n;
  reveal.addEventListener('click', () => {
    const pick = isBest() ? {operation:'open',n:'50000',metric:1} : best;
    task.value = pick.operation;
    stat.value = metrics[pick.metric];
    sizes.forEach(b => b.setAttribute('aria-pressed',String(b.dataset.val === pick.n)));
    refresh();
    $('.bench-controls').scrollIntoView({block:'start'});
  });
  chart.hidden = false;
  $('.score').hidden = false;
  function refresh() {
    reveal.textContent = isBest() ? 'See repeat opens of 50,000 files' : 'See Finder’s best result';
    const n = $('#quantity [aria-pressed=true]').dataset.val;
    const metric = metrics.indexOf(stat.value);
    const operation = task.value;
    const rows = timings.series[operation][n];
    const rove = rows.Rove[metric], finder = rows.Finder[metric];
    const factor = Math.max(rove, finder) / Math.min(rove, finder);
    const label = labels[operation][metric];
    $('#ratio').textContent = decimal.format(factor) + '×';
    $('#takeaway').textContent = factor < 1.005
      ? 'Nearly tied on ' + label
      : (rove < finder ? 'as fast as Finder on ' : 'Finder’s speed advantage on ') + label;
    const longest = Math.max(...Object.values(rows).map(values => values[metric]));
    bars.replaceChildren(...Object.entries(rows).map(([name, values]) => {
      const row = document.createElement('div');
      row.className = name === 'Rove' ? 'bar ours' : 'bar';
      const text = document.createElement('span');
      text.textContent = name;
      const track = document.createElement('div');
      track.className = 'bar-track';
      const bar = document.createElement('div');
      bar.className = 'bar-value';
      bar.style.setProperty('--fraction', (100 * values[metric] / longest) + '%');
      track.append(bar);
      const number = document.createElement('output');
      number.textContent = time(values[metric]);
      row.append(text, track, number);
      return row;
    }));
    const first = 'One initial trial per app. ';
    const explanation = metric === 2 ? 'The 19th fastest of 20 repeats. ' : metric === 0 ? first : '';
    $('#method').textContent = 'Shorter is faster. ' + explanation + ({
      open: 'We timed ⌘↓ to the first visible file rows. The folder was already selected. Rove’s inspector could prepare it during a pause of at least 420 ms.',
      up: 'We timed the parent command to the first visible rows of the parent folder. This follows an open of the same child folder.',
      lookup: 'We timed the final character to the matching highlight. Rove filters the current folder. Finder uses type-to-select. This test matches filenames in the open folder.'
    })[operation];
    let detail = '';
    if (operation === 'open') {
      detail = 'In a separate trial with inspector preloading off, Rove’s first open took ' + time(timings.controls[n]) + '.';
    } else if (operation === 'lookup' && n === '1000') {
      const extra = timings.rechecks.map(row => time(row.rove[metric]) + ' vs ' + time(row.finder[metric]));
      detail = 'Two more sessions, Rove vs Finder, gave ' + extra.join(' and ') + '.';
    } else {
      detail = 'Each app had one initial trial followed by 20 repeats. Timing varies by machine and workload.';
    }
    if (timings.build !== 30) detail += ' Choose build 30 for the film results and comparisons with ForkLift and Marta.';
    $('#evidence-note').textContent = detail;
  }
  sizes.forEach(b => b.addEventListener('click', () => {
    sizes.forEach(other => other.setAttribute('aria-pressed', String(b === other)));
    refresh();
  }));
  [task,stat].forEach(select => select.addEventListener('change', refresh));
  for (const button of editions) {
    button.addEventListener('click', () => {
      const build = button.dataset.edition;
      showBuild(build);
      if (location.protocol === 'https:' || location.protocol === 'http:') {
        const url = new URL(location.href);
        url.searchParams.set('build', build);
        url.hash = 'speed';
        history.replaceState(null, '', url.href);
      }
    });
  }
  const requested = new URLSearchParams(location.search).get('build');
  showBuild(editions.some(b => b.dataset.edition === requested) ? requested : chart.dataset.build);
})();
