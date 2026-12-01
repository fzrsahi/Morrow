// Morrow landing-page interactions. Bundled by Astro as one deferred,
// cacheable module; no framework runtime and no inline data blob.

const root = document.documentElement;
const metaTheme = document.getElementById('meta-theme-color');
const skinLabel = document.getElementById('stage-skin-label');

function applyTheme(theme: string) {
  root.dataset.theme = theme;
  try {
    localStorage.setItem('morrow-theme', theme);
  } catch {
    // Storage can be unavailable in private browsing; the page still works.
  }
  for (const button of document.querySelectorAll<HTMLButtonElement>('[data-theme-set]')) {
    button.setAttribute('aria-pressed', String(button.dataset.themeSet === theme));
  }
  metaTheme?.setAttribute('content', theme === 'modern' ? '#f3f5f8' : '#080b10');
  if (skinLabel) {
    skinLabel.textContent = theme === 'modern' ? 'SKIN: MODERN CLEAN' : 'SKIN: PIXEL RETRO';
  }
}

applyTheme(root.dataset.theme === 'modern' ? 'modern' : 'pixel');
for (const button of document.querySelectorAll<HTMLButtonElement>('[data-theme-set]')) {
  button.addEventListener('click', () => applyTheme(button.dataset.themeSet ?? 'pixel'));
}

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
  const max = document.documentElement.scrollHeight - window.innerHeight;
  const progress = max > 0 ? Math.min(1, Math.max(0, window.scrollY / max)) : 0;
  header.style.setProperty('--progress', String(progress));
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

// Hero stage tabs. Copy comes from data attributes on the buttons, so the
// script does not need a duplicated JSON payload of every feature shot.
const stageTitle = document.getElementById('stage-title');
const stageSummary = document.getElementById('stage-summary');
const stageDetail = document.getElementById('stage-detail');

function selectTab(button: HTMLButtonElement) {
  const id = button.dataset.tabTarget;
  if (!id) return;
  for (const tab of document.querySelectorAll<HTMLButtonElement>('[data-tab-target]')) {
    tab.setAttribute('aria-selected', String(tab === button));
  }
  for (const panel of document.querySelectorAll<HTMLElement>('[data-tab-panel]')) {
    panel.classList.toggle('is-active', panel.dataset.tabPanel === id);
  }
  if (stageTitle) stageTitle.textContent = button.dataset.title ?? '';
  if (stageSummary) stageSummary.textContent = button.dataset.summary ?? '';
  if (stageDetail) stageDetail.textContent = button.dataset.detail ?? '';
}

for (const tab of document.querySelectorAll<HTMLButtonElement>('[data-tab-target]')) {
  tab.addEventListener('click', () => selectTab(tab));
}

// Split comparator: reuse the hero's existing image attributes as the source
// of truth instead of shipping the shot catalogue twice.
function shotImage(id: string, skin: 'pixel' | 'modern') {
  const panel = document.querySelector<HTMLElement>(`[data-tab-panel="${id}"]`);
  return panel?.querySelector<HTMLImageElement>(skin === 'pixel' ? '.shot-pixel' : '.shot-modern');
}

const splitArena = document.getElementById('split-arena');
const splitRange = document.getElementById('split-range') as HTMLInputElement | null;
const splitPixel = document.getElementById('split-img-pixel') as HTMLImageElement | null;
const splitModern = document.getElementById('split-img-modern') as HTMLImageElement | null;

splitRange?.addEventListener('input', () => {
  splitArena?.style.setProperty('--split', `${splitRange.value}%`);
});

for (const pill of document.querySelectorAll<HTMLButtonElement>('[data-split-surface]')) {
  pill.addEventListener('click', () => {
    const id = pill.dataset.splitSurface;
    if (!id) return;
    const pixel = shotImage(id, 'pixel');
    const modern = shotImage(id, 'modern');
    if (!pixel || !modern) return;
    for (const other of document.querySelectorAll<HTMLButtonElement>('[data-split-surface]')) {
      other.setAttribute('aria-pressed', String(other === pill));
    }
    for (const [target, source] of [
      [splitPixel, pixel],
      [splitModern, modern],
    ] as const) {
      if (!target || !source) continue;
      target.src = source.getAttribute('src') ?? '';
      target.alt = source.alt;
      target.width = source.width;
      target.height = source.height;
    }
  });
}

// Surface mosaic: one range input drives the Pixel/Modern seam on all eight
// real captures; Follow skin hands control back to the notch switch.
const surfaceGrid = document.getElementById('surface-grid');
const wipeRange = document.getElementById('wipe-range') as HTMLInputElement | null;
const wipeValue = document.getElementById('wipe-value');
const wipeStatus = document.getElementById('wipe-status');
const wipeButtons = {
  split: document.getElementById('wipe-mode-split'),
  follow: document.getElementById('wipe-mode-follow'),
};

function setWipeMode(mode: 'split' | 'follow') {
  surfaceGrid?.setAttribute('data-mode', mode);
  for (const [key, button] of Object.entries(wipeButtons)) {
    button?.setAttribute('aria-pressed', String(key === mode));
  }
  if (wipeRange) wipeRange.disabled = mode === 'follow';
  if (wipeStatus) {
    wipeStatus.textContent =
      mode === 'follow'
        ? 'Surfaces now follow the page skin. Use the Pixel or Modern switch in the notch.'
        : `Split mode. Pixel Retro revealed across all surfaces at ${wipeRange?.value ?? 50} percent.`;
  }
}

wipeButtons.split?.addEventListener('click', () => setWipeMode('split'));
wipeButtons.follow?.addEventListener('click', () => setWipeMode('follow'));
wipeRange?.addEventListener('input', () => {
  surfaceGrid?.style.setProperty('--wipe', `${wipeRange.value}%`);
  if (wipeValue) wipeValue.textContent = `${wipeRange.value}%`;
});

// Install command copy.
const copyButton = document.getElementById('copy-install');
const installCommand = document.getElementById('install-cmd');
copyButton?.addEventListener('click', async () => {
  if (!installCommand) return;
  try {
    await navigator.clipboard.writeText(installCommand.textContent?.trim() ?? '');
    copyButton.textContent = 'Copied';
    window.setTimeout(() => {
      copyButton.textContent = 'Copy';
    }, 1600);
  } catch {
    copyButton.textContent = 'Select & copy';
  }
});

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
