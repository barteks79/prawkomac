// Kroki wykonywane w oknie info-kierowca.pl. Swift podaje `step` (nazwę kroku) i `args`.
// Selektory i zabezpieczenia pochodzą z info-kierowca-notifier (MIT, (c) 2026 Filip Nowakowicz),
// gdzie były sprawdzane na działającym portalu; tam też są opisane powody poszczególnych reguł.
// Portal zmienił wygląd i coś przestało się klikać? Poprawki robi się tylko w tym pliku.

function __ikw_isVisible(el) {
  var style = window.getComputedStyle(el);
  if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') return false;
  return el.offsetWidth > 0 || el.offsetHeight > 0 || el.getClientRects().length > 0;
}

function __ikw_isClickable(el) {
  if (!el) return false;
  var style = window.getComputedStyle(el);
  return el.tagName === 'BUTTON' || el.tagName === 'A' ||
    el.getAttribute('role') === 'button' || style.cursor === 'pointer';
}

// Kafelki logowania to często zwykły <div>, więc klikalny jest dopiero któryś z przodków.
function __ikw_clickableAncestor(el) {
  var cur = el;
  for (var i = 0; i < 6 && cur; i++) {
    if (__ikw_isClickable(cur)) return cur;
    cur = cur.parentElement;
  }
  return el;
}

function __ikw_text(el) {
  return (el.innerText || el.textContent || '').replace(/\s+/g, ' ').trim();
}

function __ikw_pageIsKnownError() {
  var body = __ikw_text(document.body).toLowerCase();
  return !!document.querySelector('.alertPage, [class*="alertPage"], .wkProcessUsed') ||
    body.indexOf('wkprocessused') !== -1 ||
    body.indexOf('został już użyty') !== -1 || body.indexOf('zostal juz uzyty') !== -1 ||
    body.indexOf('strona błędu') !== -1 || body.indexOf('strona bledu') !== -1;
}

function __ikw_hasExcludedStructure(el) {
  var cur = el;
  for (var i = 0; i < 8 && cur; i++, cur = cur.parentElement) {
    var tag = (cur.tagName || '').toLowerCase();
    if (tag.indexOf('expansion') !== -1) continue;
    var className = String(cur.className || '').toLowerCase();
    if (className.indexOf('day__') !== -1 || className.indexOf('exam__') !== -1) continue;
    if (className.indexOf('auth-page') !== -1 || className.indexOf('auth-card') !== -1) continue;
    if (tag === 'header' || tag === 'footer' || tag === 'nav' || tag === 'app-logo' ||
        tag === 'app-wk-footer' || tag === 'app-wk-language-switcher') {
      return true;
    }
    var identity = ((cur.id || '') + ' ' + className + ' ' +
      (cur.getAttribute('role') || '') + ' ' + (cur.getAttribute('aria-label') || '')).toLowerCase();
    if (/(^|[ _-])(logo|footer|header|navigation|nav|language|lang|go-back|back|help|policy|terms)([ _-]|$)/.test(identity)) {
      return true;
    }
  }
  return false;
}

function __ikw_hasExcludedText(el) {
  var text = __ikw_text(el).toLowerCase();
  return /\b(wstecz|powrót|powrot|back|cofnij|język|jezyk|language)\b/.test(text) ||
    /\b(załóż konto|zaloz konto|utwórz konto|utworz konto|create account|przypomnij hasło|przypomnij haslo|password reminder|forgot password|nie pamiętam hasła|nie pamietam hasla|polityka|privacy|pomoc|help|regulamin|terms)\b/.test(text);
}

function __ikw_hasUnrelatedGovHref(el) {
  var href = (el && (el.href || el.getAttribute('href')) || '').toLowerCase();
  if (!href) return false;
  try {
    var host = new URL(href, location.href).hostname.toLowerCase();
    return (host === 'gov.pl' || host.endsWith('.gov.pl')) &&
      host !== 'login.gov.pl' && !host.endsWith('.login.gov.pl');
  } catch (e) { return false; }
}

function __ikw_isExcludedControl(candidate, clickable) {
  clickable = clickable || __ikw_clickableAncestor(candidate);
  return __ikw_hasExcludedStructure(candidate) ||
    (clickable !== candidate && __ikw_hasExcludedStructure(clickable)) ||
    __ikw_hasExcludedText(candidate) ||
    (clickable !== candidate && __ikw_hasExcludedText(clickable)) ||
    __ikw_hasUnrelatedGovHref(clickable);
}

