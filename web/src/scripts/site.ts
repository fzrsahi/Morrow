// Morrow landing-page interactions. Bundled by Astro as one deferred,
// cacheable module; no framework runtime and no inline data blob.

const root = document.documentElement;
const metaTheme = document.getElementById('meta-theme-color');
const favicon = document.getElementById('site-favicon') as HTMLLinkElement | null;
const skinLabel = document.getElementById('stage-skin-label');
const themeToggle = document.getElementById('theme-toggle') as HTMLButtonElement | null;
const themeToggleLabel = document.getElementById('theme-toggle-label');
const sparkCanvas = document.getElementById('theme-sparks') as HTMLCanvasElement | null;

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
  if (skinLabel) {
    skinLabel.textContent = theme === 'modern' ? 'SKIN: MODERN CLEAN' : 'SKIN: PIXEL RETRO';
  }
  if (themeToggleLabel) {
    themeToggleLabel.textContent = theme === 'modern' ? 'Modern' : 'Pixel';
  }
  const nextLabel = theme === 'modern' ? 'Switch to Pixel Retro skin' : 'Switch to Modern Clean skin';
  themeToggle?.setAttribute('aria-label', nextLabel);
  themeToggle?.setAttribute('title', nextLabel);
}

applyTheme(root.dataset.theme === 'modern' ? 'modern' : 'pixel');

// Solve cubic-bezier(0.16, 1, 0.3, 1) so the spark seam tracks CSS clip-path in lockstep.
function cubicBezierY(t: number): number {
  if (t <= 0) return 0;
  if (t >= 1) return 1;
  const x1 = 0.16;
  const y1 = 1;
  const x2 = 0.3;
  const y2 = 1;
  const sampleX = (u: number) =>
    3 * (1 - u) * (1 - u) * u * x1 + 3 * (1 - u) * u * u * x2 + u * u * u;
  const sampleY = (u: number) =>
    3 * (1 - u) * (1 - u) * u * y1 + 3 * (1 - u) * u * u * y2 + u * u * u;

  let lo = 0;
  let hi = 1;
  let u = t;
  for (let i = 0; i < 8; i++) {
    u = (lo + hi) * 0.5;
    if (sampleX(u) < t) lo = u;
    else hi = u;
  }
  return sampleY(u);
}

interface Spark {
  x: number;
  y: number;
  vx: number;
  vy: number;
  size: number;
  age: number;
  life: number;
  color: string;
}

let sparkRaf = 0;
let activeTransition: { skipTransition: () => void; ready: Promise<void>; finished: Promise<void> } | null = null;
let currentRunId = 0;

