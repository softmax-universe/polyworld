'use strict';

const icons = {
  menu: '<path d="M3 5h18M3 12h18M3 19h18"/>',
  search: '<circle cx="10.5" cy="10.5" r="7.25"/><path d="m16 16 5 5"/>',
  dice: '<rect x="4" y="4" width="16" height="16" rx="3" transform="rotate(30 12 12)"/><path stroke-width="3" d="M10.5 6.5h.01M12 12h.01M13.5 17.5h.01"/>',
  external: '<path d="M13 4h7v7m0-7L10 14m-1-9H4v15h15v-5"/>',
  grid: '<rect x="3" y="3" width="7" height="7" rx="1.3"/><rect x="14" y="3" width="7" height="7" rx="1.3"/><rect x="3" y="14" width="7" height="7" rx="1.3"/><rect x="14" y="14" width="7" height="7" rx="1.3"/>',
  list: '<path d="M3 5h2m4 0h12M3 12h2m4 0h12M3 19h2m4 0h12"/>',
  controller: '<path d="M8 5h8q4 0 5 6l1 6a2.6 2.6 0 0 1-4.6 1.5L15 16H9l-2.4 2.5A2.6 2.6 0 0 1 2 17l1-6q1-6 5-6ZM6 11h4m-2-2v4m7-1h.1m2-2h.1"/>',
  heart: '<path d="M12 21C10 19 2 14 2 8.5 2 2.5 9 1 12 6c3-5 10-3.5 10 2.5C22 14 14 19 12 21Z"/>',
  clock: '<path d="M3 4v5h5M3 9a9.2 9.2 0 1 1 .8 8M12 7v5l3.5 2"/>',
  crown: '<path d="m2 6 5.5 4L12 3l4.5 7L22 6l-2 11H4ZM5 21h14"/>',
  swords: '<path d="M3 3l4 1 12 13-2 2L4 7Zm11 17 6-6m-2 4 4 4m-12-8-5 5m2-5-3 3m0-3 6 6m-4-2-4 4M14 7l3-3 4-1-1 4-3 3"/>',
  gem: '<path d="M2 9 7 3h10l5 6-10 12Zm0 0h20M12 21 8 9l4-6 4 6Z"/>',
  cards: '<rect x="10" y="4" width="11" height="16" rx="2" transform="rotate(11 15 12)"/><path d="m6.5 5-3 .8q-2 .5-1.6 2.5l2.4 10q.4 1.7 2 1.4M16 9l1.5 3-2.5 2-1.5-3Z"/>',
  box: '<path d="m12 2 9 5v10l-9 5-9-5V7Zm0 20V12m-9-5 9 5 9-5M7.5 4.5l9 5"/>',
  user: '<circle cx="12" cy="7" r="4"/><path d="M4 21v-2a6 6 0 0 1 6-5h4a6 6 0 0 1 6 5v2"/>',
  users: '<circle cx="9" cy="7" r="3.7"/><path d="M2 21v-2q0-5 5-5h4q5 0 5 5v2m0-18a4 4 0 0 1 0 8m3 4q3 1 3 5"/>',
  layers: '<path d="m12 2 10 5-10 5L2 7ZM2 12l10 5 10-5M2 17l10 5 10-5"/>',
  sort: '<path d="M3 6h18M3 12h12M3 18h6"/>',
  left: '<path d="m15 5-7 7 7 7"/>',
  right: '<path d="m9 5 7 7-7 7"/>',
  down: '<path d="m6 9 6 6 6-6"/>',
  star: '<path fill="currentColor" d="m12 2 3 6.5 7 1-5 5 1.2 7-6.2-3.4-6.2 3.4L7 14.5l-5-5 7-1Z"/>',
  play: '<path fill="currentColor" d="M5 3q0-1 1 0l15 9-15 9q-1 1-1 0Z"/>',
  verified: '<path d="m12 2 8 3v6q0 7-8 11-8-4-8-11V5Z"/><path d="m8.5 11 2.5 2.5 5-5"/>',
  timer: '<circle cx="12" cy="14" r="8"/><path d="M10 2h4m-2 0v4m6 2 2-2m-8 8 3-3"/>',
  bolt: '<path d="M14 2 4 14h7l-1 8 10-12h-7Z"/>',
  world: '<circle cx="12" cy="12" r="10"/><ellipse cx="12" cy="12" rx="4" ry="10"/><path d="M2 12h20"/>'
};

const $ = selector => document.querySelector(selector);
const icon = name => `<svg viewBox="0 0 24 24" aria-hidden="true">${icons[name]}</svg>`;
document.querySelectorAll('[data-icon]').forEach(el => el.innerHTML = icon(el.dataset.icon));

const sections = {
  Browse: { 'All games': 'controller', Favorites: 'heart', 'Recently played': 'clock' },
  Genres: { Strategy: 'crown', 'Battle arena': 'swords', 'Role-playing': 'gem', 'Card games': 'cards', Sandbox: 'box' },
  'Play mode': { 'Single-player': 'user', Multiplayer: 'users' }
};

