// Morrow landing-page interactions. Bundled by Astro as one deferred,
// cacheable module; no framework runtime and no inline data blob.

const root = document.documentElement;
const metaTheme = document.getElementById('meta-theme-color');
const favicon = document.getElementById('site-favicon') as HTMLLinkElement | null;
const skinSwitch = document.getElementById('skin-switch');

type ThemeMode = 'pixel' | 'modern';

const FAVICON_BY_THEME: Record<ThemeMode, string> = {
  pixel:
    "data:image/svg+xml,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20viewBox='0%200%2020%2020'%3E%3Crect%20x='1'%20y='8'%20width='2'%20height='4'%20fill='%235264E8'/%3E%3Crect%20x='17'%20y='8'%20width='2'%20height='4'%20fill='%235264E8'/%3E%3Crect%20x='4'%20y='3'%20width='12'%20height='1'%20fill='%23fff'/%3E%3Crect%20x='3'%20y='4'%20width='14'%20height='12'%20fill='%23E2E8F0'/%3E%3Crect%20x='4'%20y='16'%20width='12'%20height='1'%20fill='%2394A3B8'/%3E%3Crect%20x='3'%20y='4'%20width='1'%20height='12'%20fill='%2394A3B8'/%3E%3Crect%20x='16'%20y='4'%20width='1'%20height='12'%20fill='%2394A3B8'/%3E%3Crect%20x='9'%20y='4'%20width='2'%20height='1'%20fill='%23FFE29A'/%3E%3Crect%20x='5'%20y='6'%20width='10'%20height='7'%20fill='%23080B14'/%3E%3Cg%20fill='%239BE9F5'%3E%3Crect%20x='6'%20y='9'%20width='1'%20height='1'/%3E%3Crect%20x='7'%20y='8'%20width='1'%20height='1'/%3E%3Crect%20x='8'%20y='9'%20width='1'%20height='1'/%3E%3Crect%20x='11'%20y='9'%20width='1'%20height='1'/%3E%3Crect%20x='12'%20y='8'%20width='1'%20height='1'/%3E%3Crect%20x='13'%20y='9'%20width='1'%20height='1'/%3E%3Crect%20x='8'%20y='11'%20width='1'%20height='1'/%3E%3Crect%20x='9'%20y='12'%20width='2'%20height='1'/%3E%3Crect%20x='11'%20y='11'%20width='1'%20height='1'/%3E%3C/g%3E%3Crect%20x='6'%20y='14'%20width='2'%20height='1'%20fill='%235264E8'/%3E%3Crect%20x='9'%20y='14'%20width='2'%20height='1'%20fill='%235264E8'/%3E%3Crect%20x='12'%20y='14'%20width='2'%20height='1'%20fill='%235264E8'/%3E%3C/svg%3E",
  modern:
    "data:image/svg+xml,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20viewBox='0%200%2064%2064'%3E%3Crect%20x='5'%20y='24'%20width='5'%20height='14'%20rx='2.5'%20fill='%236C7BFF'/%3E%3Crect%20x='54'%20y='24'%20width='5'%20height='14'%20rx='2.5'%20fill='%236C7BFF'/%3E%3Crect%20x='9'%20y='8'%20width='46'%20height='48'%20rx='12'%20fill='%23CBD5E1'/%3E%3Ccircle%20cx='32'%20cy='13'%20r='2.2'%20fill='%23FFE29A'/%3E%3Crect%20x='15'%20y='18'%20width='34'%20height='25'%20rx='7.5'%20fill='%230B1020'%20stroke='%237DD3FC'%20stroke-width='1.5'/%3E%3Cg%20fill='none'%20stroke='%23A5ECFF'%20stroke-width='2.6'%20stroke-linecap='round'%3E%3Cpath%20d='M21%2030.5Q24.5%2025.5%2028%2030.5'/%3E%3Cpath%20d='M36%2030.5Q39.5%2025.5%2043%2030.5'/%3E%3Cpath%20d='M27%2036Q32%2040%2037%2036'/%3E%3C/g%3E%3Ccircle%20cx='26'%20cy='49.5'%20r='1.5'%20fill='%236C7BFF'/%3E%3Ccircle%20cx='32'%20cy='49.5'%20r='1.5'%20fill='%236C7BFF'/%3E%3Ccircle%20cx='38'%20cy='49.5'%20r='1.5'%20fill='%236C7BFF'/%3E%3C/svg%3E",
};