function __ikw_diagnostics(label, matched, el, reason) {
  var href = el ? (el.href || el.getAttribute('href') || '') : '';
  var safeHref = href;
  try { safeHref = new URL(href, location.href).origin + new URL(href, location.href).pathname; } catch (e) {}
  return {
    clicked: false, reason: reason || 'not_found', requested_label: label || '',
    matched_text: __ikw_safeMatchedText(matched || ''), page_url: String(location.origin || '') + String(location.pathname || ''),
    page_host: String(location.hostname || ''), tag: el ? el.tagName : '',
    element_id: el ? (el.id || '') : '', element_class: el ? String(el.className || '') : '',
    href: safeHref
  };
}

function __ikw_safeMatchedText(text) {
  if (/\b(pkk|pesel|otp|one[ -]?time|kod\s+sms)\b/i.test(text) || /\b\d{6,}\b/.test(text)) {
    return '[redacted sensitive text]';
  }
  return text;
}

function __ikw_centerLabels(text) {
  return String(text || '').match(/\b(?:WORD|MORD|PORD|ZORD|DORD)\b[^,;|\n]{0,48}/gi) || [];
}

function __ikw_normCenter(value) {
  return String(value || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .replace(/[\/.,\-]/g, ' ').toLowerCase().replace(/\s+/g, ' ').trim();
}

function __ikw_centerCompatible(found, wanted) {
  var a = __ikw_normCenter(found), b = __ikw_normCenter(wanted);
  if (!a || !b) return true;
  return a === b || a.indexOf(b + ' ') === 0 || b.indexOf(a + ' ') === 0;
}

// 'conflict' = strona pokazuje inny ośrodek niż znaleziony termin; wtedy nic nie klikamy.
function __ikw_centerVerdict(text, wanted) {
  if (!__ikw_normCenter(wanted)) return 'unverifiable';
  var labels = __ikw_centerLabels(text), verdict = 'unknown';
  for (var i = 0; i < labels.length; i++) {
    if (__ikw_centerCompatible(labels[i], wanted)) verdict = 'match';
    else return 'conflict';
  }
  return verdict;
}

// Ślad po kliknięciu „utwórz rezerwację”: gwarantuje, że drugie nigdy nie padnie.
function __ikw_confirmMarker(action) {
  var KEY = "__ikw_confirm_click_fired", stored = null;
  try {
    if (action === 'set') window.sessionStorage.setItem(KEY, String(Date.now()));
    else if (action === 'clear') window.sessionStorage.removeItem(KEY);
    stored = window.sessionStorage.getItem(KEY);
  } catch (e) { stored = null; }
  if (action === 'set') window[KEY] = true;
  else if (action === 'clear') window[KEY] = false;
  return !!stored || !!window[KEY];
}

var __IKW_STOP_KEY = '__ikw_auto_click_stopped';

function __ikw_stopped() {
  try { return !!sessionStorage.getItem(__IKW_STOP_KEY); } catch (e) { return false; }
}

var __IKW_QR_HOST = 'login.mobywatel.gov.pl';

// Od najdalszego kroku do najbliższego: na każdym ekranie pada najwyżej jedno kliknięcie.
function __ikw_findAndClick(targets) {
  if (__ikw_stopped()) return __ikw_diagnostics('', '', null, 'stopped');
  try {
    if (String(location.hostname || '').toLowerCase() === __IKW_QR_HOST || __ikw_onTrustedProfile()) {
      try { sessionStorage.setItem(__IKW_STOP_KEY, '1'); } catch (e) {}
      return __ikw_diagnostics('', '', null, 'stopped');
    }
  } catch (e) {}
  if (__ikw_pageIsKnownError()) return __ikw_diagnostics('', '', null, 'known_error_page');
  var all = document.querySelectorAll('button, a, [role="button"], li, div, span');
  for (var ti = 0; ti < targets.length; ti++) {
    var text = targets[ti];
    var candidates = [];
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      if (!__ikw_isVisible(el)) continue;
      var t = __ikw_text(el);
      if (t && t.length < 200 && t.toLowerCase().indexOf(text.toLowerCase()) !== -1) {
        var clickable = __ikw_clickableAncestor(el);
        if (!clickable || __ikw_isExcludedControl(el, clickable)) continue;
        var duplicate = false;
        for (var c = 0; c < candidates.length; c++) {
          if (candidates[c][0] === clickable) {
            if (t.toLowerCase() === text.toLowerCase() || t.length < candidates[c][1].length) {
              candidates[c] = [clickable, t, t.toLowerCase() === text.toLowerCase()];
            }
            duplicate = true; break;
          }
        }
        if (!duplicate) candidates.push([clickable, t, t.toLowerCase() === text.toLowerCase()]);
      }
    }
    candidates = candidates.filter(function(candidate) {
      return !candidates.some(function(other) {
        return other[0] !== candidate[0] && candidate[0].contains(other[0]);
      });
    });
    if (candidates.length) {
      var exactCandidates = candidates.filter(function(candidate) { return candidate[2]; });
      if (exactCandidates.length === 1) {
        candidates = exactCandidates;
      } else if (candidates.length > 1) {
        return __ikw_diagnostics(text, '', null, 'ambiguous_match');
      }
      var best = candidates[0];
      best[0].click();
      if (text === targets[0]) {
        try { sessionStorage.setItem(__IKW_STOP_KEY, '1'); } catch (e) {}
      }
      var result = __ikw_diagnostics(text, best[1], best[0], 'clicked');
      result.clicked = true;
      return result;
    }
  }
  return __ikw_diagnostics('', '', null, 'not_found');
}