function savedIds(key) {
  try {
    const ids = JSON.parse(localStorage.getItem('polyworld.' + key) || '[]');
    return ids.filter(id => games.some(g => g.id === id));
  } catch {
    return [];
  }
}

function saveIds(key, ids) {
  try {
    localStorage.setItem('polyworld.' + key, JSON.stringify(ids));
  } catch {
    // Keep session state even in browsers with storage disabled.
  }
}

let favorites = savedIds('favorites');
let recent = savedIds('recent');
let slide = 0;
let layout = 'grid';
let category = 'All games';
let catalogScroll = 0;
const search = $('#search');
const sort = $('.sort select');

function groupHref(label) {
  return label === 'All games' ? '#' : '#browse/' + encodeURIComponent(label);
}

$('#sidebar').innerHTML = Object.entries(sections).map(([section, links]) => `
  <section>
    <h2>${section}</h2>
    ${Object.entries(links).map(([label, symbol]) => `
      <a href="${groupHref(label)}" data-category="${label}">${icon(symbol)}${label}</a>
    `).join('')}
  </section>
`).join('') + '<a class="showcase" href="https://games.polyworld.gg/showcase.html" target="_blank" rel="noopener">Showcase ' + icon('external') + '</a>';

function favoriteButton(game, wide = false) {
  const button = document.createElement('button');
  button.className = 'favorite ' + (wide ? 'wide' : 'icon-button');
  button.dataset.favorite = game.id;
  updateFavorite(button, game);
  return button.outerHTML;
}

function updateFavorite(button, game) {
  const added = favorites.includes(game.id);
  button.title = added ? 'Remove from favorites' : 'Add to favorites';
  button.setAttribute('aria-label', button.title + ' · ' + game.title);
  button.setAttribute('aria-pressed', added);
  button.innerHTML = icon('heart');
  if (button.classList.contains('wide')) button.append(added ? 'Favorited' : button.title);
}

function showSlide(index) {
  slide = (index + featured.length) % featured.length;
  const game = games.find(g => g.id === featured[slide]);
  $('#slide').innerHTML = `
    <img class="scene" src="art/${game.id}-banner.webp" fetchpriority="high" alt="">
    <div class="feature-copy">
      <div class="eyebrow">${icon('star')} Featured game</div>
      <h2>${game.title}</h2>
      <p>${game.description}</p>
      <div class="actions">
        <a class="primary" href="#game/${game.id}" aria-label="View versions of ${game.title}">${icon('layers')}View versions</a>
        ${favoriteButton(game)}
      </div>
    </div>`;
  $('.dots').innerHTML = featured.map((id, i) =>
    `<button data-slide="${i}" aria-label="Show ${games.find(g => g.id === id).title}" aria-pressed="${slide === i}"></button>`
  ).join('');
}

function card(game) {
  return `<article>
    <a class="game" href="#game/${game.id}">
      <img src="art/${game.id}.webp" alt="">
      <div class="caption">
        <h2>${game.title}</h2>
        <div class="metadata"><span>${game.genre}</span> ${game.variants.length + 1} versions</div>
      </div>
      <span class="more">${icon('right')}</span>
    </a>
    ${favoriteButton(game)}
  </article>`;
}

function renderGames() {
  const term = search.value.trim().toLowerCase();
  const recentView = category === 'Recently played';
  const results = games.filter(game => {
    const inCategory = category === 'All games' || game.genre === category ||
      game.modes.includes(category) || (category === 'Favorites' && favorites.includes(game.id)) ||
      (recentView && recent.includes(game.id));
    const initials = game.title.split(' ').map(word => word[0]).join('');
    return inCategory && [game.title, initials, game.genre, ...game.variants.map(v => v.name)]
      .some(text => text.toLowerCase().includes(term));
  });
  if (sort.value === 'name') results.sort((a, b) => a.title.localeCompare(b.title));
  else if (sort.value === 'versions') results.sort((a, b) => b.variants.length - a.variants.length);
  else if (recentView) results.sort((a, b) => recent.indexOf(a.id) - recent.indexOf(b.id));

  $('#feature').hidden = !!term || category !== 'All games';
  $('#heading').textContent = term && category === 'All games' ? 'Search results' : category;
  $('#count').textContent = results.length;
  sort.options[0].textContent = recentView ? 'Most recent' : 'Featured';
  $('#games').className = layout;
  $('#games').innerHTML = results.map(card).join('');
  for (const button of document.querySelectorAll('[data-view]')) {
    button.setAttribute('aria-pressed', button.dataset.view === layout);
  }
  $('.empty').hidden = results.length > 0;
  if (results.length === 0) {
    $('.empty h2').textContent = term ? 'No games found' : recentView ? 'No games played yet' : 'No favorites yet';
    $('.empty p').textContent = term ? 'Try another name or genre.' : recentView
      ? 'Launch a game to see it here.' : 'Use the heart on a game to save it here.';
  }
}