function applyTheme(theme: ThemeMode) {
  root.dataset.theme = theme;
  try {
    localStorage.setItem('morrow-theme', theme);
  } catch {
    // Storage can be unavailable in private browsing; the page still works.
  }
  metaTheme?.setAttribute('content', theme === 'modern' ? '#f3f5f8' : '#080b10');
  favicon?.setAttribute('href', FAVICON_BY_THEME[theme]);
  for (const button of skinSwitch?.querySelectorAll<HTMLButtonElement>('[data-skin]') ?? []) {
    button.setAttribute('aria-pressed', String(button.dataset.skin === theme));
  }
}

applyTheme(root.dataset.theme === 'modern' ? 'modern' : 'pixel');

// The new skin spreads out of the notch switch: a blocky, stair-stepped front
// for Pixel, a smooth circle for Modern.
function revealPolygon(radius: number, x: number, y: number): string {
  const cell = 48;
  const columns = Math.ceil(window.innerWidth / cell);
  const points = ['0px 0px', `${window.innerWidth}px 0px`];
  // Same number of points in every frame, edges snapped to the cell grid.
  for (let column = columns - 1; column >= 0; column--) {
    const dx = (column + 0.5) * cell - x;
    const depth = Math.abs(dx) < radius ? y + Math.sqrt(radius * radius - dx * dx) : 0;
    const snapped = `${Math.ceil(depth / cell) * cell}px`;
    points.push(`${(column + 1) * cell}px ${snapped}`, `${column * cell}px ${snapped}`);
  }
  return `polygon(${points.join(',')})`;
}

function switchSkin(next: ThemeMode) {
  if (next === root.dataset.theme) return;
  if (!document.startViewTransition || window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    applyTheme(next);
    return;
  }

  const box = skinSwitch!.getBoundingClientRect();
  const x = box.left + box.width / 2;
  const y = box.top + box.height / 2;
  const reach = Math.hypot(Math.max(x, window.innerWidth - x), window.innerHeight - y) + 80;
  const pixel = next === 'pixel';
  const clipPath = pixel
    ? Array.from({ length: 15 }, (_, i) => revealPolygon((reach * i) / 14, x, y))
    : [`circle(0px at ${x}px ${y}px)`, `circle(${reach}px at ${x}px ${y}px)`];

  document
    .startViewTransition(() => applyTheme(next))
    .ready.then(() => {
      root.animate(
        { clipPath },
        {
          duration: pixel ? 620 : 560,
          easing: pixel ? 'steps(14)' : 'cubic-bezier(0.16, 1, 0.3, 1)',
          pseudoElement: '::view-transition-new(root)',
        }
      );
    })
    // A second click skips the running transition, which rejects `ready`.
    .catch(() => {});
}

skinSwitch?.addEventListener('click', (event) => {
  const button = (event.target as Element).closest<HTMLButtonElement>('[data-skin]');
  if (button) switchSkin(button.dataset.skin as ThemeMode);
});

// Notch nav: scroll progress, active section, and a compact mobile menu.
const header = document.getElementById('top');
const menuToggle = document.getElementById('notch-menu-toggle');
const island = document.querySelector<HTMLElement>('.notch-island');
const navLinks = [...document.querySelectorAll<HTMLAnchorElement>('.notch-links a')];

function closeMenu() {
  island?.classList.remove('is-open');
  menuToggle?.setAttribute('aria-expanded', 'false');
}

menuToggle?.addEventListener('click', () => {
  const open = island?.classList.toggle('is-open') ?? false;
  menuToggle.setAttribute('aria-expanded', String(open));
});

document.addEventListener('keydown', (event) => {
  if (event.key === 'Escape') closeMenu();
});
for (const link of navLinks) link.addEventListener('click', closeMenu);

let scrollQueued = false;
function updateScrollChrome() {
  scrollQueued = false;
  if (!header) return;
  header.classList.toggle('is-scrolled', window.scrollY > 24);
}
window.addEventListener(
  'scroll',
  () => {
    if (scrollQueued) return;
    scrollQueued = true;
    requestAnimationFrame(updateScrollChrome);
  },
  { passive: true }
);
updateScrollChrome();

