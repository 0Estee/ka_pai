// A real input must be under the first tap for mobile keyboards and Chinese IMEs.
window.KPFields = (() => {
  const canvas = document.getElementById('canvas');
  const fields = new Map();

  function layout() {
    if (!fields.size) {
      canvas.style.translate = '';
      return;
    }
    const {offsetLeft:left, offsetTop:top, clientWidth:w, clientHeight:h} = canvas;
    const active = fields.get(document.activeElement);
    const viewport = window.visualViewport;
    let lift = 0;
    if (active && viewport) {
      const bottom = top + (active.y + active.height) * h;
      lift = Math.max(0, bottom + 16 - viewport.offsetTop - viewport.height);
    }
    canvas.style.translate = '0 -' + lift + 'px';
    for (const [input, rect] of fields) {
      input.hidden = !rect.width;
      if (input.hidden) continue;
      Object.assign(input.style, {
        left: left + rect.x * w + 'px', top: top + rect.y * h - lift + 'px',
        width: rect.width * w + 'px', height: rect.height * h + 'px',
        fontSize: Math.max(16, rect.height * h * .34) + 'px'
      });
    }
  }
  const refresh = () => requestAnimationFrame(layout);
  window.addEventListener('resize', refresh);
  window.visualViewport?.addEventListener('resize', refresh);
  window.visualViewport?.addEventListener('scroll', refresh);
  canvas.addEventListener('pointerdown', () => {
    if (fields.has(document.activeElement)) document.activeElement.blur();
  });

  function createField(kind, label, value, hint, limit, changed) {
    const input = document.createElement('input');
    const room = kind === 'room';
    const next = kind === 'username' || kind === 'nickname';
    input.className = 'game-field';
    input.name = kind;
    input.type = ['password','url'].includes(kind) ? kind : 'text';
    input.autocomplete = ({username:'username', password:'current-password'})[kind] || 'off';
    input.autocapitalize = room ? 'characters' : 'none';
    input.enterKeyHint = next ? 'next' : 'done';
    input.setAttribute('autocorrect','off');
    input.setAttribute('aria-label',label);
    input.spellcheck = false;
    input.placeholder = hint;
    input.value = value;
    input.hidden = true;
    let composing = false;
    function sync() {
      if (composing) return;
      let text = input.value;
      if (room) text = text.normalize('NFKC').replace(/\s/g,'').toUpperCase();
      if (limit) text = Array.from(text).slice(0,limit).join('');
      if (text !== input.value) {
        const cursor = input.selectionStart;
        input.value = text;
        input.setSelectionRange(cursor,cursor);
      }
      if (text !== value) {
        value = text;
        changed(text);
      }
    }
    input.oncompositionstart = () => { composing = true; };
    input.oncompositionend = () => { composing = false; sync(); };
    input.oninput = input.onchange = sync;
    input.onfocus = refresh;
    input.onblur = () => { composing = false; sync(); refresh(); };
    input.onkeyup = input.onkeypress = e => e.stopPropagation();
    input.onkeydown = e => {
      e.stopPropagation();
      if (composing || e.isComposing || e.keyCode === 229) return;
      if (e.key === 'Enter' || e.key === 'Escape') {
        e.preventDefault();
        const target = next && e.key === 'Enter' &&
          document.querySelector(kind === 'username' ? 'input[name=password]' : 'input[name=room]');
        if (target) target.focus();
        else canvas.focus({preventScroll:true});
      }
    };
    document.body.append(input);
    return {
      place(x,y,width,height) {
        fields.set(input,{x,y,width,height});
        layout();
      },
      dispose() {
        input.onblur = input.onchange = input.oninput = input.oncompositionend = null;
        fields.delete(input);
        input.remove();
        layout();
      }
    };
  }
  return {createField};
})();
