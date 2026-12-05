/* ============================================================
 * | Otter Repo Graph: Atlas-UIKit Flows visual renderer      |
 * | -> Flared tapered cubic wires, glowing ports, travelling |
 * |    light orbs, role glyphs, hover/select highlighting,   |
 * |    and Dark/Light Atlas theme switching.                 |
 * ============================================================ */

window.OtterFlows = (() => {
  const SVG_NS = 'http://www.w3.org/2000/svg';
  const STEPS = 36;
  const WIRE_BASE_WIDTH = 1.9;
  const WIRE_FLARE_WIDTH = 5.4;
  const LIGHT_PERIOD_SEC = 4.6;
  const THEME_STORAGE_KEY = 'otter.graph.theme.v1';

  const SERIES_TONES = [
    'var(--blue)',
    'var(--recommendation)',
    'var(--orange)',
    'var(--pink)',
    'var(--plum)',
    'var(--green)',
    'var(--amber)',
    'var(--red)'
  ];

  const ROLE_META = {
    api:               { tone: 'var(--green)',          glyph: 'play' },
    init:              { tone: 'var(--amber)',          glyph: 'sparkle' },
    orchestrator:      { tone: 'var(--orange)',         glyph: 'network' },
    meta_orchestrator: { tone: 'var(--orange)',         glyph: 'network' },
    metaOrchestrator:  { tone: 'var(--orange)',         glyph: 'network' },
    truth_builder:     { tone: 'var(--blue)',           glyph: 'chip' },
    truthBuilder:      { tone: 'var(--blue)',           glyph: 'chip' },
    parser:            { tone: 'var(--blue)',           glyph: 'chip' },
    actor:             { tone: 'var(--recommendation)', glyph: 'bolt' },
    state_controller:  { tone: 'var(--plum)',           glyph: 'drives' },
    truth_state:       { tone: 'var(--plum)',           glyph: 'drives' },
    truthState:        { tone: 'var(--plum)',           glyph: 'drives' },
    memory:            { tone: 'var(--plum)',           glyph: 'drives' },
    data_writer:       { tone: 'var(--pink)',           glyph: 'forward' },
    dataWriter:        { tone: 'var(--pink)',           glyph: 'forward' },
    encryptor:         { tone: 'var(--pink)',           glyph: 'shield' },
    data_fetcher:      { tone: 'var(--recommendation)', glyph: 'download' },
    dataFetcher:       { tone: 'var(--recommendation)', glyph: 'download' },
    sanitizer:         { tone: 'var(--green)',          glyph: 'shield' },
    decryptor:         { tone: 'var(--green)',          glyph: 'shield' },
    math:              { tone: 'var(--blue)',           glyph: 'sparkle' },
    helper:            { tone: 'var(--green)',          glyph: 'code' },
    wrapper:           { tone: 'var(--recommendation)', glyph: 'code' },
    configurator:      { tone: 'var(--amber)',          glyph: 'drives' }
  };

  const GLYPHS = {
    play: '<polygon points="7,5 19,12 7,19" fill="currentColor" stroke="none"/>',
    chip: '<rect x="7" y="7" width="10" height="10" rx="2"/><path d="M9.5 4v3M14.5 4v3M9.5 17v3M14.5 17v3M4 9.5h3M4 14.5h3M17 9.5h3M17 14.5h3"/>',
    bolt: '<path d="M13 3L5.5 13h5.5L9.5 21l8.5-10.5h-5.5L13 3Z"/>',
    drives: '<rect x="4.5" y="5.5" width="15" height="5.5" rx="2"/><rect x="4.5" y="13" width="15" height="5.5" rx="2"/><circle cx="8" cy="8.25" r="0.9" fill="currentColor"/><circle cx="8" cy="15.75" r="0.9" fill="currentColor"/>',
    forward: '<path d="M5 12h12"/><path d="m12.5 7 5 5-5 5"/>',
    network: '<circle cx="6.5" cy="12" r="2.2"/><circle cx="17.5" cy="6.5" r="2.2"/><circle cx="17.5" cy="17.5" r="2.2"/><path d="M8.5 11 15.5 7.5M8.5 13 15.5 16.5"/>',
    sparkle: '<path d="M12 3.5 14 9.5 20 11.5 14 13.5 12 19.5 10 13.5 4 11.5 10 9.5 12 3.5Z"/>',
    shield: '<path d="M12 3.8 18.5 6.5v5.3c0 4-2.7 7-6.5 8.4-3.8-1.4-6.5-4.4-6.5-8.4V6.5L12 3.8Z"/>',
    download: '<path d="M12 4.5v10.5"/><path d="m8 11.5 4 4 4-4"/><path d="M5.5 19h13"/>',
    code: '<path d="m8.5 8-4 4 4 4"/><path d="m15.5 8 4 4-4 4"/><path d="m13.2 6.5-2.4 11"/>'
  };

  let hoveredNodeId = '';
  let hoveredEdgeIdx = -1;
  let renderedWires = [];
  let animRafId = 0;

  function hashText(text) {
    let h = 2166136261;
    const s = String(text || '');
    for (let i = 0; i < s.length; i += 1) {
      h ^= s.charCodeAt(i);
      h = Math.imul(h, 16777619);
    }
    return h >>> 0;
  }

  function seriesTone(index) {
    const len = SERIES_TONES.length;
    return SERIES_TONES[((index % len) + len) % len];
  }

  function socketTone(socket, outputs = false) {
    const key = `${outputs ? 'out' : 'in'}:${socket.typeName || socket.name || ''}`;
    return seriesTone(hashText(key));
  }

  function moduleTone(modulePath) {
    return seriesTone(hashText(String(modulePath || 'root')));
  }

  function nodeMeta(role, nodeKind) {
    if (nodeKind === 'api') return ROLE_META.api;
    if (nodeKind === 'init') return ROLE_META.init;
    const key = String(role || '').trim();
    return ROLE_META[key] || ROLE_META.helper;
  }

  function glyphSvg(name) {
    const body = GLYPHS[name] || GLYPHS.code;
    return `<svg class="node-glyph-svg" viewBox="0 0 24 24" aria-hidden="true">${body}</svg>`;
  }

  function portSvg(side, connected, tone) {
    if (side === 'out') {
      return `
        <span class="atlas-port atlas-port-out${connected ? ' is-connected' : ''}" style="--port-tone: ${tone}" aria-hidden="true">
          <svg viewBox="-10 -10 20 20">
            <circle class="port-halo" cx="0" cy="0" r="6.2"/>
            <circle class="port-core" cx="0" cy="0" r="3.4"/>
          </svg>
        </span>
      `;
    }
    return `
      <span class="atlas-port atlas-port-in${connected ? ' is-connected' : ''}" style="--port-tone: ${tone}" aria-hidden="true">
        <svg viewBox="-10 -10 20 20">
          <circle class="port-halo" cx="0" cy="0" r="6.6"/>
          <path class="port-arc" d="M 3.5 -6.06 A 7 7 0 0 1 6.06 -3.5"/>
          <path class="port-arc" d="M 6.06 3.5 A 7 7 0 0 1 3.5 6.06"/>
          <circle class="port-core" cx="0" cy="0" r="3.8"/>
        </svg>
      </span>
    `;
  }

  /* ---- Atlas-UIKit figures.nim geometry ---- */

  function cubicPoints(a, c1, c2, b, steps = STEPS) {
    const pts = new Array(steps + 1);
    for (let i = 0; i <= steps; i += 1) {
      const t = i / steps;
      const u = 1 - t;
      const u2 = u * u;
      const t2 = t * t;
      pts[i] = {
        x: u2 * u * a.x + 3 * u2 * t * c1.x + 3 * u * t2 * c2.x + t2 * t * b.x,
        y: u2 * u * a.y + 3 * u2 * t * c1.y + 3 * u * t2 * c2.y + t2 * t * b.y
      };
    }
    return pts;
  }

  function flaredWidths(steps = STEPS, base = WIRE_BASE_WIDTH, flare = WIRE_FLARE_WIDTH) {
    const widths = new Array(steps + 1);
    for (let i = 0; i <= steps; i += 1) {
      const t = i / steps;
      widths[i] = base + flare * (Math.exp(-t / 0.07) + Math.exp(-(1 - t) / 0.07));
    }
    return widths;
  }

  const FLARED_WIDTHS = flaredWidths(STEPS);

  function normalAt(pts, i) {
    const prev = pts[Math.max(0, i - 1)];
    const next = pts[Math.min(pts.length - 1, i + 1)];
    const dx = next.x - prev.x;
    const dy = next.y - prev.y;
    const len = Math.max(1e-6, Math.hypot(dx, dy));
    return { x: -dy / len, y: dx / len };
  }

  function fmt(n) {
    return (Math.round(n * 10) / 10).toString();
  }

  function taperPolygonPath(pts, widths = FLARED_WIDTHS) {
    if (pts.length < 2) return '';
    const left = new Array(pts.length);
    const right = new Array(pts.length);
    for (let i = 0; i < pts.length; i += 1) {
      const n = normalAt(pts, i);
      const half = (widths[i] || 0) * 0.5;
      left[i] = `${fmt(pts[i].x + n.x * half)} ${fmt(pts[i].y + n.y * half)}`;
      right[i] = `${fmt(pts[i].x - n.x * half)} ${fmt(pts[i].y - n.y * half)}`;
    }
    let d = `M ${left[0]}`;
    for (let i = 1; i < left.length; i += 1) d += ` L ${left[i]}`;
    for (let i = right.length - 1; i >= 0; i -= 1) d += ` L ${right[i]}`;
    return `${d} Z`;
  }

  function polylinePath(pts, start = 0, end = pts.length - 1) {
    if (pts.length < 2 || end <= start) return '';
    let d = `M ${fmt(pts[start].x)} ${fmt(pts[start].y)}`;
    for (let i = start + 1; i <= end; i += 1) {
      d += ` L ${fmt(pts[i].x)} ${fmt(pts[i].y)}`;
    }
    return d;
  }

  function buildArcLengths(pts) {
    const cum = new Array(pts.length);
    cum[0] = 0;
    for (let i = 1; i < pts.length; i += 1) {
      cum[i] = cum[i - 1] + Math.hypot(pts[i].x - pts[i - 1].x, pts[i].y - pts[i - 1].y);
    }
    return cum;
  }

  function pointAlong(pts, cumLengths, t) {
    if (!pts.length) return { x: 0, y: 0 };
    const total = cumLengths[cumLengths.length - 1] || 0;
    if (total <= 1e-6) return pts[0];
    const want = Math.max(0, Math.min(1, t)) * total;
    for (let i = 1; i < pts.length; i += 1) {
      if (cumLengths[i] >= want) {
        const seg = cumLengths[i] - cumLengths[i - 1];
        const frac = seg > 1e-6 ? (want - cumLengths[i - 1]) / seg : 0;
        return {
          x: pts[i - 1].x + (pts[i].x - pts[i - 1].x) * frac,
          y: pts[i - 1].y + (pts[i].y - pts[i - 1].y) * frac
        };
      }
    }
    return pts[pts.length - 1];
  }

  function wireCurve(from, to) {
    const a = { x: from.x + from.width, y: from.y + from.height * 0.5 };
    const b = { x: to.x, y: to.y + to.height * 0.5 };
    const dx = b.x - a.x;
    const dist = Math.hypot(dx, b.y - a.y);
    const pull = dx >= -20
      ? Math.max(44, Math.min(240, dist * 0.45))
      : Math.max(96, Math.min(260, Math.abs(dx) * 0.45 + 72));
    const c1 = { x: a.x + pull, y: a.y };
    const c2 = { x: b.x - pull, y: b.y };
    return cubicPoints(a, c1, c2, b, STEPS);
  }

  function ensureSvgDefs(svgEl) {
    const defs = document.createElementNS(SVG_NS, 'defs');
    defs.innerHTML = `
      <filter id="atlas-wire-glow" x="-35%" y="-35%" width="170%" height="170%">
        <feGaussianBlur in="SourceGraphic" stdDeviation="3.4" result="blur"/>
        <feMerge>
          <feMergeNode in="blur"/>
          <feMergeNode in="SourceGraphic"/>
        </feMerge>
      </filter>
      <filter id="atlas-orb-glow" x="-120%" y="-120%" width="340%" height="340%">
        <feGaussianBlur in="SourceGraphic" stdDeviation="2.6" result="blur"/>
        <feMerge>
          <feMergeNode in="blur"/>
          <feMergeNode in="blur"/>
          <feMergeNode in="SourceGraphic"/>
        </feMerge>
      </filter>
    `;
    svgEl.appendChild(defs);
  }

  /* ---- Travelling light animation (active only while wires are lit) ---- */

  function stopAnimLoop() {
    if (animRafId) {
      window.cancelAnimationFrame(animRafId);
      animRafId = 0;
    }
  }

  function tickLights() {
    const nowSec = performance.now() / 1000;
    let activeCount = 0;
    for (let i = 0; i < renderedWires.length; i += 1) {
      const w = renderedWires[i];
      if (!w.moving || !w.orbEl) continue;
      activeCount += 1;
      const phase = ((nowSec / LIGHT_PERIOD_SEC) + (w.index * 0.23)) % 1;
      const p = pointAlong(w.pts, w.cum, phase);
      w.orbEl.setAttribute('cx', fmt(p.x));
      w.orbEl.setAttribute('cy', fmt(p.y));
    }
    if (activeCount > 0) {
      animRafId = window.requestAnimationFrame(tickLights);
    } else {
      animRafId = 0;
    }
  }

  function startAnimLoopIfNeeded() {
    if (!animRafId && renderedWires.some((w) => w.moving)) {
      animRafId = window.requestAnimationFrame(tickLights);
    }
  }

  /* ---- Wire & Node highlight sync ---- */

  function syncHighlights(selectedNodeId, graphCanvasEl) {
    const focusNodeId = hoveredNodeId || selectedNodeId || '';
    const hasHoverOrSelect = Boolean(focusNodeId || hoveredEdgeIdx >= 0);
    const neighborIds = new Set();

    for (let i = 0; i < renderedWires.length; i += 1) {
      const w = renderedWires[i];
      const byEdge = hoveredEdgeIdx === w.index;
      const byHoverNode = Boolean(hoveredNodeId && (w.callerId === hoveredNodeId || w.calleeId === hoveredNodeId));
      const bySelectedNode = Boolean(selectedNodeId && (w.callerId === selectedNodeId || w.calleeId === selectedNodeId));
      const lit = byEdge || byHoverNode || bySelectedNode;
      const moving = byEdge || byHoverNode || bySelectedNode;
      w.lit = lit;
      w.moving = moving;
      w.groupEl.classList.toggle('is-lit', lit);
      w.groupEl.classList.toggle('is-moving', moving);
      w.groupEl.classList.toggle('is-dimmed', hasHoverOrSelect && !lit);
      if (lit) {
        neighborIds.add(w.callerId);
        neighborIds.add(w.calleeId);
      }
    }

    if (graphCanvasEl) {
      graphCanvasEl.querySelectorAll('.node').forEach((card) => {
        const id = card.dataset.nodeId || '';
        const isSel = id === selectedNodeId;
        const isHov = id === hoveredNodeId;
        const isNeighbor = neighborIds.has(id) && !isSel && !isHov;
        card.classList.toggle('selected', isSel);
        card.classList.toggle('is-neighbor', isNeighbor);
      });
    }

    if (renderedWires.some((w) => w.moving)) {
      startAnimLoopIfNeeded();
    } else {
      stopAnimLoop();
    }
  }

  function setHoveredNode(nodeId, selectedNodeId, graphCanvasEl) {
    hoveredNodeId = nodeId || '';
    syncHighlights(selectedNodeId, graphCanvasEl);
  }

  function setHoveredEdge(edgeIndex, selectedNodeId, graphCanvasEl) {
    hoveredEdgeIdx = typeof edgeIndex === 'number' ? edgeIndex : -1;
    syncHighlights(selectedNodeId, graphCanvasEl);
  }

  /* ---- Render Atlas Flows edges ---- */

  async function renderFlowEdges(opts) {
    const {
      svgEl,
      view,
      scope,
      functionById,
      nodeKindFor,
      selectedNodeId,
      graphCanvasEl,
      showTooltipText,
      hideTooltip,
      onPickNode,
      isCurrentToken,
      nextFrame
    } = opts;

    stopAnimLoop();
    const wires = [];
    const staging = document.createElementNS(SVG_NS, 'svg');
    ensureSvgDefs(staging);

    let fragment = document.createDocumentFragment();
    for (let i = 0; i < view.edges.length; i += 1) {
      if (!isCurrentToken()) return;
      const edge = view.edges[i];
      if (scope && (edge.owner ? !scope.has(edge.owner) : !scope.has(edge.callerId) || !scope.has(edge.calleeId))) continue;
      const from = view.positions.get(edge.callerId);
      const to = view.positions.get(edge.calleeId);
      if (!from || !to) continue;

      const caller = functionById.get(edge.callerId);
      const callee = functionById.get(edge.calleeId);
      const meta = nodeMeta(caller?.role, nodeKindFor ? nodeKindFor(edge.callerId) : '');
      const tone = edge.synthetic ? 'var(--amber)' : meta.tone;

      const pts = wireCurve(from, to);
      const cum = buildArcLengths(pts);
      const taperD = taperPolygonPath(pts, FLARED_WIDTHS);
      const lineD = polylinePath(pts);
      const startEndD = polylinePath(pts, 0, Math.min(6, pts.length - 1));
      const finishEndD = polylinePath(pts, Math.max(0, pts.length - 7), pts.length - 1);

      const g = document.createElementNS(SVG_NS, 'g');
      g.setAttribute('class', `flow-wire${edge.synthetic ? ' is-synthetic' : ''}`);
      g.style.setProperty('--wire-tone', tone);
      g.dataset.callerId = edge.callerId;
      g.dataset.calleeId = edge.calleeId;
      g.dataset.edgeIndex = String(i);

      const halo = document.createElementNS(SVG_NS, 'path');
      halo.setAttribute('class', 'flow-wire-halo');
      halo.setAttribute('d', lineD);
      g.appendChild(halo);

      const body = document.createElementNS(SVG_NS, 'path');
      body.setAttribute('class', 'flow-wire-body');
      body.setAttribute('d', taperD);
      g.appendChild(body);

      const endA = document.createElementNS(SVG_NS, 'path');
      endA.setAttribute('class', 'flow-wire-end');
      endA.setAttribute('d', startEndD);
      g.appendChild(endA);

      const endB = document.createElementNS(SVG_NS, 'path');
      endB.setAttribute('class', 'flow-wire-end');
      endB.setAttribute('d', finishEndD);
      g.appendChild(endB);

      const orb = document.createElementNS(SVG_NS, 'circle');
      orb.setAttribute('class', 'flow-wire-orb');
      orb.setAttribute('r', '3.3');
      const mid = pointAlong(pts, cum, 0.5);
      orb.setAttribute('cx', fmt(mid.x));
      orb.setAttribute('cy', fmt(mid.y));
      g.appendChild(orb);

      const pillText = edge.synthetic
        ? 'init'
        : (edge.count && edge.count > 1 ? `${edge.count}×` : (edge.label || ''));
      if (pillText) {
        const pillW = Math.max(34, pillText.length * 6.8 + 16);
        const pillH = 20;
        const pillGroup = document.createElementNS(SVG_NS, 'g');
        pillGroup.setAttribute('class', 'flow-wire-pill');
        pillGroup.setAttribute('transform', `translate(${fmt(mid.x)}, ${fmt(mid.y)})`);

        const rect = document.createElementNS(SVG_NS, 'rect');
        rect.setAttribute('x', fmt(-pillW / 2));
        rect.setAttribute('y', fmt(-pillH / 2));
        rect.setAttribute('width', fmt(pillW));
        rect.setAttribute('height', fmt(pillH));
        rect.setAttribute('rx', '10');
        pillGroup.appendChild(rect);

        const text = document.createElementNS(SVG_NS, 'text');
        text.setAttribute('text-anchor', 'middle');
        text.setAttribute('dominant-baseline', 'central');
        text.textContent = pillText;
        pillGroup.appendChild(text);
        g.appendChild(pillGroup);
      }

      const hit = document.createElementNS(SVG_NS, 'path');
      hit.setAttribute('class', 'flow-wire-hit');
      hit.setAttribute('d', lineD);
      const tipText = [
        `${caller ? caller.name : edge.callerId} → ${callee ? callee.name : edge.calleeId}`,
        edge.owner ? edge.kind : edge.synthetic ? 'initializer dependency' : (edge.count > 1 ? `${edge.count} calls` : 'direct call'),
        caller?.modulePath && callee?.modulePath && caller.modulePath !== callee.modulePath
          ? `${caller.modulePath} → ${callee.modulePath}`
          : ''
      ].filter(Boolean).join('\n');

      hit.addEventListener('mouseenter', (ev) => {
        setHoveredEdge(i, selectedNodeId(), graphCanvasEl);
        if (showTooltipText) showTooltipText(tipText, ev.clientX, ev.clientY);
      });
      hit.addEventListener('mousemove', (ev) => {
        if (showTooltipText) showTooltipText(tipText, ev.clientX, ev.clientY);
      });
      hit.addEventListener('mouseleave', () => {
        setHoveredEdge(-1, selectedNodeId(), graphCanvasEl);
        if (hideTooltip) hideTooltip();
      });
      hit.addEventListener('click', (ev) => {
        ev.stopPropagation();
        if (edge.modulePath) activateFolder(edge.modulePath);
        else if (onPickNode) onPickNode(edge.owner || edge.calleeId);
      });
      g.appendChild(hit);

      wires.push({
        index: i,
        callerId: edge.callerId,
        calleeId: edge.calleeId,
        pts,
        cum,
        groupEl: g,
        orbEl: orb,
        lit: false,
        moving: false
      });

      fragment.appendChild(g);
      if ((i + 1) % 90 === 0) {
        staging.appendChild(fragment);
        fragment = document.createDocumentFragment();
        await nextFrame();
      }
    }
    if (!isCurrentToken()) return;
    staging.appendChild(fragment);
    svgEl.replaceChildren(...staging.childNodes);
    renderedWires = wires;
    syncHighlights(selectedNodeId(), graphCanvasEl);
  }

  /* ---- Atlas Dark / Light Theme ---- */

  function applyTheme(theme) {
    const mode = theme === 'light' ? 'light' : 'dark';
    document.documentElement.dataset.theme = mode;
    const btn = document.getElementById('theme-toggle-btn');
    if (btn) {
      btn.setAttribute('aria-pressed', mode === 'light' ? 'true' : 'false');
      btn.title = mode === 'light' ? 'Switch to dark theme' : 'Switch to light theme';
      const label = btn.querySelector('.theme-toggle-label');
      if (label) label.textContent = mode === 'light' ? 'Light' : 'Dark';
    }
    try {
      window.localStorage.setItem(THEME_STORAGE_KEY, mode);
    } catch {
      // Ignore storage failures in restricted webviews.
    }
  }

  function initTheme() {
    let saved = 'dark';
    try {
      saved = window.localStorage.getItem(THEME_STORAGE_KEY) || 'dark';
    } catch {
      saved = 'dark';
    }
    applyTheme(saved);
    const btn = document.getElementById('theme-toggle-btn');
    if (btn) {
      btn.addEventListener('click', () => {
        const next = document.documentElement.dataset.theme === 'light' ? 'dark' : 'light';
        applyTheme(next);
      });
    }
  }

  return {
    glyphSvg,
    initTheme,
    moduleTone,
    nodeMeta,
    portSvg,
    renderFlowEdges,
    seriesTone,
    setHoveredEdge,
    setHoveredNode,
    socketTone,
    syncHighlights
  };
})();