if ('IntersectionObserver' in window) {
  const sectionObserver = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        const id = entry.target.id;
        for (const link of navLinks) {
          if (link.hash === `#${id}`) link.setAttribute('aria-current', 'location');
          else link.removeAttribute('aria-current');
        }
      }
    },
    { rootMargin: '-35% 0px -55% 0px' }
  );
  for (const section of document.querySelectorAll<HTMLElement>('main > section[id]')) {
    sectionObserver.observe(section);
  }
}

// Scroll demo: the page position picks the step, and the header notch morphs
// from the menu into what the app would show at that moment.
const demo = document.getElementById('demo');
const demoPin = demo?.querySelector<HTMLElement>('.demo-pin');
const beats = [...document.querySelectorAll<HTMLElement>('.beat')];
const railButtons = [...document.querySelectorAll<HTMLButtonElement>('.demo-rail button')];
const faces = [...document.querySelectorAll<HTMLElement>('.notch-face')];
const FACES = ['', 'work', 'ask', 'run', 'done'];
const FACE_WIDTH: Record<string, number> = { work: 420, ask: 860, run: 420, done: 420 };
let demoStep = 0;

// Null when the demo is not pinned (short viewports).
function demoMetrics() {
  if (!demo || !demoPin || getComputedStyle(demoPin).position !== 'sticky') return null;
  const start = demo.getBoundingClientRect().top + window.scrollY + parseFloat(getComputedStyle(demoPin).marginTop);
  const range = demo.offsetHeight - demoPin.offsetHeight;
  return range > 0 ? { start: Math.max(0, start), range } : null;
}

function sizeNotch() {
  const face = FACES[demoStep];
  if (!island || !face) return;
  const width = Math.min(window.innerWidth - 24, FACE_WIDTH[face]);
  // The approval card keeps the proportions of its capture (1368 x 384, radius 40).
  const scale = width / 1368;
  island.style.width = `${width}px`;
  island.style.height = face === 'ask' ? `${384 * scale}px` : '48px';
  island.style.borderRadius = face === 'ask' ? `0 0 ${40 * scale}px ${40 * scale}px` : '';
}

function showDemoStep(step: number) {
  if (step === demoStep || !island) return;
  const fromMenu = demoStep === 0;
  demoStep = step;
  beats.forEach((beat, i) => beat.classList.toggle('is-on', i === step));
  railButtons.forEach((button, i) => button.setAttribute('aria-current', String(i === step)));
  faces.forEach((face) => face.classList.toggle('is-on', face.dataset.face === FACES[step]));

  if (step === 0) {
    island.classList.remove('is-demo');
    island.style.width = island.style.height = island.style.borderRadius = '';
    return;
  }
  if (fromMenu) {
    closeMenu();
    // Pin the current size first so the width has something to animate from.
    island.style.width = `${island.offsetWidth}px`;
    void island.offsetWidth;
    island.classList.add('is-demo');
  }
  sizeNotch();
}

function syncDemo() {
  const metrics = demoMetrics();
  // Past the demo the notch is the menu again.
  if (!metrics || window.scrollY > metrics.start + metrics.range + 40) {
    showDemoStep(0);
    return;
  }
  const progress = Math.max(0, (window.scrollY - metrics.start) / metrics.range);
  showDemoStep(Math.min(beats.length - 1, Math.floor(progress * beats.length)));
}

function goToDemoStep(step: number) {
  const metrics = demoMetrics();
  if (metrics) window.scrollTo({ top: metrics.start + ((step + 0.5) / beats.length) * metrics.range });
}

railButtons.forEach((button, i) => button.addEventListener('click', () => goToDemoStep(i)));
document.getElementById('demo-allow')?.addEventListener('click', () => goToDemoStep(3));
window.addEventListener('scroll', () => requestAnimationFrame(syncDemo), { passive: true });
window.addEventListener('resize', () => {
  syncDemo();
  sizeNotch();
});
syncDemo();

// Feature tour: page scroll picks the feature while the panel is pinned.
// Clicking a name scrolls to its step, so scroll position stays the only state.
const tour = document.querySelector<HTMLElement>('.tour');
const tourPin = tour?.querySelector<HTMLElement>('.tour-pin');
const tourList = tour?.querySelector<HTMLElement>('.tour-list');
const tourItems = [...document.querySelectorAll<HTMLButtonElement>('[data-tour-step]')];
const tourPanels = [...document.querySelectorAll<HTMLElement>('[data-tour-panel]')];
let tourIndex = 0;

