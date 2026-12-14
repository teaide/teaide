(() => {
  const nodes = window.__teaideNodes || (window.__teaideNodes = []);
  const remember = (element) => {
    const known = nodes.indexOf(element);
    if (known >= 0) return known;
    nodes.push(element);
    return nodes.length - 1;
  };
  const pathOf = (element) => {
    const steps = [];
    for (let at = element; at && at !== document.documentElement && at.parentElement; at = at.parentElement) {
      steps.unshift(Array.prototype.indexOf.call(at.parentElement.children, at));
    }
    return steps;
  };
  const byPath = (steps) => steps.reduce((at, index) => (at ? at.children[index] : null), document.documentElement);
  const boxOf = (element) => {
    const rect = element.getBoundingClientRect();
    return { x: rect.x, y: rect.y, width: rect.width, height: rect.height };
  };
  const roles = {
    A: 'link', BUTTON: 'button', TEXTAREA: 'textbox', SELECT: 'combobox', IMG: 'img', H1: 'heading', H2: 'heading', H3: 'heading',
    H4: 'heading', H5: 'heading', H6: 'heading', NAV: 'navigation', HEADER: 'header', FOOTER: 'footer', MAIN: 'main', FORM: 'form',
    UL: 'list', OL: 'list', LI: 'listitem', TABLE: 'table', LABEL: 'label', P: 'paragraph', SECTION: 'section', DIALOG: 'dialog', ASIDE: 'aside',
  };
  const roleOf = (element) => {
    if (element.getAttribute('role')) return element.getAttribute('role');
    if (element.tagName === 'INPUT') {
      const type = (element.type || 'text').toLowerCase();
      return type === 'checkbox' || type === 'radio' ? type : type === 'submit' || type === 'button' ? 'button' : 'textbox';
    }
    return roles[element.tagName] || element.tagName.toLowerCase();
  };
  const nameOf = (element) => {
    const said = (
      element.getAttribute('aria-label') || element.getAttribute('alt') || element.getAttribute('placeholder') || element.getAttribute('title') ||
      (element.labels && element.labels[0] ? element.labels[0].innerText : '') || (element.tagName === 'INPUT' ? element.value : '') ||
      element.innerText || ''
    ).trim().replace(/\s+/g, ' ');
    return said.length > 40 ? said.slice(0, 39) + '…' : said;
  };
  const labelOf = (element) => {
    const box = boxOf(element);
    const name = nameOf(element);
    return roleOf(element) + (name ? ' "' + name + '"' : '') + ' · ' + Math.round(box.width) + ' × ' + Math.round(box.height);
  };
  const skeleton = (element) => ({
    t: element.tagName.toLowerCase(),
    i: element.id || '',
    c: Array.from(element.classList),
    k: Array.from(element.children).map(skeleton),
  });
  const kept = [
    'display', 'position', 'width', 'height', 'margin', 'padding', 'color', 'background-color', 'font-family', 'font-size', 'font-weight',
    'line-height', 'border', 'border-radius', 'gap', 'flex-direction', 'align-items', 'justify-content', 'opacity', 'z-index', 'overflow',
  ];
  const quiet = { opacity: '1', 'z-index': 'auto', overflow: 'visible', gap: 'normal', 'flex-direction': 'row', 'align-items': 'normal', 'justify-content': 'normal' };
  const stylesOf = (element) => {
    const computed = getComputedStyle(element);
    return kept
      .map((property) => [property, computed.getPropertyValue(property)])
      .filter(([property, value]) => value && value !== 'none' && quiet[property] !== value)
      .map(([property, value]) => property + ': ' + value + ';')
      .join('\n');
  };
  const sourceOf = (element) => {
    for (let at = element; at; at = at.parentElement) {
      const fiberKey = Object.keys(at).find((key) => key.startsWith('__reactFiber$') || key.startsWith('__reactInternalInstance$'));
      for (let fiber = fiberKey ? at[fiberKey] : null; fiber; fiber = fiber.return) {
        if (fiber._debugSource && fiber._debugSource.fileName) return fiber._debugSource.fileName + ':' + fiber._debugSource.lineNumber;
      }
      if (at.__vueParentComponent && at.__vueParentComponent.type && at.__vueParentComponent.type.__file) return at.__vueParentComponent.type.__file;
      if (at.__svelte_meta && at.__svelte_meta.loc) return at.__svelte_meta.loc.file + ':' + (at.__svelte_meta.loc.line + 1);
      const marked = at.getAttribute && (at.getAttribute('data-source') || at.getAttribute('data-inspector-relative-path'));
      if (marked) return marked + (at.getAttribute('data-inspector-line') ? ':' + at.getAttribute('data-inspector-line') : '');
    }
    return null;
  };
  const meaningful = ['FORM', 'HEADER', 'NAV', 'MAIN', 'SECTION', 'ARTICLE', 'ASIDE', 'FOOTER', 'DIALOG', 'TABLE', 'UL', 'OL'];
  const crumbOf = (element) => {
    const first = Array.from(element.classList)[0];
    return element.tagName.toLowerCase() + (element.id ? '#' + element.id : first ? '.' + first : '');
  };
  const crumbsOf = (element) => {
    const found = [];
    for (let at = element.parentElement; at && at !== document.body && found.length < 3; at = at.parentElement) {
      if (meaningful.includes(at.tagName) || at.id || at.getAttribute('role')) found.unshift({ node: remember(at), label: crumbOf(at) });
    }
    return found.concat([{ node: remember(element), label: crumbOf(element) }]);
  };
  const html = (element) => {
    const whole = element.outerHTML;
    return whole.length > 2048 ? whole.slice(0, 2047) + '…' : whole;
  };
  const detail = (element) => ({
    node: remember(element),
    path: pathOf(element),
    box: boxOf(element),
    tag: labelOf(element),
    name: nameOf(element),
    html: html(element),
    styles: stylesOf(element),
    source: sourceOf(element),
    crumbs: crumbsOf(element),
  });
  return {
    hit: (x, y) => {
      const element = document.elementFromPoint(x, y);
      return element ? { node: remember(element), box: boxOf(element), tag: labelOf(element) } : null;
    },
    at: (x, y) => {
      const element = document.elementFromPoint(x, y);
      return element ? detail(element) : null;
    },
    node: (node) => (nodes[node] && nodes[node].isConnected ? detail(nodes[node]) : null),
    path: (steps) => (byPath(steps) ? detail(byPath(steps)) : null),
    find: (selector) => {
      const element = document.querySelector(selector);
      if (!element) return null;
      element.scrollIntoView({ block: 'center', inline: 'center' });
      return detail(element);
    },
    boxes: (selectors) =>
      selectors.map((selector) => {
        try {
          const boxes = Array.from(document.querySelectorAll(selector)).map(boxOf).filter((box) => box.width > 0 || box.height > 0);
          if (boxes.length === 0) return null;
          const x = Math.min(...boxes.map((box) => box.x));
          const y = Math.min(...boxes.map((box) => box.y));
          return { x, y, width: Math.max(...boxes.map((box) => box.x + box.width)) - x, height: Math.max(...boxes.map((box) => box.y + box.height)) - y };
        } catch {
          return null;
        }
      }),
    band: (band) =>
      Array.from(document.body.querySelectorAll('*'))
        .map((element) => ({ path: pathOf(element), box: boxOf(element) }))
        .filter(({ box }) => box.x >= band.x && box.y >= band.y && box.x + box.width <= band.x + band.width && box.y + box.height <= band.y + band.height),
    skeleton: () => skeleton(document.documentElement),
  };
})()
