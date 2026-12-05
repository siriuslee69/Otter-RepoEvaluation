  const layerUi = {
    panel: document.getElementById('layer-panel'),
    toggle: document.getElementById('layer-panel-toggle'),
    tree: document.getElementById('layer-tree'),
    dropzone: document.getElementById('layer-dropzone'),
    addSelectedBtn: document.getElementById('layer-add-selected-btn'),
    addGroupBtn: document.getElementById('layer-add-group-btn'),
    infoBtn: document.getElementById('layer-info-btn'),
    runBtn: document.getElementById('layer-run-btn'),
    notesBtn: document.getElementById('layer-notes-btn'),
    resizeHandle: document.getElementById('layer-resize-handle'),
    selectionFloat: document.getElementById('selection-float'),
    selectionFloatMeta: document.getElementById('selection-float-meta'),
    selectionFloatAddRefBtn: document.getElementById('selection-float-add-ref-btn'),
    selectionFloatNoteBtn: document.getElementById('selection-float-note-btn'),
    selectionFloatRunBtn: document.getElementById('selection-float-run-btn'),
    runFloat: document.getElementById('run-float'),
    runFloatOutput: document.getElementById('run-float-output'),
    notesFloat: document.getElementById('notes-float'),
    notesFloatList: document.getElementById('notes-float-list'),
    notesFloatSendBtn: document.getElementById('notes-float-send-btn'),
    notesFloatClearBtn: document.getElementById('notes-float-clear-btn'),
    annotationEditor: document.getElementById('annotation-editor'),
    annotationEditorTitle: document.getElementById('annotation-editor-title'),
    annotationEditorInput: document.getElementById('annotation-editor-input'),
    annotationEditorSaveBtn: document.getElementById('annotation-editor-save-btn'),
    annotationEditorCancelBtn: document.getElementById('annotation-editor-cancel-btn'),
    annotationPreview: document.getElementById('annotation-preview')
  };

  state.tabPathIds = state.tabPathIds || [];
  state.activeScopeIds = null;
  state.layerItems = state.layerItems || [];
  state.layerSeq = state.layerSeq || 0;
  state.layerSelectedItemId = state.layerSelectedItemId || '';
  state.layerPanelOpen = !!state.layerPanelOpen;
  state.layerPanelWidth = state.layerPanelWidth || 296;
  state.layerPanelHeight = state.layerPanelHeight || 420;
  state.layerAnnotationTarget = null;
  state.annotationPreviewLock = false;
  state.floatingPanels = state.floatingPanels || { selection: false, run: false, notes: false };
  state.nestedCallCache = new Map();
  state.nodeDrillStacks = state.nodeDrillStacks || new Map();
  state.slotMetaByNodeId = new Map();
  state.activeDrillIds = new Set();

  function nextLayerId(prefix = 'layer') {
    state.layerSeq += 1;
    return `${prefix}-${state.layerSeq}`;
  }

  function descendantIdsFrom(nodeId) {
    const seen = new Set();
    const queue = [nodeId];
    while (queue.length) {
      const currentId = queue.shift();
      if (seen.has(currentId)) continue;
      seen.add(currentId);
      directCalleeIds(currentId).forEach((childId) => queue.push(childId));
    }
    return seen;
  }

  function pathWithin(startId, targetId) {
    if (startId === targetId) return [startId];
    const queue = [{ id: startId, path: [startId] }];
    const seen = new Set([startId]);
    while (queue.length) {
      const item = queue.shift();
      const children = directCalleeIds(item.id);
      for (let i = 0; i < children.length; i += 1) {
        const childId = children[i];
        if (seen.has(childId)) continue;
        const nextPath = [...item.path, childId];
        if (childId === targetId) return nextPath;
        seen.add(childId);
        queue.push({ id: childId, path: nextPath });
      }
    }
    return null;
  }

  function nestedCallCount(nodeId) {
    if (state.nestedCallCache.has(nodeId)) return state.nestedCallCache.get(nodeId);
    const ids = descendantIdsFrom(nodeId);
    ids.delete(nodeId);
    directCalleeIds(nodeId).forEach((childId) => ids.delete(childId));
    const count = ids.size;
    state.nestedCallCache.set(nodeId, count);
    return count;
  }

  function nodeDisplaySize(node) {
    const inputs = inputSockets(node).length;
    const outputs = outputSockets(node).length;
    const rows = Math.max(inputs, outputs, 1);
    const direct = directCalleeIds(node.id).length;
    const nested = nestedCallCount(node.id);
    const callWeight = direct * 10 + nested * 5;
    return {
      width: NODE_WIDTH + 90 + Math.min(128, callWeight),
      height: 84 + rows * 12 + Math.min(96, direct * 8 + nested * 5),
      direct,
      nested
    };
  }

  function nodeHeight(node) {
    return nodeDisplaySize(node).height;
  }

  const ioCalls = [
    ['input', 'File', /^(readfile|readlines)$/],
    ['output', 'File', /^(writefile|appendfile)$/],
    ['input', 'Stream', /^(readline|readall|readbuffer|readdata)$/],
    ['output', 'Stream', /^(write|writeline|writebuffer|writedata)$/],
    ['input', 'Socket', /^(recv|recvfrom|recvline)$/],
    ['output', 'Socket', /^(send|sendto)$/],
    ['input', 'RAM', /^(copymem|movemem)$/],
    ['output', 'RAM', /^(copymem|movemem|zeromem)$/],
    ['input', 'Shared memory mapping', /^(mmap|mapviewoffile|shmat)$/],
    ['input', 'Command line', /^(paramstr|commandlineparams)$/],
    ['input', 'Environment', /^getenv$/],
    ['output', 'Console', /^echo$/]
  ];

  const sanitizerWordRe = /\b(saniti[sz]e|validate|clean|escape|scrub|decrypt|normali[sz]e)/i;
  const sanitizerRoleRe = /\brole\s*:\s*saniti[sz]er\b/i;

  function isSanitizerNode(fn) {
    if (!fn) return false;
    if (fn.role === 'sanitizer' || fn.declaredRole === 'sanitizer') return true;
    if (sanitizerRoleRe.test(fn.signature || '') || sanitizerRoleRe.test(fn.roleReason || '')) return true;
    if (Array.isArray(fn.pragmaTags) && fn.pragmaTags.some((t) => /saniti[sz]er/i.test(t))) return true;
    return sanitizerWordRe.test(fn.name || '');
  }

  function findRelayedSanitizers(sourceFnIds, subtreeIds) {
    const sanitizers = new Map();
    const visited = new Set();
    const queue = [...sourceFnIds];
    while (queue.length) {
      const id = queue.shift();
      if (visited.has(id)) continue;
      visited.add(id);
      const fn = state.functionById.get(id);
      if (fn && isSanitizerNode(fn)) {
        sanitizers.set(fn.id, fn);
      }
      for (const calleeId of (state.outboundById.get(id) || [])) {
        if (!visited.has(calleeId)) queue.push(calleeId);
      }
      for (const callerId of (state.inboundById.get(id) || [])) {
        if (subtreeIds.has(callerId) && !visited.has(callerId)) queue.push(callerId);
      }
    }
    return [...sanitizers.values()].sort(compareNodes);
  }

  function addFlowTerminals(nodes, edges) {
    const terminals = [];
    for (const node of nodes) {
      const subtreeIds = descendantIdsFrom(node.id);
      const counts = { input: new Map(), output: new Map() };
      const sourceFns = { input: new Set(), output: new Set() };
      const totalSites = { input: 0, output: 0 };
      const bump = (direction, label, fnId) => {
        counts[direction].set(label, (counts[direction].get(label) || 0) + 1);
        totalSites[direction] += 1;
        sourceFns[direction].add(fnId);
      };
      for (const fnId of subtreeIds) {
        const fn = state.functionById.get(fnId);
        if (!fn) continue;
        for (const call of fn.calls || []) {
          const name = call.split('.').pop().replaceAll('_', '').toLowerCase();
          for (const [direction, source, pattern] of ioCalls) {
            if (pattern.test(name)) bump(direction, source + ' · ' + call, fnId);
          }
        }
        if (fn.handlesUserInput && fnId !== node.id) {
          bump('input', 'Caller arguments', fnId);
        }
      }
      if (inputSockets(node).length) {
        bump('input', 'Caller arguments', node.id);
      }
      if (node.returnType && node.returnType !== 'void') {
        bump('output', 'Return to caller', node.id);
      }
      for (const direction of ['input', 'output']) {
        const entries = [...counts[direction].entries()];
        if (!entries.length) continue;
        const sanitizers = findRelayedSanitizers(sourceFns[direction], subtreeIds);
        const items = entries.map(([label, count]) => ({ label, count }));
        const id = 'io:' + direction + ':' + node.id;
        terminals.push({
          id,
          direction,
          ownerId: node.id,
          ownerName: node.name,
          totalCount: totalSites[direction],
          items,
          sanitizers,
          name: items.map((it) => it.count > 1 ? `${it.label} (${it.count})` : it.label).join('\n')
        });
        const input = direction === 'input';
        edges.push({ callerId: input ? id : node.id, calleeId: input ? node.id : id,
          kind: direction, owner: node.id, label: direction });
      }
    }
    nodes.push(...terminals);
  }

  function terminalTooltipMarkup(node) {
    const title = `<strong>${escapeHtml(node.direction.toUpperCase())} · ${node.totalCount} in ${escapeHtml(node.ownerName || '')}</strong>`;
    const itemLines = (node.items || [])
      .map((it) => `<p>${escapeHtml(it.label)}${it.count > 1 ? ` ×${it.count}` : ''}</p>`)
      .join('');
    const sanitizers = node.sanitizers || [];
    const sanitizerHeader = `<p><strong>Relays to sanitizers (${sanitizers.length}):</strong></p>`;
    const sanitizerLines = sanitizers.length
      ? sanitizers.map((s) => `<p>• ${escapeHtml(s.name)} (${escapeHtml(s.modulePath)}:${s.lineStart})</p>`).join('')
      : '<p>None detected</p>';
    return title + itemLines + sanitizerHeader + sanitizerLines;
  }

  function socketArrowSvg(arrow) {
    const paths = {
      'down': '<path d="M6 1.5v8.5M3 7.2 6 10.2 9 7.2"/>',
      'up-right': '<path d="M2.5 9.5 9.5 2.5M4.5 2.5h5v5"/>',
      'down-right': '<path d="M2.5 2.5 9.5 9.5M4.5 9.5h5v-5"/>'
    };
    return `<svg class="socket-arrow" viewBox="0 0 12 12" width="12" height="12" aria-hidden="true">${paths[arrow] || paths.down}</svg>`;
  }

  function classifyNodeSockets(node, callerNode) {
    const relayedInputs = inputSockets(node).map((s) => ({
      name: s.name || 'param',
      typeName: s.typeName || 'any',
      sampleExpr: s.sampleExpr || '',
      kind: 'relayed',
      arrow: 'down',
      color: 'var(--blue-line)',
      desc: callerNode ? `Relayed from caller ${callerNode.name}` : 'Relayed from caller'
    }));

    const fetchedInputs = [];
    const seenFetched = new Set();
    const directCalleeByName = new Map();
    for (const cid of directCalleeIds(node.id)) {
      const c = state.functionById.get(cid);
      if (c) directCalleeByName.set(c.name, c);
    }
    for (const raw of node.bodyLines || []) {
      const line = raw.replace(/#.*$/, '');
      const assignMatch = line.match(/^\s*(?:(?:let|var|const)\s+)?([A-Za-z_]\w*)\s*(?::[^=]+)?=\s*(?:[A-Za-z_]\w*\.)?([A-Za-z_]\w*)\s*(?:\[[^\]]*\])?\s*\(/);
      if (!assignMatch) continue;
      const [, varName, callName] = assignMatch;
      if (varName === 'result') continue;
      const callee = directCalleeByName.get(callName);
      const isIoIn = ioCalls.some(([dir, , pat]) => dir === 'input' && pat.test(callName.replaceAll('_', '').toLowerCase()));
      if (!callee && !isIoIn) continue;
      if (callee && (!callee.returnType || callee.returnType === 'void')) continue;
      const key = `${varName}:${callName}`;
      if (seenFetched.has(key)) continue;
      seenFetched.add(key);
      fetchedInputs.push({
        name: varName,
        typeName: callee?.returnType || callName + '()',
        kind: 'fetched',
        arrow: 'up-right',
        color: 'var(--red)',
        desc: `Obtained from called function ${callName}()`
      });
    }
    for (const callee of directCalleeByName.values()) {
      if (!callee.returnType || callee.returnType === 'void') continue;
      if (fetchedInputs.some((f) => f.desc.includes(callee.name + '()'))) continue;
      fetchedInputs.push({
        name: callee.name + '()',
        typeName: callee.returnType,
        kind: 'fetched',
        arrow: 'up-right',
        color: 'var(--red)',
        desc: `Return value from called function ${callee.name}()`
      });
    }

    const directOutputs = [];
    const intermediateOutputs = [];
    const baseOutputs = outputSockets(node);
    const callerLines = callerNode?.bodyLines || [];
    let contributesDirect = !callerNode;
    let getsReprocessed = false;
    if (callerNode && callerLines.length) {
      const callRe = new RegExp(`\\b${node.name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\s*(?:\\[[^\\]]*\\]\\s*)?\\(`);
      for (const raw of callerLines) {
        const line = raw.replace(/#.*$/, '');
        if (!callRe.test(line)) continue;
        if (/\b(?:result\s*(?:=|\.add\b)|return\b)/.test(line)) {
          contributesDirect = true;
        } else if (/^\s*(?:(?:let|var|const)\s+)?[A-Za-z_]\w*\s*(?::[^=]+)?=/.test(line) || /\([^)]*\b/.test(line.replace(callRe, ''))) {
          getsReprocessed = true;
        }
      }
      if (!contributesDirect && !getsReprocessed) getsReprocessed = true;
    }

    for (const s of baseOutputs) {
      if (contributesDirect) {
        directOutputs.push({
          name: s.name || 'result',
          typeName: s.typeName || 'void',
          kind: 'direct-output',
          arrow: 'down',
          color: 'var(--green)',
          desc: callerNode ? `Directly contributes to ${callerNode.name}'s final result` : 'Directly contributes to final result'
        });
      }
      if (getsReprocessed) {
        intermediateOutputs.push({
          name: s.name || 'result',
          typeName: s.typeName || 'void',
          kind: 'intermediate-output',
          arrow: 'down-right',
          color: 'var(--orange)',
          desc: callerNode ? `Intermediate value re-processed by ${callerNode.name}` : 'Intermediate value (re-processed)'
        });
      }
    }

    // Mutated var parameters passed onward or returned
    for (const s of inputSockets(node)) {
      if (s.direction !== 'var_input') continue;
      intermediateOutputs.push({
        name: s.name,
        typeName: s.typeName || 'var',
        kind: 'intermediate-output',
        arrow: 'down-right',
        color: 'var(--orange)',
        desc: 'Mutated var parameter (re-processed)'
      });
    }

    return { relayedInputs, fetchedInputs, directOutputs, intermediateOutputs };
  }

  function arrowSocketRowHtml(socket, isOutput = false) {
    const tooltip = [
      `${socket.name}: ${socket.typeName || 'void'}`,
      socket.desc || '',
      socket.sampleExpr ? `sample: ${socket.sampleExpr}` : ''
    ].filter(Boolean).join('\n');
    return `
      <div class="socket-row${isOutput ? ' outputs' : ''} socket-kind-${socket.kind}" style="--socket-color: ${socket.color}" data-tooltip="${escapeHtml(tooltip)}">
        <span class="socket-arrow-wrap" aria-hidden="true">${socketArrowSvg(socket.arrow)}</span>
        <span class="socket-type">${escapeHtml(socket.name)}: ${escapeHtml(socket.typeName || 'void')}</span>
      </div>
    `;
  }

  function groupedSocketColumnHtml(groups, isOutput = false) {
    const nonEmpty = groups.filter((g) => g.items.length > 0);
    if (!nonEmpty.length) return '';
    return nonEmpty.map((g) => `
      <div class="socket-group socket-group-${g.name}">
        ${g.items.map((s) => arrowSocketRowHtml(s, isOutput)).join('')}
      </div>
    `).join('');
  }

  function extendedNodeEstimate(node, callerNode) {
    const childIds = directCalleeIds(node.id);
    const rows = orderedCallRows(node, childIds);
    const classified = classifyNodeSockets(node, callerNode);
    const inCount = classified.relayedInputs.length + classified.fetchedInputs.length +
      (classified.relayedInputs.length && classified.fetchedInputs.length ? 1 : 0);
    const outCount = classified.directOutputs.length + classified.intermediateOutputs.length +
      (classified.directOutputs.length && classified.intermediateOutputs.length ? 1 : 0);
    const socketRows = Math.max(inCount, outCount, 1);
    const longestCall = rows.reduce((max, r) => {
      const label = r.condition ? ('Condition · ' + r.condition) : (state.functionById.get(r.id)?.name || '');
      return Math.max(max, label.length + (r.depth || 0) * 2);
    }, 0);
    const base = nodeDisplaySize(node);
    const listHeight = rows.length ? Math.min(380, rows.length * 32 + 16) : 0;
    const width = Math.max(base.width, Math.min(480, Math.max(320, longestCall * 7.5 + 64)));
    const height = Math.max(base.height, 84 + socketRows * 20) + listHeight;
    return { width, height, listHeight };
  }

  async function computeLayout(nodes, token, edges) {
    const pending = new Map(nodes.map(node => [node.id, 0]));
    const children = new Map(nodes.map(node => [node.id, []]));
    for (const edge of edges) {
      if (edge.owner) continue;
      if (!children.has(edge.callerId) || !pending.has(edge.calleeId)) continue;
      children.get(edge.callerId).push(edge.calleeId);
      pending.set(edge.calleeId, pending.get(edge.calleeId) + 1);
    }
    const queue = nodes.filter(node => !pending.get(node.id)).map(node => node.id);
    const remaining = new Set(pending.keys());
    const ranks = new Map();
    let index = 0;
    while (remaining.size) {
      // A recursive component can have no zero-indegree member.
      if (index === queue.length) queue.push(remaining.values().next().value);
      const id = queue[index++];
      if (!remaining.delete(id)) continue;
      for (const child of children.get(id)) {
        if (!remaining.has(child)) continue;
        ranks.set(child, Math.max(ranks.get(child) || 0, (ranks.get(id) || 0) + 1));
        pending.set(child, pending.get(child) - 1);
        if (!pending.get(child)) queue.push(child);
      }
      if (index % 350 === 0) {
        await nextFrame();
        if (token !== state.renderToken) return null;
      }
    }
    const last = Array.from(ranks.values()).reduce((a, b) => Math.max(a, b), 0) + 2;
    const columns = new Map();
    for (const node of nodes) {
      const rank = node.direction === 'input' ? 0 : node.direction === 'output' ? last : 1 + (ranks.get(node.id) || 0);
      if (!columns.has(rank)) columns.set(rank, []);
      columns.get(rank).push(node);
    }
    const positions = new Map();
    let x = 80;
    for (const rank of [...columns.keys()].sort((a, b) => a - b)) {
      let y = 80;
      let width = 0;
      for (const node of columns.get(rank)) {
        const isExtended = !node.direction && node.id === state.selectedNodeId && state.callListId === node.id;
        const manual = state.manualSizes.get(node.id);
        let size;
        if (node.direction) {
          size = { width: 250, height: 52 + node.name.split('\n').length * 24 };
        } else if (manual && (!isExtended || manual.extended)) {
          size = { width: manual.width, height: manual.height };
        } else if (isExtended) {
          const slot = state.slotMetaByNodeId.get(node.id);
          const callerId = slot && slot.stack.length > 1 ? slot.stack[slot.stack.length - 2] : null;
          const est = extendedNodeEstimate(node, callerId ? state.functionById.get(callerId) : null);
          size = { width: Math.max(manual?.width || 0, est.width), height: est.height };
        } else {
          size = nodeDisplaySize(node);
        }
        positions.set(node.id, { x, y, width: size.width, height: size.height });
        y += size.height + 28;
        width = Math.max(width, size.width);
      }
      x += width + 100;
    }
    return positions;
  }

  function activePathText() {
    if (state.tabPathIds.length) {
      const names = state.tabPathIds
        .map((id) => state.functionById.get(id)?.name)
        .filter(Boolean);
      if (names.length) return `active: ${names.join('/')}/`;
    }
    const node = selectedNode();
    return node ? `active: ${node.name}` : 'active: none';
  }

  function renderBreadcrumbs() {
    if (!els.breadcrumbs) return;
    els.breadcrumbs.textContent = activePathText();
  }

  function updateActiveScope() {
    state.activeScopeIds = null;
    if (!state.tabPathIds.length) return;
    const rootId = state.tabPathIds[state.tabPathIds.length - 1];
    state.activeScopeIds = descendantIdsFrom(rootId);
  }

  function createLayerNodeRef(nodeId) {
    return {
      id: nextLayerId('node'),
      kind: 'node',
      nodeId,
      annotation: ''
    };
  }

  function createLayerGroup(name = 'Group') {
    return {
      id: nextLayerId('group'),
      kind: 'group',
      name,
      annotation: '',
      items: []
    };
  }

  function findLayerItem(items, itemId, parent = null, parentList = state.layerItems) {
    for (let i = 0; i < items.length; i += 1) {
      const item = items[i];
      if (item.id === itemId) return { item, index: i, parent, parentList };
      if (item.kind === 'group') {
        const nested = findLayerItem(item.items || [], itemId, item, item.items);
        if (nested) return nested;
      }
    }
    return null;
  }

  function moveLayerItem(itemId, targetGroupId = '') {
    const located = findLayerItem(state.layerItems, itemId);
    if (!located) return;
    located.parentList.splice(located.index, 1);
    if (!targetGroupId) {
      state.layerItems.push(located.item);
      return;
    }
    const target = findLayerItem(state.layerItems, targetGroupId);
    if (!target || target.item.kind !== 'group') {
      state.layerItems.push(located.item);
      return;
    }
    target.item.items.push(located.item);
  }

  function pushLayerNode(nodeId, targetGroupId = '') {
    const entry = createLayerNodeRef(nodeId);
    if (!targetGroupId) {
      state.layerItems.push(entry);
      return;
    }
    const target = findLayerItem(state.layerItems, targetGroupId);
    if (!target || target.item.kind !== 'group') {
      state.layerItems.push(entry);
      return;
    }
    target.item.items.push(entry);
  }

  function showAnnotationPreview(text) {
    if (!layerUi.annotationPreview || !text) return;
    layerUi.annotationPreview.textContent = text;
    layerUi.annotationPreview.classList.remove('hidden');
  }

  function hideAnnotationPreview() {
    if (!layerUi.annotationPreview || state.annotationPreviewLock) return;
    layerUi.annotationPreview.classList.add('hidden');
  }

  function openAnnotationEditor(target) {
    state.layerAnnotationTarget = target;
    if (!layerUi.annotationEditor || !layerUi.annotationEditorInput) return;
    let text = '';
    let title = 'Annotation';
    if (target.kind === 'selected-node') {
      const existing = state.notes.find((note) => note.functionId === target.nodeId);
      text = existing?.note || '';
      title = `Annotation: ${state.functionById.get(target.nodeId)?.name || 'node'}`;
    } else {
      const located = findLayerItem(state.layerItems, target.itemId);
      text = located?.item?.annotation || '';
      title = located?.item?.kind === 'group'
        ? `Group: ${located.item.name || 'group'}`
        : `Reference: ${state.functionById.get(located?.item?.nodeId)?.name || 'node'}`;
    }
    layerUi.annotationEditorTitle.textContent = title;
    layerUi.annotationEditorInput.value = text;
    layerUi.annotationEditor.classList.remove('hidden');
    layerUi.annotationEditorInput.focus();
  }

  function saveAnnotationEditor() {
    if (!state.layerAnnotationTarget || !layerUi.annotationEditorInput) return;
    const text = layerUi.annotationEditorInput.value.trim();
    const target = state.layerAnnotationTarget;
    if (target.kind === 'selected-node') {
      const node = state.functionById.get(target.nodeId);
      if (!node) return;
      const existing = state.notes.find((note) => note.functionId === target.nodeId);
      if (existing) {
        existing.note = text;
      } else if (text) {
        state.notes.push({
          functionId: node.id,
          name: node.name,
          sourcePath: node.sourcePath,
          lineStart: node.lineStart,
          note: text
        });
      }
      if (existing && !text) {
        state.notes = state.notes.filter((note) => note.functionId !== target.nodeId);
      }
      renderNotes();
    } else {
      const located = findLayerItem(state.layerItems, target.itemId);
      if (located?.item) {
        located.item.annotation = text;
        renderLayerPanel();
      }
    }
    layerUi.annotationEditor.classList.add('hidden');
    state.layerAnnotationTarget = null;
  }

  function syncFloatingPanels() {
    if (layerUi.selectionFloat) layerUi.selectionFloat.classList.toggle('hidden', !state.floatingPanels.selection);
    if (layerUi.runFloat) layerUi.runFloat.classList.toggle('hidden', !state.floatingPanels.run);
    if (layerUi.notesFloat) layerUi.notesFloat.classList.toggle('hidden', !state.floatingPanels.notes);
  }

  function toggleFloatingPanel(key) {
    state.floatingPanels[key] = !state.floatingPanels[key];
    syncFloatingPanels();
  }

  function applyLayerPanelState() {
    if (!layerUi.panel) return;
    layerUi.panel.classList.toggle('is-open', !!state.layerPanelOpen);
    layerUi.panel.style.setProperty('--layer-panel-width', `${state.layerPanelWidth}px`);
    layerUi.panel.style.setProperty('--layer-panel-height', `${state.layerPanelHeight}px`);
  }

  function renderLayerEntries(items, target) {
    items.forEach((item) => {
      if (item.kind === 'group') {
        const wrap = document.createElement('div');
        wrap.className = `layer-group${state.layerSelectedItemId === item.id ? ' is-selected' : ''}`;
        wrap.innerHTML = `
          <div class="layer-group-header">
            <input type="text" value="${escapeHtml(item.name || 'Group')}" aria-label="Group name">
            <div class="layer-entry-actions">
              <button class="action tiny" type="button" data-layer-note="${item.id}">Note</button>
              <button class="action tiny" type="button" data-layer-remove="${item.id}">x</button>
            </div>
          </div>
          <div class="layer-group-body" data-layer-group="${item.id}"></div>
        `;
        const input = wrap.querySelector('input');
        input.addEventListener('input', () => {
          item.name = input.value;
        });
        input.addEventListener('focus', () => {
          state.layerSelectedItemId = item.id;
        });
        const noteBtn = wrap.querySelector(`[data-layer-note="${item.id}"]`);
        const removeBtn = wrap.querySelector(`[data-layer-remove="${item.id}"]`);
        noteBtn.addEventListener('click', () => openAnnotationEditor({ kind: 'layer-item', itemId: item.id }));
        removeBtn.addEventListener('click', () => {
          const found = findLayerItem(state.layerItems, item.id);
          if (!found) return;
          found.parentList.splice(found.index, 1);
          renderLayerPanel();
        });
        if (item.annotation) {
          wrap.addEventListener('mouseenter', () => showAnnotationPreview(item.annotation));
          wrap.addEventListener('mouseleave', hideAnnotationPreview);
        }
        const body = wrap.querySelector('.layer-group-body');
        body.addEventListener('dragover', (event) => {
          event.preventDefault();
          body.classList.add('drag-over');
        });
        body.addEventListener('dragleave', () => body.classList.remove('drag-over'));
        body.addEventListener('drop', (event) => {
          event.preventDefault();
          body.classList.remove('drag-over');
          const raw = event.dataTransfer.getData('text/plain');
          if (!raw) return;
          try {
            const payload = JSON.parse(raw);
            if (payload.kind === 'canvas-node') pushLayerNode(payload.nodeId, item.id);
            if (payload.kind === 'layer-item') moveLayerItem(payload.itemId, item.id);
            renderLayerPanel();
          } catch {
            return;
          }
        });
        renderLayerEntries(item.items || [], body);
        target.appendChild(wrap);
        return;
      }

      const node = state.functionById.get(item.nodeId);
      if (!node) return;
      const row = document.createElement('div');
      row.className = `layer-entry${state.layerSelectedItemId === item.id ? ' is-selected' : ''}`;
      row.draggable = true;
      row.innerHTML = `
        <div class="layer-entry-row">
          <div class="layer-entry-meta">
            <div class="layer-entry-title">${escapeHtml(node.name)}</div>
            <div class="layer-entry-path">${escapeHtml(node.modulePath)}:${escapeHtml(node.lineStart)}</div>
            ${item.annotation ? '<span class="layer-note-badge">note</span>' : ''}
          </div>
          <div class="layer-entry-actions">
            <button class="action tiny" type="button" data-layer-note="${item.id}">Note</button>
            <button class="action tiny" type="button" data-layer-remove="${item.id}">x</button>
          </div>
        </div>
      `;
      row.addEventListener('dragstart', (event) => {
        event.dataTransfer.effectAllowed = 'move';
        event.dataTransfer.setData('text/plain', JSON.stringify({ kind: 'layer-item', itemId: item.id }));
      });
      row.addEventListener('click', (event) => {
        state.layerSelectedItemId = item.id;
        state.selectedNodeId = node.id;
        renderSelectedMeta();
        renderLayerPanel();
        if (event.ctrlKey) focusLayerNode(node.id);
      });
      row.addEventListener('dblclick', () => openAnnotationEditor({ kind: 'layer-item', itemId: item.id }));
      if (item.annotation) {
        row.addEventListener('mouseenter', () => showAnnotationPreview(item.annotation));
        row.addEventListener('mouseleave', hideAnnotationPreview);
      }
      const noteBtn = row.querySelector(`[data-layer-note="${item.id}"]`);
      const removeBtn = row.querySelector(`[data-layer-remove="${item.id}"]`);
      noteBtn.addEventListener('click', (event) => {
        event.stopPropagation();
        openAnnotationEditor({ kind: 'layer-item', itemId: item.id });
      });
      removeBtn.addEventListener('click', (event) => {
        event.stopPropagation();
        const found = findLayerItem(state.layerItems, item.id);
        if (!found) return;
        found.parentList.splice(found.index, 1);
        renderLayerPanel();
      });
      target.appendChild(row);
    });
  }

  function renderLayerPanel() {
    applyLayerPanelState();
    if (!layerUi.tree) return;
    layerUi.tree.innerHTML = '';
    if (!state.layerItems.length) {
      const empty = document.createElement('div');
      empty.className = 'layer-empty';
      empty.textContent = 'Drag nodes here or add the selected node as a reference.';
      layerUi.tree.appendChild(empty);
      return;
    }
    renderLayerEntries(state.layerItems, layerUi.tree);
  }

  function appendNotesList(target) {
    if (!target) return;
    target.innerHTML = '';
    if (!state.notes.length) {
      const empty = document.createElement('div');
      empty.className = 'layer-empty';
      empty.textContent = 'No queued notes.';
      target.appendChild(empty);
      return;
    }
    state.notes.forEach((note) => {
      const row = document.createElement('div');
      row.className = 'layer-entry';
      row.innerHTML = `
        <div class="layer-entry-row">
          <div class="layer-entry-meta">
            <div class="layer-entry-title">${escapeHtml(note.name)}</div>
            <div class="layer-entry-path">${escapeHtml(note.sourcePath)}:${escapeHtml(note.lineStart)}</div>
            <div class="queued-note-text">${escapeHtml(note.note)}</div>
          </div>
        </div>
      `;
      row.addEventListener('click', (event) => {
        if (event.ctrlKey) {
          focusLayerNode(note.functionId);
          return;
        }
        void revealNode(note.functionId);
      });
      target.appendChild(row);
    });
  }

  function renderNotes() {
    if (els.noteCount) els.noteCount.textContent = String(state.notes.length);
    if (els.queuedNotes) appendNotesList(els.queuedNotes);
    if (layerUi.notesFloatList) appendNotesList(layerUi.notesFloatList);
  }

  function renderRunOutput() {
    let text = 'No function run yet.';
    if (state.lastRun) {
      const lines = [];
      lines.push(`ok: ${state.lastRun.ok}`);
      if (state.lastRun.mode) lines.push(`mode: ${state.lastRun.mode}`);
      if (state.lastRun.resultText) lines.push(`result: ${state.lastRun.resultText}`);
      if ((state.lastRun.generatedArgs || []).length) {
        lines.push('', 'generated args:');
        state.lastRun.generatedArgs.forEach((arg) => lines.push(`  ${arg}`));
      }
      if ((state.lastRun.mutatedArgs || []).length) {
        lines.push('', 'mutated args:');
        state.lastRun.mutatedArgs.forEach((arg) => lines.push(`  ${arg}`));
      }
      if (state.lastRun.stdout) lines.push('', 'stdout:', state.lastRun.stdout);
      if (state.lastRun.error) lines.push('', 'error:', state.lastRun.error);
      text = lines.join('\n');
    }
    if (els.runOutput) els.runOutput.textContent = text;
    if (layerUi.runFloatOutput) layerUi.runFloatOutput.textContent = text;
  }

  function renderSelectedMeta() {
    const node = selectedNode();
    let text = 'Select a node to inspect its signature, comments, and notes.';
    if (els.selectedRole) els.selectedRole.textContent = 'none';
    if (node) {
      const direct = directCalleeIds(node.id).length;
      const nested = nestedCallCount(node.id);
      const lines = [
        `${node.name} :: ${node.modulePath}`,
        `lines ${node.lineStart}-${node.lineEnd}`,
        node.signature || '',
        '',
        `direct calls: ${direct}`,
        `nested calls: ${nested}`,
        `tags: ${(node.pragmaTags || []).join(', ') || 'none'}`,
        `user input: ${node.handlesUserInput ? node.userInputReason || 'yes' : 'no'}`
      ];
      if ((node.docCommentLines || []).length) {
        lines.push('', 'docs:');
        node.docCommentLines.forEach((line) => lines.push(`  ${line}`));
      }
      text = lines.join('\n');
      if (els.selectedRole) els.selectedRole.textContent = node.role || 'unknown';
    }
    if (els.selectedMeta) els.selectedMeta.textContent = text;
    if (layerUi.selectionFloatMeta) layerUi.selectionFloatMeta.textContent = text;
    renderBreadcrumbs();
    renderLayerPanel();
  }

  function openSelectedNodeAnnotation() {
    const node = selectedNode();
    if (!node) {
      logStatus('select a node first');
      return;
    }
    openAnnotationEditor({ kind: 'selected-node', nodeId: node.id });
  }

  function addSelectedNodeToLayer() {
    const node = selectedNode();
    if (!node) {
      logStatus('select a node first');
      return;
    }
    pushLayerNode(node.id);
    state.layerPanelOpen = true;
    renderLayerPanel();
    logStatus(`added ${node.name} to refs`);
  }

  function revealNode(nodeId) {
    indexFolders();
    const target = pathsById.get(nodeId);
    if (target && folderPicker.value && target.path !== folderPicker.value && !target.path.startsWith(folderPicker.value + '/')) {
      folderPicker.value = target.module;
      state.tabPathIds = [];
    }
    if (state.tabPathIds.length && !descendantIdsFrom(state.tabPathIds.at(-1)).has(nodeId)) state.tabPathIds = [];
    state.callListId = nodeId;
    const path = pathToNode(nodeId);
    if (path) path.slice(0, -1).forEach((id) => state.expandedNodes.add(id));
    state.selectedNodeId = nodeId;
    renderSelectedMeta();
    return renderGraph().then(() => scrollToNode(nodeId));
  }

  function focusLayerNode(nodeId) {
    const absolutePath = pathToNode(nodeId) || [nodeId];
    if (absolutePath.length) {
      absolutePath.slice(0, -1).forEach((id) => state.expandedNodes.add(id));
      const currentRootId = state.tabPathIds[state.tabPathIds.length - 1];
      const relativePath = currentRootId ? pathWithin(currentRootId, nodeId) : null;
      state.tabPathIds = relativePath ? [...state.tabPathIds, ...relativePath.slice(1)] : [...absolutePath];
    }
    state.selectedNodeId = nodeId;
    renderSelectedMeta();
    void renderGraph().then(() => scrollToNode(nodeId));
  }

  function enterSelectedGroup(nodeId = state.selectedNodeId) {
    const node = state.functionById.get(nodeId);
    if (!node) return false;
    const absolutePath = pathToNode(nodeId);
    if (absolutePath?.length) absolutePath.slice(0, -1).forEach((id) => state.expandedNodes.add(id));
    if (state.tabPathIds.length) {
      const currentRootId = state.tabPathIds[state.tabPathIds.length - 1];
      const relativePath = pathWithin(currentRootId, nodeId);
      state.tabPathIds = relativePath ? [...state.tabPathIds, ...relativePath.slice(1)] : [nodeId];
    } else {
      state.tabPathIds = [nodeId];
    }
    state.selectedNodeId = nodeId;
    renderSelectedMeta();
    void renderGraph();
    logStatus(`entered ${node.name}`);
    return true;
  }

  function exitGroup() {
    if (state.tabPathIds.length) {
      if (state.tabPathIds.length === 1) {
        state.selectedNodeId = state.tabPathIds[0];
        state.tabPathIds = [];
      } else {
        state.tabPathIds.pop();
        state.selectedNodeId = state.tabPathIds[state.tabPathIds.length - 1];
      }
      renderSelectedMeta();
      void renderGraph();
      return true;
    }
    if (!state.expandedNodes.size) return false;
    state.expandedNodes = new Set();
    void renderGraph();
    logStatus('collapsed all expanded calls');
    return true;
  }

  function clearFocus() {
    state.focusedNodeId = null;
    state.tabPathIds = [];
    renderSelectedMeta();
    void renderGraph();
    closeMenus();
    logStatus('cleared focus');
  }

  function focusSelectedNode() {
    const node = selectedNode();
    if (!node) {
      logStatus('select a node before focusing');
      return;
    }
    enterSelectedGroup(node.id);
  }

  const folderPicker = document.getElementById('graph-folder');
  const overviewLimit = 30;
  let indexedFolderGraph = null;
  let pathsById = new Map();

  function indexFolders() {
    if (indexedFolderGraph === state.graph) return;
    indexedFolderGraph = state.graph;
    pathsById = new Map();
    const paths = new Set();
    for (const node of state.graph.functions) {
      const parts = node.modulePath.split('/').filter(Boolean);
      const protocols = parts.indexOf('protocols');
      if (protocols >= 0 && /^level[-_]?\d+$/i.test(parts[protocols + 1])) parts.splice(protocols + 1, 1);
      const path = parts.join('/');
      // A protocol module may be one file or a directory of implementation files.
      const module = protocols >= 0 ? parts.slice(0, protocols + 2).join('/') : path;
      pathsById.set(node.id, { path, module });
      for (let n = 1; n <= parts.length; n++) paths.add(parts.slice(0, n).join('/'));
    }
    const previous = folderPicker.value;
    folderPicker.replaceChildren(new Option('Whole repository', ''));
    const sorted = [...paths].sort((a, b) => {
      const aa = a.split('/'), bb = b.split('/');
      for (let i = 0; i < Math.min(aa.length, bb.length); i++) {
        const cmp = aa[i].localeCompare(bb[i]);
        if (cmp) return cmp;
      }
      return aa.length - bb.length;
    });
    let group;
    for (const path of sorted) {
      const root = path.split('/')[0];
      if (!group || group.label !== root) {
        group = document.createElement('optgroup');
        group.label = root;
        folderPicker.appendChild(group);
      }
      group.appendChild(new Option(path, path));
    }
    folderPicker.value = paths.has(previous) ? previous : '';
  }

  function activateFolder(path) {
    folderPicker.value = path;
    state.tabPathIds = [];
    state.focusedNodeId = null;
    state.callListId = null;
    state.selectedNodeId = null;
    state.expandedNodes.clear();
    state.nodeDrillStacks.clear();
    renderSelectedMeta();
    void renderGraph({ fit: true });
  }

  function drillIntoCall(currentNodeId, childId) {
    if (!state.functionById.has(childId)) return;
    const slot = state.slotMetaByNodeId.get(currentNodeId);
    const rootId = slot ? slot.rootId : currentNodeId;
    const prevStack = slot ? [...slot.stack] : [currentNodeId];
    if (prevStack[prevStack.length - 1] !== childId) {
      prevStack.push(childId);
    }
    const pos = state.currentView?.positions.get(currentNodeId);
    if (pos) {
      state.manualPositions.set(childId, { x: pos.x, y: pos.y });
    }
    state.nodeDrillStacks.set(rootId, prevStack);
    state.selectedNodeId = childId;
    state.callListId = directCalleeIds(childId).length ? childId : null;
    renderSelectedMeta();
    void renderGraph();
  }

  function drillBackSlot(rootId, targetIndex = -1) {
    const stack = state.nodeDrillStacks.get(rootId);
    if (!stack || stack.length <= 1) return false;
    const currentId = stack[stack.length - 1];
    const nextIndex = targetIndex >= 0 ? Math.min(targetIndex, stack.length - 2) : stack.length - 2;
    const nextStack = stack.slice(0, nextIndex + 1);
    const nextId = nextStack[nextStack.length - 1];
    const pos = state.currentView?.positions.get(currentId);
    if (pos) {
      state.manualPositions.set(nextId, { x: pos.x, y: pos.y });
    }
    if (nextStack.length <= 1) {
      state.nodeDrillStacks.delete(rootId);
    } else {
      state.nodeDrillStacks.set(rootId, nextStack);
    }
    state.selectedNodeId = nextId;
    state.callListId = directCalleeIds(nextId).length ? nextId : null;
    renderSelectedMeta();
    void renderGraph();
    return true;
  }

  function isBigOrchestrator(node) {
    return node.role === 'meta_orchestrator' || node.role === 'orchestrator' || nodeKindFor(node.id) === 'init';
  }

  function folderGraph(token) {
    indexFolders();
    const folder = folderPicker.value;
    const focus = state.tabPathIds.at(-1) || state.focusedNodeId;
    const scope = focus ? descendantIdsFrom(focus) : null;
    const inScope = state.graph.functions.filter(node => {
      const { path } = pathsById.get(node.id);
      return (!folder || path === folder || path.startsWith(folder + '/')) &&
        (!scope || scope.has(node.id));
    });
    const scopeIds = new Set(inScope.map(node => node.id));
    const hasCallerInScope = node => (state.inboundById.get(node.id) || []).some(id => scopeIds.has(id));
    const rootCandidates = inScope.filter(node => !hasCallerInScope(node));

    let roots = rootCandidates.filter(isBigOrchestrator);
    if (!roots.length) {
      roots = rootCandidates.filter(node => directCalleeIds(node.id).length > 0);
    }
    if (!roots.length) {
      roots = rootCandidates.length ? rootCandidates : inScope.filter(isBigOrchestrator);
    }
    if (!roots.length) {
      roots = inScope;
    }

    const roleRank = node => {
      if (node.role === 'meta_orchestrator') return 3;
      if (node.role === 'orchestrator') return 2;
      if (nodeKindFor(node.id) === 'init') return 1;
      return 0;
    };
    roots.sort((a, b) => roleRank(b) - roleRank(a) ||
      (nestedCallCount(b.id) + directCalleeIds(b.id).length) - (nestedCallCount(a.id) + directCalleeIds(a.id).length) ||
      compareNodes(a, b));

    const selectedRoots = roots.slice(0, overviewLimit);
    const ids = new Set();
    const slotMetaByNodeId = new Map();
    const activeDrillIds = new Set();

    for (const rootNode of selectedRoots) {
      const stack = state.nodeDrillStacks.get(rootNode.id);
      const activeId = stack && stack.length && state.functionById.has(stack[stack.length - 1])
        ? stack[stack.length - 1]
        : rootNode.id;
      ids.add(activeId);
      const effectiveStack = stack && stack.length ? stack : [rootNode.id];
      slotMetaByNodeId.set(activeId, { rootId: rootNode.id, stack: effectiveStack });
      if (effectiveStack.length > 1) activeDrillIds.add(activeId);
    }

    state.slotMetaByNodeId = slotMetaByNodeId;
    state.activeDrillIds = activeDrillIds;

    const edges = [];
    const links = new Map();
    for (const callerId of ids) {
      for (const calleeId of (state.outboundById.get(callerId) || [])) {
        if (!ids.has(calleeId) || callerId === calleeId) continue;
        const key = JSON.stringify([callerId, calleeId]);
        if (links.has(key)) {
          links.get(key).count++;
          continue;
        }
        const edge = { callerId, calleeId, count: 1 };
        links.set(key, edge);
        edges.push(edge);
      }
    }
    return viewFromVisibleIds(ids, edges, token, []);
  }

  function commentMarkup(node) {
    const lines = [...(node.docCommentLines || []), ...(node.leadingCommentLines || []),
      ...(node.innerCommentLines || [])];
    return '<strong>' + escapeHtml(node.name) + '</strong>' + lines.filter(line => line.trim()).map(line => {
      const match = line.match(/^(\s*[\w][\w .()/-]{0,60}?)(\s*(?:<-|←|:(?!\/\/)))(.*)$/u);
      return '<p>' + (match ? '<strong>' + escapeHtml(match[1]) + '</strong>' +
        escapeHtml(match[2] + match[3]) : escapeHtml(line)) + '</p>';
    }).join('');
  }

  function orderedCallRows(node, children) {
    const targets = new Map(children.map(id => [state.functionById.get(id).name, id]));
    if (!node.bodyLines) {
      // Older snapshots contain distinct call names in first-seen order.
      const ids = new Set((node.calls || []).map(name => targets.get(name)).filter(Boolean));
      for (const id of children) ids.add(id);
      return [...ids].map(id => ({ id, depth: 0 }));
    }
    const rows = [];
    const branches = [];
    let commentDepth = 0;
    let tripleString = false;
    let pending = null;
    for (const raw of node.bodyLines) {
      // Preserve columns while excluding quoted examples and nested block comments.
      let code = '';
      for (let i = 0; i < raw.length;) {
        const part = raw.slice(i);
        let width = 1;
        if (commentDepth) {
          if (part.startsWith('#[')) { commentDepth++; width = 2; }
          if (part.startsWith(']#')) { commentDepth--; width = 2; }
        } else if (part.startsWith('"""')) {
          tripleString = !tripleString;
          width = 3;
        } else if (!tripleString) {
          if (part.startsWith('#[')) { commentDepth++; width = 2; }
          else if (part[0] === '#') break;
          else if (part[0] === '"' || part[0] === "'") {
            const literal = part.match(/^(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')/);
            width = literal?.[0].length || 1;
          } else {
            code += raw[i++];
            continue;
          }
        }
        code += ' '.repeat(width);
        i += width;
      }
      if (!code.trim()) continue;
      const indent = code.search(/\S/);
      const branch = code.match(/(?:^\s*|=\s*|\breturn\s+)(if|elif|else|when|case|of)\b/);
      if (!pending) {
        while (branches.length) {
          const last = branches.at(-1);
          if (last.indent < indent || (last.indent === indent && last.kind === 'case' &&
              branch && ['of', 'else', 'elif'].includes(branch[1]))) break;
          branches.pop();
        }
      }
      if (branch && !pending) {
        pending = { indent, kind: branch[1], text: '', shown: false };
        branches.push(pending);
      }
      if (pending) {
        const start = branch ? code.indexOf(branch[1], branch.index) : indent;
        const colon = code.indexOf(':', start);
        const segment = raw.slice(start, colon < 0 ? code.trimEnd().length : colon + 1);
        pending.text += (pending.text ? ' ' : '') + segment;
        if (colon >= 0 || pending.kind === 'case') pending = null;
      }
      for (const match of code.matchAll(/\b([A-Za-z_]\w*)\s*(?:\[[^\]\n]*\]\s*)?\(/g)) {
        const id = targets.get(match[1]);
        if (!id) continue;
        branches.forEach((item, index) => {
          if (item.shown) return;
          rows.push({ condition: item.text, depth: index });
          item.shown = true;
        });
        rows.push({ id, depth: branches.length });
      }
    }
    return rows;
  }

  function graphTag(label, glyph, tone, number = '') {
    return '<span class="graph-tag" style="color:' + tone + '" aria-label="' + escapeHtml(label) +
      '" data-tooltip="' + escapeHtml(label) + '">' + window.OtterFlows.glyphSvg(glyph) + number + '</span>';
  }

  function visibleGraph(token) {
    if (!state.graph) return Promise.resolve({ nodes: [], edges: [], positions: new Map(), bounds: {} });
    return folderGraph(token);
  }

  async function renderEdges(view) {
    const token = ++state.edgeRenderToken;
    if (window.OtterFlows) {
      await window.OtterFlows.renderFlowEdges({
        svgEl: els.graphEdges,
        view,
        scope: null,
        functionById: new Map(view.nodes.map(node => [node.id, node])),
        nodeKindFor,
        selectedNodeId: () => state.selectedNodeId,
        graphCanvasEl: els.graphCanvas,
        showTooltipText,
        hideTooltip,
        onPickNode: (nodeId) => {
          state.selectedNodeId = nodeId;
          renderSelectedMeta();
          window.OtterFlows.syncHighlights(state.selectedNodeId, els.graphCanvas);
        },
        isCurrentToken: () => token === state.edgeRenderToken,
        nextFrame
      });
      return;
    }
    els.graphEdges.innerHTML = '';
    const scope = state.activeScopeIds;
    let fragment = document.createDocumentFragment();
    for (let i = 0; i < view.edges.length; i += 1) {
      if (token !== state.edgeRenderToken) return;
      const edge = view.edges[i];
      if (scope && (!scope.has(edge.callerId) || !scope.has(edge.calleeId))) continue;
      const from = view.positions.get(edge.callerId);
      const to = view.positions.get(edge.calleeId);
      if (!from || !to) continue;
      const path = document.createElementNS('http://www.w3.org/2000/svg', 'path');
      path.setAttribute('d', edgePath(edge, from, to));
      path.setAttribute('class', `edge-line${edge.synthetic ? ' expand' : ''}`);
      fragment.appendChild(path);
      if ((i + 1) % 140 === 0) {
        els.graphEdges.appendChild(fragment);
        fragment = document.createDocumentFragment();
        await nextFrame();
      }
    }
    els.graphEdges.appendChild(fragment);
  }

  function renderNode(node, pos, view = state.currentView) {
    const card = document.createElement('div');
    const childIds = directCalleeIds(node.id);
    const heldOpen = state.openNodes.has(node.id);
    const nodeKind = nodeKindFor(node.id);
    const stats = nodeDisplaySize(node);
    const ghosted = !!(state.activeScopeIds && !state.activeScopeIds.has(node.id));
    const flowMeta = window.OtterFlows ? window.OtterFlows.nodeMeta(node.role, nodeKind) : { tone: 'var(--green)', glyph: 'code' };
    const visibleEdges = view?.edges || [];
    const hasIncoming = visibleEdges.some((e) => e.calleeId === node.id);
    const hasOutgoing = visibleEdges.some((e) => e.callerId === node.id);
    const slot = state.slotMetaByNodeId.get(node.id);
    const drillStack = slot?.stack || [node.id];
    const isDrilled = drillStack.length > 1;
    const callerNode = isDrilled ? state.functionById.get(drillStack[drillStack.length - 2]) : null;
    const expanded = state.callListId === node.id && state.selectedNodeId === node.id;
    const manualSize = state.manualSizes.get(node.id);
    const hasManualHeight = !!(manualSize && (!expanded || manualSize.extended));
    card.className = `node${nodeKind ? ` node-${nodeKind}` : ''}${state.selectedNodeId === node.id ? ' selected' : ''}${heldOpen ? ' open' : ''}${ghosted ? ' node-ghosted' : ''}${expanded ? ' is-extended' : ''}${hasManualHeight ? ' is-manual-height' : ''}${isDrilled ? ' is-drilled' : ''}`;
    card.dataset.nodeId = node.id;
    card.draggable = false;
    card.tabIndex = 0;
    card.setAttribute('aria-label', node.name);
    const comments = commentMarkup(node);
    const callComments = new Map();
    const showNodeTip = event => {
      const call = event.target.closest('[data-call-id]');
      const label = event.target.closest('.node-btn, .graph-tag, .socket-row, .node-drill-back, .node-drill-crumb')?.dataset.tooltip;
      const content = call ? callComments.get(call.dataset.callId) : comments;
      showTooltipText(label || content, event.clientX, event.clientY, !label);
    };
    card.style.left = `${pos.x}px`;
    card.style.top = `${pos.y}px`;
    card.style.setProperty('--node-width-current', `${pos.width}px`);
    card.style.setProperty('--node-height', `${pos.height}px`);
    card.style.setProperty('--cluster-color', moduleColor(node.modulePath || node.sourcePath || 'unknown'));
    card.style.setProperty('--role-tone', flowMeta.tone);
    const classified = classifyNodeSockets(node, callerNode);
    const inputGroupsHtml = groupedSocketColumnHtml([
      { name: 'relayed', items: classified.relayedInputs },
      { name: 'fetched', items: classified.fetchedInputs }
    ], false);
    const outputGroupsHtml = groupedSocketColumnHtml([
      { name: 'direct', items: classified.directOutputs },
      { name: 'intermediate', items: classified.intermediateOutputs }
    ], true);
    const inPortHtml = window.OtterFlows ? window.OtterFlows.portSvg('in', hasIncoming, flowMeta.tone) : '';
    const outPortHtml = window.OtterFlows ? window.OtterFlows.portSvg('out', hasOutgoing, flowMeta.tone) : '';
    const glyphHtml = window.OtterFlows
      ? `<span class="node-glyph" aria-hidden="true">${window.OtterFlows.glyphSvg(flowMeta.glyph)}</span>`
      : '';
    const drillBarHtml = isDrilled
      ? `<div class="node-drill-bar">
          <button class="node-drill-back" type="button" title="Back to ${escapeHtml(callerNode?.name || 'caller')}" data-tooltip="Back to ${escapeHtml(callerNode?.name || 'caller')}" aria-label="Back to caller">&larr;</button>
          <div class="node-drill-path">
            ${drillStack.map((id, idx) => {
              const fn = state.functionById.get(id);
              const label = escapeHtml(fn?.name || id);
              if (idx === drillStack.length - 1) {
                return `<span class="node-drill-current">${label}</span>`;
              }
              return `<button class="node-drill-crumb" type="button" data-drill-index="${idx}" data-tooltip="Jump back to ${label}">${label}</button><span class="node-drill-sep" aria-hidden="true">&rsaquo;</span>`;
            }).join('')}
          </div>
        </div>`
      : '';
    card.innerHTML = `
      ${drillBarHtml}
      ${inPortHtml}
      ${outPortHtml}
      <div class="node-inner">
        <div class="node-header">
          <div class="node-title-group">
            ${glyphHtml}
            <div class="node-title-wrap">
              <div class="node-title" data-tooltip="${escapeHtml(`${node.name}\n${node.signature || ''}\nrole: ${node.role || 'unknown'}`)}">${escapeHtml(node.name)}</div>
              <div class="node-subtitle" data-tooltip="${escapeHtml(`${node.sourcePath || node.modulePath}\nlines ${node.lineStart}-${node.lineEnd}`)}">${escapeHtml(node.modulePath)}:${escapeHtml(node.lineStart)}</div>
            </div>
          </div>
          <div class="node-controls">
            <span class="node-btn node-ref" draggable="true" title="Reference" data-tooltip="${escapeHtml(`Drag ${node.name} into the refs panel.`)}">Ref</span>
            <button class="node-btn node-open" title="${heldOpen ? 'Close node' : 'Keep node open'}" data-tooltip="${heldOpen ? 'Close this pinned-open node.' : 'Keep this node expanded after hover.'}">${heldOpen ? '&minus;' : '&#9633;'}</button>
            <button class="node-btn node-run" title="Run" data-tooltip="${escapeHtml(`Run ${node.name} with generated sample arguments.`)}">&#9654;</button>
            ${childIds.length ? `<button class="node-btn node-expand" title="${expanded ? 'Collapse direct calls' : 'Expand direct calls'}" data-tooltip="${escapeHtml(`${expanded ? 'Collapse' : 'Expand'} ${childIds.length} direct calls.`)}">${expanded ? '&minus;' : '+'}</button>` : ''}
          </div>
        </div>
        <div class="node-body">
          <div class="socket-column inputs">${inputGroupsHtml}</div>
          <div class="socket-column outputs">${outputGroupsHtml}</div>
        </div>
      </div>
      <div class="graph-tags">
        ${nodeKind ? graphTag(nodeKind, flowMeta.glyph, flowMeta.tone) : ''}
        ${graphTag(node.role || 'unknown', window.OtterFlows.nodeMeta(node.role).glyph, window.OtterFlows.nodeMeta(node.role).tone)}
        ${graphTag(stats.direct + ' direct calls', 'forward', 'var(--blue)', stats.direct)}
        ${graphTag(stats.nested + ' nested calls', 'network', 'var(--plum)', stats.nested)}
      </div>
      <div class="node-resize" title="Drag to resize"></div>
    `;
    if (isDrilled) {
      const drillBar = card.querySelector('.node-drill-bar');
      if (drillBar) {
        drillBar.addEventListener('mousedown', (event) => event.stopPropagation());
        drillBar.addEventListener('click', (event) => event.stopPropagation());
      }
      const backBtn = card.querySelector('.node-drill-back');
      if (backBtn) {
        backBtn.addEventListener('click', (event) => {
          event.stopPropagation();
          drillBackSlot(slot.rootId);
        });
      }
      card.querySelectorAll('.node-drill-crumb').forEach((crumb) => {
        crumb.addEventListener('click', (event) => {
          event.stopPropagation();
          drillBackSlot(slot.rootId, Number(crumb.dataset.drillIndex));
        });
      });
    }
    if (expanded) {
      const list = document.createElement('div');
      list.className = 'node-call-list';
      for (const entry of orderedCallRows(node, childIds)) {
        if (entry.condition) {
          const heading = document.createElement('div');
          heading.className = 'call-condition';
          heading.style.paddingInlineStart = (10 + entry.depth * 14) + 'px';
          heading.textContent = 'Condition · ' + entry.condition;
          list.appendChild(heading);
          continue;
        }
        const id = entry.id;
        const child = state.functionById.get(id);
        if (!callComments.has(id)) callComments.set(id, commentMarkup(child));
        const meta = window.OtterFlows.nodeMeta(child.role, nodeKindFor(id));
        const row = document.createElement('button');
        row.style.color = meta.tone;
        row.dataset.callId = id;
        row.style.paddingInlineStart = (10 + entry.depth * 14) + 'px';
        row.setAttribute('aria-label', child.name + ', ' + child.role);
        row.innerHTML = window.OtterFlows.glyphSvg(meta.glyph) + escapeHtml(child.name);
        row.addEventListener('focus', () => {
          const rect = row.getBoundingClientRect();
          showTooltipText(callComments.get(id), rect.right, rect.top, true);
        });
        row.addEventListener('blur', hideTooltip);
        row.addEventListener('click', event => {
          event.stopPropagation();
          drillIntoCall(node.id, id);
        });
        list.appendChild(row);
      }
      list.addEventListener('mousedown', event => event.stopPropagation());
      list.addEventListener('wheel', event => event.stopPropagation());
      if (childIds.length) card.querySelector('.node-inner').appendChild(list);
    }
    card.addEventListener('mousedown', (event) => startNodeDrag(event, node, card));
    card.addEventListener('mouseenter', (event) => {
      if (window.OtterFlows) window.OtterFlows.setHoveredNode(node.id, state.selectedNodeId, els.graphCanvas);
      showNodeTip(event);
    });
    card.addEventListener('mousemove', showNodeTip);
    card.addEventListener('mouseleave', () => {
      if (window.OtterFlows) window.OtterFlows.setHoveredNode('', state.selectedNodeId, els.graphCanvas);
      hideTooltip();
    });
    let clickTimer;
    card.addEventListener('click', (event) => {
      if (state.suppressNodeClick) return;
      if (event.target.closest('.node-btn, .node-resize, .node-drill-bar')) return;
      state.selectedNodeId = node.id;
      state.callListId = state.callListId === node.id ? null : node.id;
      renderSelectedMeta();
      clearTimeout(clickTimer);
      if (!event.ctrlKey && event.detail < 2) {
        clickTimer = setTimeout(() => {
          if (card.isConnected && state.selectedNodeId === node.id) void renderGraph();
        }, event.detail ? 220 : 0);
      }
      if (window.OtterFlows) {
        window.OtterFlows.syncHighlights(state.selectedNodeId, els.graphCanvas);
      } else {
        els.graphCanvas.querySelectorAll('.node.selected').forEach((el) => el.classList.remove('selected'));
        card.classList.add('selected');
      }
      if (event.ctrlKey) focusLayerNode(node.id);
    });
    card.addEventListener('dblclick', () => {
      clearTimeout(clickTimer);
      enterSelectedGroup(node.id);
    });
    const refBtn = card.querySelector('.node-ref');
    if (refBtn) {
      refBtn.addEventListener('dragstart', (event) => {
        event.dataTransfer.effectAllowed = 'copy';
        event.dataTransfer.setData('text/plain', JSON.stringify({ kind: 'canvas-node', nodeId: node.id }));
      });
      refBtn.addEventListener('mousedown', (event) => event.stopPropagation());
    }
    const openBtn = card.querySelector('.node-open');
    if (openBtn) openBtn.addEventListener('click', (event) => {
      event.stopPropagation();
      toggleNodeOpen(node.id, card);
    });
    const runBtn = card.querySelector('.node-run');
    if (runBtn) runBtn.addEventListener('click', (event) => {
      event.stopPropagation();
      state.selectedNodeId = node.id;
      renderSelectedMeta();
      if (window.OtterFlows) window.OtterFlows.syncHighlights(state.selectedNodeId, els.graphCanvas);
      void runSelectedNode();
    });
    const expandBtn = card.querySelector('.node-expand');
    if (expandBtn) expandBtn.addEventListener('click', (event) => {
      event.stopPropagation();
      toggleExpand(node.id);
    });
    const resizeHandle = card.querySelector('.node-resize');
    if (resizeHandle) resizeHandle.addEventListener('mousedown', (event) => startNodeResize(event, node, card));
    return card;
  }

  async function renderGraph(options = {}) {
    const token = ++state.renderToken;
    ++state.edgeRenderToken;
    updateActiveScope();
    renderBreadcrumbs();
    renderLayerPanel();
    await nextFrame();
    if (token !== state.renderToken) return;
    const view = await visibleGraph(token);
    if (!view || token !== state.renderToken) return;

    const chunkSize = 36;
    let fragment = document.createDocumentFragment();
    for (let i = 0; i < view.nodes.length; i += 1) {
      if (token !== state.renderToken) return;
      const node = view.nodes[i];
      const pos = view.positions.get(node.id);
      if (pos && node.direction) {
        const module = node.direction === 'module';
        const terminal = document.createElement(module ? 'button' : 'div');
        if (module) terminal.addEventListener('click', () => activateFolder(node.name));
        terminal.className = module ? 'flow-terminal module-terminal' : 'flow-terminal';
        terminal.dataset.nodeId = node.id;
        Object.assign(terminal.style, { left: pos.x + 'px', top: pos.y + 'px',
          width: pos.width + 'px', height: pos.height + 'px' });
        const countBadge = !module && node.totalCount
          ? `<span class="terminal-count-badge" title="${node.totalCount} in ${escapeHtml(node.ownerName || '')}">${node.totalCount}</span>`
          : '';
        terminal.innerHTML = `<div class="flow-terminal-head"><small>${escapeHtml(node.direction)}</small>${countBadge}</div><div class="flow-terminal-body">${escapeHtml(node.name)}</div>`;
        if (!module) {
          const tip = terminalTooltipMarkup(node);
          terminal.addEventListener('mouseenter', (ev) => showTooltipText(tip, ev.clientX, ev.clientY, true));
          terminal.addEventListener('mousemove', (ev) => showTooltipText(tip, ev.clientX, ev.clientY, true));
          terminal.addEventListener('mouseleave', hideTooltip);
        }
        fragment.appendChild(terminal);
      } else if (pos) fragment.appendChild(renderNode(node, pos, view));
      if ((i + 1) % chunkSize === 0) {
        await nextFrame();
      }
    }
    if (token !== state.renderToken) return;
    state.currentView = view;
    hideTooltip();
    els.graphCanvas.replaceChildren(fragment);
    // Read natural heights together before shifting the remaining cards in each column.
    const cards = new Map(Array.from(els.graphCanvas.children, card =>
      [card.dataset.nodeId, { card, height: card.offsetHeight }]));
    const extraByColumn = new Map();
    for (const [id, pos] of view.positions) {
      const { card, height } = cards.get(id);
      if (!state.manualPositions.has(id)) {
        const extra = extraByColumn.get(pos.x) || 0;
        pos.y += extra;
        extraByColumn.set(pos.x, extra + Math.max(0, height - pos.height));
        card.style.top = pos.y + 'px';
      }
      pos.height = height;
      extendViewBoundsForPos(view, pos);
    }
    syncGraphSurface(view);
    void renderEdges(view);
    if (window.OtterFlows) window.OtterFlows.syncHighlights(state.selectedNodeId, els.graphCanvas);
    if (options.fit) fitView(false);
  }

  function installKeyboard() {
    function stepBack() {
      if (layerUi.annotationEditor && !layerUi.annotationEditor.classList.contains('hidden')) {
        state.layerAnnotationTarget = null;
        layerUi.annotationEditor.classList.add('hidden');
        return;
      }
      const activeSlot = state.selectedNodeId ? state.slotMetaByNodeId.get(state.selectedNodeId) : null;
      if (activeSlot && activeSlot.stack.length > 1 && drillBackSlot(activeSlot.rootId)) return;
      if (exitGroup()) return;
      if (state.selectedNodeId) {
        state.selectedNodeId = '';
        renderSelectedMeta();
        if (window.OtterFlows) window.OtterFlows.syncHighlights('', els.graphCanvas);
        return;
      }
      void renderGraph();
    }

    if (els.graphShell) {
      els.graphShell.addEventListener('click', (event) => {
        if (event.target.closest('.node') || event.target.closest('.flow-wire-hit')) return;
        if (!state.selectedNodeId) return;
        state.selectedNodeId = '';
        renderSelectedMeta();
        if (window.OtterFlows) window.OtterFlows.syncHighlights('', els.graphCanvas);
      });
    }

    document.addEventListener('mouseup', (event) => {
      if (event.button !== 3) return;
      event.preventDefault();
      stepBack();
    });

    window.addEventListener('keydown', (event) => {
      const targetTag = document.activeElement && document.activeElement.tagName;
      const editing = targetTag === 'TEXTAREA' || targetTag === 'INPUT' || targetTag === 'SELECT';
      if (event.key === 'Escape') {
        if (editing) {
          document.activeElement.blur();
          state.layerAnnotationTarget = null;
          if (layerUi.annotationEditor) layerUi.annotationEditor.classList.add('hidden');
          return;
        }
        stepBack();
        return;
      }
      if (editing) return;
      if (event.key === 'Tab') {
        event.preventDefault();
        if (event.shiftKey) {
          exitGroup();
          return;
        }
        enterSelectedGroup();
        return;
      }
      if (event.key === 'Enter') {
        const node = selectedNode();
        if (!node) return;
        if (directCalleeIds(node.id).length) {
          toggleExpand(node.id);
          return;
        }
        void runSelectedNode();
      }
    });
  }

  function initLayerPanelUi() {
    folderPicker.addEventListener('change', () => activateFolder(folderPicker.value));
    document.getElementById('show-helpers').addEventListener('change', () => renderGraph({ fit: true }));
    applyLayerPanelState();
    syncFloatingPanels();
    if (layerUi.toggle) {
      layerUi.toggle.addEventListener('click', () => {
        state.layerPanelOpen = !state.layerPanelOpen;
        applyLayerPanelState();
      });
    }
    if (layerUi.addSelectedBtn) layerUi.addSelectedBtn.addEventListener('click', addSelectedNodeToLayer);
    if (layerUi.addGroupBtn) layerUi.addGroupBtn.addEventListener('click', () => {
      state.layerItems.push(createLayerGroup(`Group ${state.layerItems.length + 1}`));
      state.layerPanelOpen = true;
      renderLayerPanel();
    });
    if (layerUi.infoBtn) layerUi.infoBtn.addEventListener('click', () => toggleFloatingPanel('selection'));
    if (layerUi.runBtn) layerUi.runBtn.addEventListener('click', () => toggleFloatingPanel('run'));
    if (layerUi.notesBtn) layerUi.notesBtn.addEventListener('click', () => toggleFloatingPanel('notes'));
    if (layerUi.selectionFloatAddRefBtn) layerUi.selectionFloatAddRefBtn.addEventListener('click', addSelectedNodeToLayer);
    if (layerUi.selectionFloatNoteBtn) layerUi.selectionFloatNoteBtn.addEventListener('click', openSelectedNodeAnnotation);
    if (layerUi.selectionFloatRunBtn) layerUi.selectionFloatRunBtn.addEventListener('click', () => void runSelectedNode());
    if (layerUi.notesFloatSendBtn) layerUi.notesFloatSendBtn.addEventListener('click', sendNotes);
    if (layerUi.notesFloatClearBtn) layerUi.notesFloatClearBtn.addEventListener('click', () => {
      state.notes = [];
      renderNotes();
    });
    if (layerUi.annotationEditorSaveBtn) layerUi.annotationEditorSaveBtn.addEventListener('click', saveAnnotationEditor);
    if (layerUi.annotationEditorCancelBtn) layerUi.annotationEditorCancelBtn.addEventListener('click', () => {
      state.layerAnnotationTarget = null;
      if (layerUi.annotationEditor) layerUi.annotationEditor.classList.add('hidden');
    });
    if (layerUi.dropzone) {
      layerUi.dropzone.addEventListener('dragover', (event) => {
        event.preventDefault();
        layerUi.dropzone.classList.add('drag-over');
      });
      layerUi.dropzone.addEventListener('dragleave', () => layerUi.dropzone.classList.remove('drag-over'));
      layerUi.dropzone.addEventListener('drop', (event) => {
        event.preventDefault();
        layerUi.dropzone.classList.remove('drag-over');
        const raw = event.dataTransfer.getData('text/plain');
        if (!raw) return;
        try {
          const payload = JSON.parse(raw);
          if (payload.kind === 'canvas-node') pushLayerNode(payload.nodeId);
          if (payload.kind === 'layer-item') moveLayerItem(payload.itemId);
          state.layerPanelOpen = true;
          renderLayerPanel();
        } catch {
          return;
        }
      });
    }
    if (layerUi.resizeHandle && layerUi.panel) {
      layerUi.resizeHandle.addEventListener('mousedown', (event) => {
        event.preventDefault();
        const startWidth = state.layerPanelWidth;
        const startHeight = state.layerPanelHeight;
        const startX = event.clientX;
        const startY = event.clientY;
        const onMove = (moveEvent) => {
          state.layerPanelWidth = Math.max(220, Math.min(420, startWidth - (moveEvent.clientX - startX)));
          state.layerPanelHeight = Math.max(220, Math.min(680, startHeight + (moveEvent.clientY - startY)));
          applyLayerPanelState();
        };
        const onUp = () => {
          window.removeEventListener('mousemove', onMove);
          window.removeEventListener('mouseup', onUp);
        };
        window.addEventListener('mousemove', onMove);
        window.addEventListener('mouseup', onUp);
      });
    }
  }