// Hasło i kod wolno wpisać tylko na stronie Profilu Zaufanego.
function __ikw_onTrustedProfile() {
  return location.protocol === 'https:' && /(^|\.)pz\.gov\.pl$/.test(location.hostname);
}

// Angular zauważa wartość dopiero po zdarzeniu `input`.
function __ikw_type(input, value) {
  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, value);
  input.dispatchEvent(new Event('input', {bubbles:true}));
}

function __ikw_submit(input, selector) {
  const root = input.form || input.closest('[role="dialog"]') || document;
  const button = root.querySelector(selector);
  if (button && !button.disabled) button.click();
  else if (input.form) input.form.requestSubmit();
  else return {submitted:false};
  return {submitted:true};
}

const __ikw_login = () => document.querySelector('#username, input[formcontrolname="login"], input[name="login"]');
const __ikw_password = () => document.querySelector('#password, input[formcontrolname="password"], input[name="password"]');
const __ikw_sms = () => document.querySelector('input[data-testid="sms-code-input"], #smsInput');

const steps = {
login: __ikw_findAndClick,
// Co widać na stronie Profilu Zaufanego. `error` znaczy, że strona odrzuciła to, co wpisano.
trustedProfile: function() {
  if (!__ikw_onTrustedProfile()) return {page:'other'};
  const text = __ikw_text(document.body).toLowerCase();
  if (text.includes('nie masz ważnego profilu zaufanego')) return {page:'noProfile'};
  const error = /nieprawidł|błędn/.test(text);
  if (__ikw_sms()) return {page:'sms', error:error};
  if (__ikw_pageIsKnownError()) return {page:'expired'};
  return {page: __ikw_login() && __ikw_password() ? 'form' : 'other', error:error};
},
credentials: function(login, password) {
  if (!__ikw_onTrustedProfile() || !__ikw_login() || !__ikw_password()) return {submitted:false};
  __ikw_type(__ikw_login(), login);
  __ikw_type(__ikw_password(), password);
  return __ikw_submit(__ikw_password(), 'button[data-testid="login-confirm-btn"], button[aria-label="Zaloguj się"]');
},
smsCode: function(code) {
  if (!__ikw_onTrustedProfile() || !__ikw_sms()) return {submitted:false};
  __ikw_type(__ikw_sms(), code);
  return __ikw_submit(__ikw_sms(), 'button[data-testid="sms-code-submit-btn"], button[aria-label="Potwierdź"]');
},
contains: function(parts) {
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim().toLocaleLowerCase('pl-PL');
  const text = norm(document.body && (document.body.innerText || document.body.textContent));
  return parts.every(p => text.includes(norm(p)));
},
// Ostatnia kontrola przed utworzeniem rezerwacji: właściwy termin i dokładnie ten ośrodek.
summary: function(parts, wordName, known) {
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim().toLocaleLowerCase('pl-PL');
  const text = norm(document.body && (document.body.innerText || document.body.textContent));
  const wanted = norm(wordName);
  return parts.concat(wordName).every(p => text.includes(norm(p))) &&
    !known.map(norm).some(name => name !== wanted && name.includes(wanted) && text.includes(name));
},
radio: function(name, value) {
  const esc = (window.CSS && CSS.escape) ? CSS.escape : (s => String(s).replace(/["\\]/g, '\\$&'));
  const selector = 'input[type="radio"][name="' + esc(String(name)) + '"][value="' + esc(String(value)) + '"]';
  const radio = document.querySelector(selector);
  if (!radio) return {clicked:false, reason:'radio_not_found', selector:selector};
  if (radio.checked) return {clicked:true, reason:'already_checked', selector:selector};
  radio.click();
  radio.dispatchEvent(new Event('input', {bubbles:true}));
  radio.dispatchEvent(new Event('change', {bubbles:true}));
  return {clicked:true, reason:'native_radio', selector:selector, checked:radio.checked};
},
// `known` to nazwy wszystkich ośrodków. Nazwy bywają swoimi przedrostkami („DORD Jelenia Góra” i
// „DORD Jelenia Góra O/T Głogów”), więc o wyborze decyduje najdłuższa znana nazwa w tekście opcji.
word: function(wordName, known) {
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim().toLocaleLowerCase('pl-PL');
  const visible = el => !!(el && (el.offsetWidth || el.offsetHeight || el.getClientRects().length));
  const wanted = norm(wordName);
  const names = known.map(norm).concat(wanted).sort((a, b) => b.length - a.length);
  const option = Array.from(document.querySelectorAll(
    '[role="option"], mat-option, li, [class*="option"], [class*="Option"]'
  )).filter(visible)
    .map(el => ({el, text: norm(el.innerText || el.textContent)}))
    .filter(o => names.find(name => o.text.includes(name)) === wanted)
    .sort((a, b) => a.text.length - b.text.length)[0];
  if (option) {
    option.el.click();
    return {clicked:true, reason:'word_option'};
  }
  const input = document.querySelector('#word-input');
  if (!input || !visible(input)) return {clicked:false, reason:'word_input_not_found'};
  input.focus();
  input.click();
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
  setter.call(input, String(wordName || ''));
  input.dispatchEvent(new Event('input', {bubbles:true}));
  input.dispatchEvent(new Event('change', {bubbles:true}));
  return {clicked:false, reason:'word_search_typed'};
},
profile: function(profileNumber) {
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim();
  const visible = el => !!(el && (el.offsetWidth || el.offsetHeight || el.getClientRects().length));
  const wanted = String(profileNumber || '').trim();
  const selectedInput = document.querySelector('#profileNumber-input');
  if (selectedInput && visible(selectedInput)) {
    const current = norm(selectedInput.value);
    if (current === wanted || current.startsWith(wanted + ' ') || current.startsWith(wanted + '—')) {
      return {clicked:true, reason:'profile_already_selected', value:current};
    }
  }
  const options = Array.from(document.querySelectorAll(
    '[role="option"], li, [data-value], [class*="option"], [class*="Option"]'
  )).filter(visible);
  for (const opt of options) {
    const t = norm(opt.innerText || opt.textContent);
    if (t === wanted || t.startsWith(wanted + ' ') || t.startsWith(wanted + '—')) {
      opt.click();
      return {clicked:true, reason:'profile_option'};
    }
  }
  const profileInput = document.querySelector('#profileNumber-input');
  if (profileInput && visible(profileInput)) {
    profileInput.click();
    return {clicked:false, reason:'profile_dropdown_opened_by_id'};
  }
  const controls = Array.from(document.querySelectorAll(
    '[role="combobox"], [aria-haspopup="listbox"], input, button'
  )).filter(visible);
  for (const el of controls) {
    let node = el;
    for (let i = 0; node && i < 6; i++, node = node.parentElement) {
      const t = norm(node.innerText || node.textContent).toLocaleLowerCase('pl-PL');
      if (t.includes('numer profilu') && !t.includes('wybór numeru profilu i kategorii')) {
        el.click();
        return {clicked:false, reason:'profile_dropdown_opened'};
      }
    }
  }
  const containers = Array.from(document.querySelectorAll('div, fieldset')).filter(visible)
    .filter(el => norm(el.innerText || el.textContent).toLocaleLowerCase('pl-PL').includes('numer profilu'))
    .sort((a,b) => norm(a.innerText || a.textContent).length - norm(b.innerText || b.textContent).length);
  for (const box of containers) {
    const control = box.querySelector('[role="combobox"], [aria-haspopup="listbox"], input');
    if (control && visible(control)) {
      control.click();
      return {clicked:false, reason:'profile_dropdown_opened'};
    }
  }
  return {clicked:false, reason:'profile_control_not_found'};
},
onStep2: function() {
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim().toLocaleLowerCase('pl-PL');
  const onscreen = el => {
    if (!el) return false;
    const cs = getComputedStyle(el);
    if (cs.display === 'none' || cs.visibility === 'hidden' || Number(cs.opacity) === 0) return false;
    const r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0 && r.right > 0 && r.bottom > 0 &&
           r.left < window.innerWidth && r.top < window.innerHeight;
  };
  const start = document.querySelector('#startDate');
  if (!onscreen(start)) return false;
  const step2Header = document.querySelector('#cdk-stepper-0-label-1');
  const headerActive = !!step2Header && (
    document.activeElement === step2Header ||
    step2Header.getAttribute('aria-selected') === 'true' ||
    step2Header.getAttribute('aria-current') === 'step' ||
    step2Header.classList.contains('mat-step-header-selected')
  );
  if (headerActive) return true;
  const heading = Array.from(document.querySelectorAll('h1,h2,h3,h4,h5,h6,div,span,p'))
    .find(el => onscreen(el) && norm(el.innerText || el.textContent).includes('wybór terminu egzaminu dla'));
  return !!heading;
},
submitStep1: function() {
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim();
  const inActiveColumn = el => {
    if (!el) return false;
    const r=el.getBoundingClientRect();
    const cs=getComputedStyle(el);
    return cs.display!=='none' && cs.visibility!=='hidden' && Number(cs.opacity)!==0 &&
           r.width>0 && r.height>0 && r.right>0 && r.left<window.innerWidth;
  };
  const buttons = Array.from(document.querySelectorAll('button[type="submit"]'));
  const matches = buttons.filter(button => {
    if (!inActiveColumn(button)) return false;
    const label = button.querySelector('.mdc-button__label .desktop, span.desktop');
    return label && norm(label.textContent) === 'Zapisz i przejdź dalej';
  });
  if (matches.length !== 1) {
    return {submitted:false, reason:matches.length ? 'ambiguous_submit' : 'submit_not_found',
            matchCount:matches.length};
  }
  const button = matches[0];
  if (button.disabled || button.getAttribute('aria-disabled') === 'true') {
    return {submitted:false, reason:'submit_disabled'};
  }
  button.scrollIntoView({block:'center', inline:'nearest'});
  button.focus({preventScroll:true});
  button.click();
  return {submitted:true, reason:'focused_button_click'};
},
examType: function(value) {
  const radio = document.querySelector('input[type="radio"][value="' + CSS.escape(value) + '"]');
  if (!radio) return {clicked: false, reason: 'exam_type_not_found'};
  if (!radio.checked) {
    radio.click();
    radio.dispatchEvent(new Event('input', {bubbles: true}));
    radio.dispatchEvent(new Event('change', {bubbles: true}));
  }
  return {clicked: true, reason: 'exam_type_radio'};
},
dateOpen: function(dateStr) {
  var hs = document.querySelectorAll('mat-expansion-panel-header[role="button"]');
  for (var i = 0; i < hs.length; i++) {
    var h = hs[i], r = h.getBoundingClientRect();
    if ((h.textContent || '').trim() === dateStr &&
        r.width > 0 && r.height > 0 && r.right > 0 && r.left < window.innerWidth &&
        h.getAttribute('aria-expanded') === 'true') return true;
  }
  return false;
},
openDate: function(dateStr) {
  var headers = document.querySelectorAll('mat-expansion-panel-header[role="button"]');
  var matches = [];
  for (var i = 0; i < headers.length; i++) {
    var h = headers[i];
    if (__ikw_text(h) !== dateStr) continue;
    if (h.getAttribute('aria-disabled') === 'true') continue;
    var r = h.getBoundingClientRect();
    if (!(r.width > 0 && r.height > 0 && r.right > 0 && r.left < window.innerWidth)) continue;
    matches.push(h);
  }
  if (matches.length !== 1) {
    var out = __ikw_diagnostics(dateStr, '', matches[0] || null,
      matches.length ? 'ambiguous_date_header' : 'date_header_not_found');
    out.matchCount = matches.length;
    return out;
  }
  var h = matches[0];
  var out = __ikw_diagnostics(dateStr, __ikw_text(h), h, 'date_header_found');
  out.ariaExpandedBefore = h.getAttribute('aria-expanded');
  out.ariaControls = h.getAttribute('aria-controls');
  if (out.ariaExpandedBefore === 'true') { out.clicked = true; out.alreadyExpanded = true; return out; }
  h.scrollIntoView({block:'center', inline:'nearest'});
  h.click();
  out.clicked = true;
  return out;
},
selectSlot: function(dateStr, examLabel, timeStr, wantedCenter) {
  const maxGroupText = 4000, maxRowText = 300;
  const selector = 'button, a, [role="button"], [role="radio"], [role="row"], ' +
    'input[type="radio"], label, li, tr, section, article, div, span';
  function diag(reason, el, text) {
    var out = __ikw_diagnostics('select-slot', text || '', el || null, reason);
    out.slot_date = dateStr; out.slot_time = timeStr;
    return out;
  }
  function disjoint(a, b) { return !a.contains(b) && !b.contains(a); }
  function smallest(list) {
    var best = null;
    for (var i = 0; i < list.length; i++) {
      if (!best || __ikw_text(list[i]).length < __ikw_text(best).length) best = list[i];
    }
    return best;
  }
  var all = document.querySelectorAll(selector);
  var groups = [];
  for (var i = 0; i < all.length; i++) {
    var el = all[i];
    if (!__ikw_isVisible(el)) continue;
    var t = __ikw_text(el);
    if (!t || t.length > maxGroupText) continue;
    if (t.indexOf(dateStr) === -1 || t.indexOf(examLabel) === -1 || t.indexOf(timeStr) === -1) continue;
    groups.push(el);
  }
  if (!groups.length) return diag('date_group_not_found');
  var group = smallest(groups);
  for (var g = 0; g < groups.length; g++) {
    if (disjoint(groups[g], group)) return diag('ambiguous_date_group', group, __ikw_text(group));
  }
  var scoped = [group].concat(Array.prototype.slice.call(group.querySelectorAll(selector)));
  var rows = [];
  for (var j = 0; j < scoped.length; j++) {
    var row = scoped[j];
    if (!__ikw_isVisible(row)) continue;
    var rt_ = __ikw_text(row);
    if (!rt_ || rt_.length > maxRowText) continue;
    if (rt_.indexOf(examLabel) === -1 || rt_.indexOf(timeStr) === -1) continue;
    rows.push(row);
  }
  if (!rows.length) return diag('slot_row_not_found', group, '');
  var leafRows = [];
  for (var r = 0; r < rows.length; r++) {
    var hasMatchingDescendant = false;
    for (var q = 0; q < rows.length; q++) {
      if (q !== r && rows[r].contains(rows[q])) {
        hasMatchingDescendant = true;
        break;
      }
    }
    if (!hasMatchingDescendant) leafRows.push(rows[r]);
  }
  var ordered = leafRows.length ? leafRows : rows;
  ordered.sort(function(a, b) {
    if (a === b) return 0;
    var pos = a.compareDocumentPosition(b);
    if (pos & Node.DOCUMENT_POSITION_FOLLOWING) return -1;
    if (pos & Node.DOCUMENT_POSITION_PRECEDING) return 1;
    return 0;
  });
  var chosen = ordered[0];
  var verdict = __ikw_centerVerdict(__ikw_text(group), wantedCenter);
  if (verdict === 'conflict') return diag('center_conflict', chosen, __ikw_text(chosen));
  var clickable = __ikw_clickableAncestor(chosen);
  if (__ikw_isExcludedControl(chosen, clickable)) return diag('excluded_control', clickable, __ikw_text(chosen));
  var result = diag('clicked', clickable, __ikw_text(chosen));
  result.center_verdict = verdict;
  clickable.click();
  result.clicked = true;
  return result;
},
clickButton: function(text) {
  if (__ikw_pageIsKnownError()) return __ikw_diagnostics(text, '', null, 'known_error_page');
  var nodes = document.querySelectorAll(
    'button .mdc-button__label span, button span.desktop, button span, [role="button"] span'
  );
  var matches = [];
  for (var i = 0; i < nodes.length; i++) {
    var label = nodes[i];
    if (!__ikw_isVisible(label) || __ikw_text(label) !== text) continue;
    var button = label.closest('button, [role="button"]');
    if (!button || !__ikw_isVisible(button)) continue;
    if (button.disabled || button.getAttribute('aria-disabled') === 'true') continue;
    if (__ikw_isExcludedControl(label, button)) continue;
    if (matches.indexOf(button) === -1) matches.push(button);
  }
  if (!matches.length) return __ikw_diagnostics(text, '', null, 'not_found');
  if (matches.length !== 1) return __ikw_diagnostics(text, '', null, 'ambiguous_match');
  var result = __ikw_diagnostics(text, text, matches[0], 'clicked');
  matches[0].click();
  result.clicked = true;
  return result;
},
// Otwiera zmianę terminu dokładnie tej rezerwacji. Na liście są też anulowane i inne egzaminy, więc gdy nie pasuje
// dokładnie jedna, nic nie klikamy.
changeBooking: function(dateStr, examLabel) {
  const buttons = Array.from(document.querySelectorAll('button')).filter(button => {
    const label = button.querySelector('.mdc-button__label');
    if (!label || __ikw_text(label) !== 'Zmień termin' || !__ikw_isVisible(button)) return false;
    if (button.disabled || button.getAttribute('aria-disabled') === 'true') return false;
    let card = button;
    while (card && !__ikw_text(card).includes('Termin egzaminu:')) card = card.parentElement;
    if (!card) return false;
    const text = __ikw_text(card);
    return text.split('Termin egzaminu:').length === 2 && text.includes('Termin egzaminu: ' + dateStr) &&
      text.includes(examLabel) && !/anulowan/i.test(text);
  });
  if (buttons.length !== 1) return {clicked: false, reason: buttons.length ? 'ambiguous_booking' : 'booking_not_found'};
  buttons[0].click();
  return {clicked: true};
},
// Tylko przechodzi do listy wolnych terminów; rezerwacja się jeszcze nie zmienia.
confirmChange: function(dateStr, examLabel) {
  const dialogs = Array.from(document.querySelectorAll('mat-dialog-container, [role="dialog"]')).filter(el => {
    const text = __ikw_text(el);
    return text.includes('Czy na pewno chcesz zmienić datę rezerwacji') && text.includes(examLabel + ' z dnia: ' + dateStr);
  });
  const buttons = new Set(dialogs.flatMap(dialog => Array.from(dialog.querySelectorAll('button')))
    .filter(button => __ikw_text(button) === 'Zmień termin rezerwacji' && __ikw_isVisible(button) && !button.disabled));
  if (buttons.size !== 1) return {clicked: false, reason: 'change_button_not_found'};
  [...buttons][0].click();
  return {clicked: true};
},
createReservation: function(text) {
  if (__ikw_confirmMarker('get')) {
    return __ikw_diagnostics(text, '', null, 'already_clicked');
  }
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim();
  const inActiveColumn = el => {
    if (!el) return false;
    const r = el.getBoundingClientRect();
    const cs = getComputedStyle(el);
    return cs.display !== 'none' && cs.visibility !== 'hidden' && Number(cs.opacity) !== 0 &&
           r.width > 0 && r.height > 0 && r.right > 0 && r.left < window.innerWidth;
  };
  const buttons = Array.from(document.querySelectorAll('button[type="submit"]'));
  const matches = buttons.filter(button => {
    if (!inActiveColumn(button)) return false;
    if (button.disabled || button.getAttribute('aria-disabled') === 'true') return false;
    const label = button.querySelector('.mdc-button__label .desktop, span.desktop');
    return label && norm(label.textContent) === text;
  });
  if (matches.length !== 1) {
    const out = __ikw_diagnostics(text, '', matches[0] || null,
      matches.length ? 'ambiguous_final_submit' : 'final_submit_not_found');
    out.matchCount = matches.length;
    return out;
  }
  const button = matches[0];
  const out = __ikw_diagnostics(text, text, button, 'clicked');
  __ikw_confirmMarker('set');
  try {
    button.scrollIntoView({block:'center', inline:'nearest'});
    button.focus({preventScroll:true});
    button.click();
    out.clicked = true;
    return out;
  } catch (e) {
    __ikw_confirmMarker('clear');
    out.clicked = false;
    out.reason = 'final_click_exception';
    return out;
  }
},
createStatus: function() {
  const norm = s => String(s || '').replace(/\s+/g, ' ').trim();
  const visible = el => {
    if (!el) return false;
    const r = el.getBoundingClientRect(), cs = getComputedStyle(el);
    return cs.display !== 'none' && cs.visibility !== 'hidden' && Number(cs.opacity) !== 0 &&
           r.width > 0 && r.height > 0;
  };
  const body = norm(document.body && (document.body.innerText || document.body.textContent));
  const step5 = Array.from(document.querySelectorAll('mat-step-header, [role="tab"], .mat-step-header'))
    .some(el => visible(el) && /Potwierdzenie/i.test(norm(el.textContent)) &&
      (el.getAttribute('aria-selected') === 'true' || /mat-step-header-selected|mat-mdc-tab-active/.test(el.className || '')));
  if (step5 || (/Potwierdzenie/i.test(body) && !/Podsumowanie wstępnej rezerwacji/i.test(body)))
    return {status:'step5_reached', message:''};
  const resultSelectors = [
    '[role="alert"]', '.alert', '.mat-mdc-snack-bar-container',
    'mat-snack-bar-container', '.mat-mdc-simple-snack-bar',
    '.mat-snack-bar-container'
  ];
  const resultNodes = [];
  resultSelectors.forEach(sel => document.querySelectorAll(sel).forEach(el => {
    if (visible(el) && !resultNodes.includes(el)) resultNodes.push(el);
  }));
  const looksLikeCreateResult = text =>
    /rezerwacj|nie powiod|nie uda|b(?:łą|l)d|error|odrzu|PKK|WORD|płatno|platno/i.test(text);
  const resultMessages = resultNodes
    .map(el => norm(el.innerText || el.textContent))
    .filter(text => text && looksLikeCreateResult(text));
  if (resultMessages.length)
    return {status:'portal_message', message:resultMessages.join(' | ')};
  const candidates = Array.from(document.querySelectorAll('div, section, aside, p, span'))
    .filter(visible)
    .map(el => norm(el.innerText || el.textContent))
    .filter(text => text && text.length <= 1200 && looksLikeCreateResult(text))
    .filter(text => !/USTAWIENIA PLIKÓW COOKIE/i.test(text));
  candidates.sort((a, b) => a.length - b.length);
  if (candidates.length)
    return {status:'portal_message', message:candidates[0]};
  const dialogSelectors = [
    '[role="alertdialog"]', '[role="dialog"]', '[aria-modal="true"]',
    'mat-dialog-container', '.mat-mdc-dialog-container'
  ];
  const dialogMessages = [];
  dialogSelectors.forEach(sel => document.querySelectorAll(sel).forEach(el => {
    if (!visible(el)) return;
    const text = norm(el.innerText || el.textContent);
    if (text && !/USTAWIENIA PLIKÓW COOKIE/i.test(text) && looksLikeCreateResult(text))
      dialogMessages.push(text);
  }));
  if (dialogMessages.length)
    return {status:'portal_message', message:dialogMessages.join(' | ')};
  return {status:'pending', message:''};
},
paymentText: function() {
  const body = String(document.body && (document.body.innerText || document.body.textContent) || '')
    .replace(/\s+/g, ' ');
  const re = /(?:op[łl]a[cć]|p[łl]atno|zap[łl]a[cć])[^!?]{0,160}/gi;
  const out = [];
  let m;
  while ((m = re.exec(body)) && out.length < 5) {
    if (/\d{1,2}:\d{2}|\d+\s*min/i.test(m[0])) out.push(m[0].slice(0, 200));
  }
  return out;
},
};

const result = steps[step](...args);
if (typeof result === 'boolean') return {ok: result};
if (Array.isArray(result)) return {ok: result.length > 0, items: result};
if (step === 'createStatus') return {...result, ok: result.status !== 'pending'};
return {...result, ok: !!(result.clicked || result.submitted)};