function showTourStep(index: number) {
  if (index === tourIndex) return;
  tourIndex = index;
  tourItems.forEach((item, i) => item.setAttribute('aria-pressed', String(i === index)));
  tourPanels.forEach((panel, i) => panel.classList.toggle('is-active', i === index));
  // Narrow screens scroll the list sideways; never use scrollIntoView, it moves the page.
  const item = tourItems[index];
  if (tourList && item) {
    tourList.scrollTo({ left: item.offsetLeft - (tourList.clientWidth - item.offsetWidth) / 2 });
  }
}

// Null when the panel is not pinned (very short viewports).
function tourMetrics() {
  if (!tour || !tourPin) return null;
  const style = getComputedStyle(tourPin);
  if (style.position !== 'sticky') return null;
  const stickTop = parseFloat(style.top) || 0;
  const paddingTop = parseFloat(getComputedStyle(tour).paddingTop) || 0;
  const start = tour.getBoundingClientRect().top + window.scrollY + paddingTop - stickTop;
  const range = tour.clientHeight - paddingTop * 2 - tourPin.offsetHeight;
  return range > 0 ? { start, range } : null;
}

function syncTour() {
  const metrics = tourMetrics();
  if (!metrics) return;
  const progress = (window.scrollY - metrics.start) / metrics.range;
  const index = Math.floor(progress * tourItems.length);
  showTourStep(Math.min(tourItems.length - 1, Math.max(0, index)));
}

tourItems.forEach((item, index) => {
  item.addEventListener('click', () => {
    const metrics = tourMetrics();
    if (!metrics) {
      showTourStep(index);
      return;
    }
    window.scrollTo({ top: metrics.start + ((index + 0.5) / tourItems.length) * metrics.range });
  });
});

window.addEventListener('scroll', () => requestAnimationFrame(syncTour), { passive: true });
window.addEventListener('resize', syncTour);
syncTour();

// Download Hub: platform tabs, copyable commands, and live GitHub Release sync.
type DownloadTabId = 'macos' | 'windows' | 'linux';
const downloadTabs = [...document.querySelectorAll<HTMLButtonElement>('[data-dl-tab]')];
const downloadPanels = [...document.querySelectorAll<HTMLElement>('[data-dl-panel]')];

function selectDownloadTab(id: DownloadTabId, moveFocus = false) {
  for (const tab of downloadTabs) {
    const active = tab.dataset.dlTab === id;
    tab.setAttribute('aria-selected', String(active));
    tab.tabIndex = active ? 0 : -1;
    if (active && moveFocus) tab.focus();
  }
  for (const panel of downloadPanels) {
    panel.hidden = panel.dataset.dlPanel !== id;
  }
}

for (const tab of downloadTabs) {
  tab.addEventListener('click', () => {
    const id = tab.dataset.dlTab as DownloadTabId | undefined;
    if (id) selectDownloadTab(id);
  });

  tab.addEventListener('keydown', (event) => {
    const index = downloadTabs.indexOf(tab);
    if (index === -1) return;
    let nextIndex = -1;
    if (event.key === 'ArrowRight') nextIndex = (index + 1) % downloadTabs.length;
    else if (event.key === 'ArrowLeft') nextIndex = (index - 1 + downloadTabs.length) % downloadTabs.length;
    else if (event.key === 'Home') nextIndex = 0;
    else if (event.key === 'End') nextIndex = downloadTabs.length - 1;
    if (nextIndex === -1) return;
    event.preventDefault();
    const targetId = downloadTabs[nextIndex].dataset.dlTab as DownloadTabId | undefined;
    if (targetId) selectDownloadTab(targetId, true);
  });
}

for (const link of document.querySelectorAll<HTMLAnchorElement>('[data-select-download]')) {
  link.addEventListener('click', () => {
    const target = link.dataset.selectDownload as DownloadTabId | undefined;
    if (target) selectDownloadTab(target);
  });
}

for (const button of document.querySelectorAll<HTMLButtonElement>('[data-copy-target]')) {
  button.addEventListener('click', async () => {
    const targetId = button.dataset.copyTarget;
    const code = targetId ? document.getElementById(targetId) : null;
    if (!code) return;
    try {
      await navigator.clipboard.writeText(code.textContent?.trim() ?? '');
      button.textContent = 'Copied';
      window.setTimeout(() => {
        button.textContent = 'Copy';
      }, 1600);
    } catch {
      button.textContent = 'Select & copy';
    }
  });
}