function runSparkSweep(toTheme: ThemeMode, durationMs: number): Promise<void> {
  if (sparkRaf) {
    cancelAnimationFrame(sparkRaf);
    sparkRaf = 0;
  }
  if (!sparkCanvas) return Promise.resolve();
  const ctx = sparkCanvas.getContext('2d');
  if (!ctx) return Promise.resolve();

  const width = window.innerWidth;
  const height = window.innerHeight;
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  sparkCanvas.width = Math.round(width * dpr);
  sparkCanvas.height = Math.round(height * dpr);
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

  const dir = toTheme === 'modern' ? 1 : -1;
  const palette =
    toTheme === 'modern'
      ? ['#ffffff', '#7dd3fc', '#6c7bff', '#a5ecff']
      : ['#00e5c3', '#9be9f5', '#ffe29a', '#ffffff'];

  const sparks: Spark[] = [];
  const start = performance.now();
  let lastTime = start;

  return new Promise((resolve) => {
    function frame(now: number) {
      const dt = Math.min(32, now - lastTime);
      lastTime = now;
      const elapsed = now - start;
      const raw = Math.min(1, elapsed / durationMs);
      const eased = cubicBezierY(raw);
      const seamX = dir === 1 ? width * eased : width * (1 - eased);

      ctx.clearRect(0, 0, width, height);

      if (raw < 1) {
        const beamAlpha = raw > 0.9 ? (1 - raw) / 0.1 : 1;
        const wakeWidth = 26;
        const wakeStart = seamX;
        const wakeEnd = seamX - dir * wakeWidth;
        const grad = ctx.createLinearGradient(wakeStart, 0, wakeEnd, 0);
        if (toTheme === 'modern') {
          grad.addColorStop(0, `rgba(255, 255, 255, ${0.85 * beamAlpha})`);
          grad.addColorStop(0.35, `rgba(125, 211, 252, ${0.42 * beamAlpha})`);
          grad.addColorStop(1, 'rgba(108, 123, 255, 0)');
        } else {
          grad.addColorStop(0, `rgba(0, 229, 195, ${0.9 * beamAlpha})`);
          grad.addColorStop(0.4, `rgba(155, 233, 245, ${0.4 * beamAlpha})`);
          grad.addColorStop(1, 'rgba(0, 229, 195, 0)');
        }
        ctx.fillStyle = grad;
        const rectX = dir === 1 ? wakeEnd : wakeStart;
        ctx.fillRect(rectX, 0, wakeWidth, height);

        ctx.fillStyle =
          toTheme === 'modern'
            ? `rgba(255, 255, 255, ${0.92 * beamAlpha})`
            : `rgba(0, 229, 195, ${0.95 * beamAlpha})`;
        ctx.fillRect(seamX - 1, 0, 2, height);

        for (let i = 0; i < 4 && sparks.length < 72; i++) {
          sparks.push({
            x: seamX - dir * (Math.random() * 4),
            y: Math.random() * height,
            vx: -dir * (0.14 + Math.random() * 0.28),
            vy: (Math.random() - 0.5) * 0.14,
            size: toTheme === 'modern' ? 1.5 + Math.random() * 2 : Math.round(2 + Math.random() * 3),
            age: 0,
            life: 240 + Math.random() * 180,
            color: palette[Math.floor(Math.random() * palette.length)],
          });
        }
      }

      for (let i = sparks.length - 1; i >= 0; i--) {
        const s = sparks[i];
        s.age += dt;
        if (s.age >= s.life) {
          sparks.splice(i, 1);
          continue;
        }
        s.x += s.vx * dt;
        s.y += s.vy * dt;
        s.vx *= 0.96;
        const alpha = 1 - s.age / s.life;
        ctx.globalAlpha = alpha;
        ctx.fillStyle = s.color;
        if (toTheme === 'modern') {
          ctx.beginPath();
          ctx.arc(s.x, s.y, s.size, 0, Math.PI * 2);
          ctx.fill();
        } else {
          ctx.fillRect(Math.round(s.x), Math.round(s.y), s.size, s.size);
        }
      }
      ctx.globalAlpha = 1;

      if (raw < 1 || sparks.length > 0) {
        sparkRaf = requestAnimationFrame(frame);
      } else {
        ctx.clearRect(0, 0, width, height);
        sparkRaf = 0;
        resolve();
      }
    }

    sparkRaf = requestAnimationFrame(frame);
  });
}

function toggleThemeWithWipe() {
  const current: ThemeMode = root.dataset.theme === 'modern' ? 'modern' : 'pixel';
  const next: ThemeMode = current === 'modern' ? 'pixel' : 'modern';

  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
    applyTheme(next);
    return;
  }

  const runId = ++currentRunId;
  activeTransition?.skipTransition();
  activeTransition = null;
  if (sparkRaf) {
    cancelAnimationFrame(sparkRaf);
    sparkRaf = 0;
  }

  root.classList.add('is-theme-wiping');

  const docWithVT = document as Document & {
    startViewTransition?: (cb: () => void) => {
      skipTransition: () => void;
      ready: Promise<void>;
      finished: Promise<void>;
    };
  };

  if (typeof docWithVT.startViewTransition === 'function') {
    const vt = docWithVT.startViewTransition(() => {
      applyTheme(next);
    });
    activeTransition = vt;
    const fromClip = next === 'modern' ? 'inset(0 100% 0 0)' : 'inset(0 0 0 100%)';

    const readyDone = vt.ready
      .then(() => {
        if (runId !== currentRunId) return;
        document.documentElement.animate(
          { clipPath: [fromClip, 'inset(0 0 0 0)'] },
          {
            duration: 540,
            easing: 'cubic-bezier(0.16, 1, 0.3, 1)',
            pseudoElement: '::view-transition-new(root)',
          }
        );
        return runSparkSweep(next, 540);
      })
      .catch(() => {});

    Promise.allSettled([vt.finished, readyDone]).then(() => {
      if (runId !== currentRunId) return;
      root.classList.remove('is-theme-wiping');
      activeTransition = null;
    });
  } else {
    applyTheme(next);
    runSparkSweep(next, 480).then(() => {
      if (runId !== currentRunId) return;
      root.classList.remove('is-theme-wiping');
    });
  }
}

themeToggle?.addEventListener('click', toggleThemeWithWipe);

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