function versionRow(game, version) {
  const url = new URL(version.path, gamesHost);
  return `<a class="version" data-play="${game.id}" href="${url.href}" target="_blank" rel="noopener">
    <span class="version-icon">${icon(version.icon || 'verified')}</span>
    <div><h3>${version.name || game.title}${version.version ? ` <small>${version.version}</small>` : ''}</h3>
    <p>${version.text}</p></div>
    <span class="play">${icon('play')}Play</span>
  </a>`;
}

function renderDetail(game) {
  document.title = game.title + ' · Polyworld Store';
  $('#details').innerHTML = `
    <a class="back" href="${groupHref(category)}">${icon('left')}${category}</a>
    <div class="game-details">
      <img class="poster" src="art/${game.id}.webp" alt="">
      <div class="summary">
        <h1>${game.title}</h1>
        <div class="metadata">${[game.genre, ...game.modes].join(' <span>·</span> ')}</div>
        <p>${game.description}</p>
        ${favoriteButton(game, true)}
      </div>
      <div class="versions">
        <h2>Official version</h2>
        <div class="official">${versionRow(game, game.official)}</div>
        <h2>Popular variants</h2>
        <div class="variants">${game.variants.map(v => versionRow(game, v)).join('')}</div>
        <p class="launch-note">${icon('external')}Games open in a new tab on Polyworld.gg</p>
      </div>
    </div>`;
}

function menu(open) {
  document.body.classList.toggle('open', open);
  $('#menu').setAttribute('aria-expanded', open);
  $('main').inert = open;
}

function route() {
  menu(false);
  const hash = location.hash;
  const game = games.find(g => hash === '#game/' + g.id);
  const wasDetail = !$('#details').hidden;
  if (game && !wasDetail) catalogScroll = window.scrollY;
  $('#catalog').hidden = !!game;
  $('#details').hidden = !game;
  if (game) {
    renderDetail(game);
  } else {
    category = Array.from(document.querySelectorAll('[data-category]'))
      .find(a => a.hash === hash)?.dataset.category || 'All games';
    document.title = category + ' · Polyworld Store';
    for (const link of document.querySelectorAll('[data-category]')) {
      if (link.dataset.category === category) link.setAttribute('aria-current', 'page');
      else link.removeAttribute('aria-current');
    }
    if (!wasDetail) search.value = '';
    showSlide(slide);
    renderGames();
  }
  if (document.activeElement !== search) $('main').focus({preventScroll: true});
  window.scrollTo(0, wasDetail && !game ? catalogScroll : 0);
}

document.addEventListener('click', event => {
  const button = event.target.closest('button');
  const link = event.target.closest('a');
  if (link?.dataset.play) {
    recent = [link.dataset.play, ...recent.filter(id => id !== link.dataset.play)];
    saveIds('recent', recent);
  }
  if (link?.matches('.brand, .top-links .active, [data-category], .empty a')) {
    search.value = '';
    catalogScroll = 0;
    if (link.hash === location.hash) {
      event.preventDefault();
      route();
    }
  }
  if (!button) return;
  const {favorite, view, step, slide: index} = button.dataset;
  if (favorite) {
    favorites = favorites.includes(favorite) ? favorites.filter(id => id !== favorite) : [...favorites, favorite];
    saveIds('favorites', favorites);
    const game = games.find(g => g.id === favorite);
    for (const other of document.querySelectorAll(`[data-favorite="${favorite}"]`)) {
      updateFavorite(other, game);
    }
    if (category === 'Favorites') renderGames();
  }
  if (view) {
    layout = view;
    renderGames();
  }
  if (step) showSlide(slide + Number(step));
  if (index != null) {
    showSlide(Number(index));
    $(`[data-slide="${slide}"]`).focus({preventScroll: true});
  }
});

$('#random').onclick = () => {
  const choices = games.filter(g => location.hash !== '#game/' + g.id);
  location.hash = 'game/' + choices[Math.floor(Math.random() * choices.length)].id;
};
$('#menu').onclick = () => menu(!document.body.classList.contains('open'));
$('#scrim').onclick = () => menu(false);
matchMedia('(max-width: 900px)').addEventListener('change', () => menu(false));
sort.onchange = renderGames;
search.oninput = () => {
  menu(false);
  if (!$('#details').hidden) {
    catalogScroll = 0;
    location.hash = '';
  } else {
    renderGames();
    window.scrollTo(0, 0);
  }
};
document.addEventListener('keydown', event => {
  if (event.key === 'Escape') {
    if (document.body.classList.contains('open')) {
      menu(false);
      $('#menu').focus();
    } else if (document.activeElement === search && !search.value) {
      search.blur();
    }
  }
  if (event.key === '/' && document.activeElement !== search && !(event.metaKey || event.ctrlKey || event.altKey)) {
    event.preventDefault();
    menu(false);
    search.focus();
  }
});
history.scrollRestoration = 'manual';
window.addEventListener('hashchange', route);
route();