interface GitHubReleaseAsset {
  name: string;
  size: number;
  browser_download_url: string;
}

interface GitHubRelease {
  tag_name: string;
  draft: boolean;
  prerelease: boolean;
  html_url: string;
  published_at: string;
  assets: GitHubReleaseAsset[];
}

function formatMegabytes(bytes: number): string {
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

async function syncLatestRelease() {
  const statusEl = document.getElementById('dl-release-status');
  if (!statusEl) return;

  statusEl.textContent = 'Checking GitHub Releases for newer builds...';

  const controller = new AbortController();
  const timeout = window.setTimeout(() => controller.abort(), 6000);

  try {
    const response = await fetch(
      'https://api.github.com/repos/fzrsahi/Morrow/releases?per_page=10',
      {
        headers: { Accept: 'application/vnd.github+json' },
        signal: controller.signal,
      }
    );
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const releases = (await response.json()) as GitHubRelease[];

    const macRelease = releases.find(
      (r) => !r.draft && !r.prerelease && r.assets.some((a) => a.name.toLowerCase().endsWith('.dmg'))
    );
    if (macRelease) {
      const dmg = macRelease.assets.find((a) => a.name.toLowerCase().endsWith('.dmg'));
      const sums = macRelease.assets.find((a) => a.name === 'SHA256SUMS.txt');
      const macBtn = document.getElementById('dl-macos-btn') as HTMLAnchorElement | null;
      const macNotes = document.getElementById('dl-macos-notes') as HTMLAnchorElement | null;
      const macSha = document.getElementById('dl-macos-sha') as HTMLAnchorElement | null;
      const verEl = document.querySelector<HTMLElement>('[data-dl-version]');
      const sizeEl = document.querySelector<HTMLElement>('[data-dl-size]');

      if (dmg && macBtn) macBtn.href = dmg.browser_download_url;
      if (macNotes) macNotes.href = macRelease.html_url;
      if (sums && macSha) macSha.href = sums.browser_download_url;
      if (verEl) verEl.textContent = macRelease.tag_name;
      if (dmg && sizeEl) sizeEl.textContent = formatMegabytes(dmg.size);

      const date = macRelease.published_at.slice(0, 10);
      statusEl.textContent = `Synced with GitHub Releases (${macRelease.tag_name}, ${date}).`;
    } else {
      statusEl.textContent = 'Using direct GitHub Releases link.';
    }

    const winRelease = releases.find(
      (r) =>
        !r.draft &&
        r.prerelease &&
        r.assets.some((a) => /-win-.*\.zip$/i.test(a.name) || a.name.toLowerCase().endsWith('.exe'))
    );
    if (winRelease) {
      const winAsset = winRelease.assets.find(
        (a) => /-win-.*\.zip$/i.test(a.name) || a.name.toLowerCase().endsWith('.exe')
      );
      const winSums = winRelease.assets.find((a) => a.name === 'SHA256SUMS.txt');
      const winBtn = document.getElementById('dl-win-btn') as HTMLAnchorElement | null;
      const winNotes = document.getElementById('dl-win-notes') as HTMLAnchorElement | null;
      const winSha = document.getElementById('dl-win-sha') as HTMLAnchorElement | null;
      const winMeta = document.getElementById('dl-win-meta');

      if (winAsset && winBtn) winBtn.href = winAsset.browser_download_url;
      if (winNotes) winNotes.href = winRelease.html_url;
      if (winSums && winSha) winSha.href = winSums.browser_download_url;
      if (winAsset && winMeta) {
        winMeta.textContent = `${winRelease.tag_name} · Windows 10/11 (x64) · ${formatMegabytes(winAsset.size)} · Unsigned portable`;
      }
    }
  } catch {
    statusEl.textContent = 'Using direct GitHub Releases link (live check unavailable).';
  } finally {
    window.clearTimeout(timeout);
  }
}

void syncLatestRelease();

// Section reveals. The head script only adds .reveal-ready when this API
// exists, so content can never be left hidden by a failed reveal script.
const revealElements = [...document.querySelectorAll<HTMLElement>('[data-reveal]')];
if ('IntersectionObserver' in window) {
  const revealObserver = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        entry.target.classList.add('is-visible');
        revealObserver.unobserve(entry.target);
      }
    },
    { threshold: 0.12 }
  );
  for (const element of revealElements) revealObserver.observe(element);
}
