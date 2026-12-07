// Approved templates. The public site and the admin preview both use this file,
// so every article, old or new, always gets the same design.
import anchos from './anchos.json';

export const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const MESES = 'enero febrero marzo abril mayo junio julio agosto septiembre octubre noviembre diciembre'.split(' ');
export const fechaLarga = (d) => { const [y, m, x] = String(d).split('-'); return `${+x} de ${MESES[+m - 1]} de ${y}`; };
export const slugify = (s) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 80).replace(/-+$/, '') || 'articulo';
const ancho = (t, f) => [...t].reduce((n, c) => n + (anchos[f][c] ?? 0.6), 0);
const palabras = (t) => t.trim().split(/\s+/).filter(Boolean);
const num = (v, d) => (Number.isFinite(+v) ? +v : d);

/** Blog title: first words in capitals, last word(s) handwritten. `corte` = index of the first handwritten word. */
export function partirTitulo(titulo, corte) {
  const p = palabras(titulo);
  if (p.length < 2) return ['', p.join(' ')];
  let k = Number.isInteger(corte) && corte >= 0 && corte < p.length ? corte : p.length - 1;
  if (!Number.isInteger(corte)) while (k > 1 && p.slice(k).join('').length < 4) k--;
  return [p.slice(0, k).join(' '), p.slice(k).join(' ')];
}
/** Article cover title: first words handwritten, the rest in capitals. */
const NEXOS = new Set('de del que y e o u en a al con para por sin sobre como cuando donde hasta desde'.split(' '));
export function partirPortada(titulo) {
  const p = palabras(titulo);
  if (p.length < 2) return [p.join(' '), ''];
  let k = p.findIndex((w, i) => i < 4 && i < p.length - 1 && /[,:;]$/.test(w)) + 1;
  if (!k) k = p.findIndex((w, i) => i >= 2 && NEXOS.has(w.toLowerCase()));
  if (k < 1) k = Math.ceil(p.length / 2);
  return [p.slice(0, k).join(' '), p.slice(k).join(' ')];
}

const urlOk = (u) => /^(https?:\/\/|\/(?!\/)|blob:)/.test(u || '');
export function foto(f, { sizes = '100vw', pronto = false } = {}) {
  if (!f || !urlOk(f.url)) return '<span class="sinfoto"></span>';
  const chica = urlOk(f.chica) ? f.chica : f.url, w = num(f.w, 1600), h = num(f.h, 1000);
  const set = w > 800 && chica !== f.url ? ` srcset="${esc(chica)} 800w,${esc(f.url)} ${w}w" sizes="${sizes}"` : '';
  return `<img src="${esc(set ? f.url : chica)}"${set} width="${w}" height="${h}" alt="${esc(f.alt)}" style="object-position:${num(f.x, 50)}% ${num(f.y, 40)}%"${pronto ? ' fetchpriority="high"' : ' loading="lazy" decoding="async"'}>`;
}

/** One article on the Blog page (approved reference 02). */
export function entrada(a, { url = `/blog/${a.slug}`, pronto = false } = {}) {
  const [c, s] = partirTitulo(a.titulo, a.corte), F = a.fotos || {};
  const w1 = ancho(c.toUpperCase(), 'g') + 0.168 * c.length, dos = !!c && 318 / w1 < 17;
  const ws1 = ancho(s, 'o') || 1, fs = Math.min(dos ? 92 : 104, (dos ? 340 : 365) / ws1), ws = ws1 * fs;
  const fc = !c ? 20 : dos ? Math.max(12.5, Math.min(18, 552 / w1)) : Math.min(24, 318 / w1);
  const n = (v) => +v.toFixed(1), op = { pronto };
  return `<article class="entrada">
<h2 class="titulo"><a href="${esc(url)}"><img class="rayos" style="--r:${n(fs * 0.86)}" src="/img/rayos.svg" width="208" height="225" alt=""><span class="tc" style="--f:${n(fc)}">${esc(c)}</span> <span class="ts" style="--f:${n(fs)}">${esc(s)}</span><img class="trazo" style="--x:${n(Math.max(24, ws * 0.3))};--w:${n(Math.max(150, ws * 0.66))}" src="/img/trazo.svg" width="1216" height="89" alt=""></a></h2>
<div class="foto fa">${foto(F.izq, { ...op, sizes: '(max-width:820px) 92vw,38vw' })}</div>
<div class="foto fb">${foto(F.centro, { ...op, sizes: '(max-width:820px) 50vw,25vw' })}</div>
<div class="foto fc">${foto(F.der, { ...op, sizes: '(max-width:820px) 50vw,24vw' })}</div>
<div class="corto"><p>${esc(a.corto)}${a.corto_negritas ? ` <strong><em>${esc(a.corto_negritas)}</em></strong>` : ''}</p>
<a class="leer" href="${esc(url)}" aria-label="Leer más: ${esc(a.titulo)}">Leer más</a></div>
</article>`;
}

/** Splits clean HTML into its top-level blocks. */
export function bloques(h) {
  const out = [], re = /<(\/?)([a-z][a-z0-9]*)\b[^>]*>/gi; let prof = 0, ini = 0, m;
  while ((m = re.exec(h))) {
    const vacio = /^(br|img|hr)$/i.test(m[2]);
    if (!m[1] && prof === 0) ini = m.index;
    if (m[1]) prof--; else if (!vacio) prof++;
    if (prof === 0 && (m[1] || vacio)) out.push(h.slice(ini, re.lastIndex));
    if (prof < 0) prof = 0;
  }
  return out;
}
const atr = (t, a) => +(new RegExp(`${a}="(\\d+)"`).exec(t)?.[1] || 0);
/** Article text. The 3 photos of the article are spread through it, unless she already placed them by hand. */
export function cuerpoConFotos(a, html) {
  let b = bloques(html || '').filter((x) => !/^<p>(\s|<br\s*\/?>)*<\/p>$/i.test(x));
  const F = a.fotos || {}, libres = [['izq', 'ancha'], ['centro', 'vertical'], ['der', 'ancha']].filter(([k]) => F[k] && urlOk(F[k].url) && F[k].url !== (F.portada || F.izq)?.url && !html.includes(`src="${F[k].url}"`));
  b = b.map((x) => /^<img\b/i.test(x) ? `<figure${atr(x, 'height') > atr(x, 'width') ? ' class="vertical libre"' : ''}>${x.replace(/^<img\b/i, '<img loading="lazy" decoding="async"')}</figure>` : x);
  const total = b.length;
  if (total >= 4) libres.map(([k, c], i) => [Math.round(total * [0.18, 0.46, 0.74][i]), k, c]).reverse().forEach(([pos, k, c]) => {
    while (pos < b.length && (/^<(figure|h2|h3)/.test(b[pos - 1]) || /^<figure/.test(b[pos]))) pos++;
    if (pos < b.length) b.splice(pos, 0, `<figure class="${c}">${foto(F[k], { sizes: c === 'vertical' ? '(max-width:560px) 78vw,380px' : '(max-width:760px) 92vw,740px' })}</figure>`);
  });
  return b.join('\n');
}

/** Full article page (approved reference 01 + reading column). */
export function articulo(a, html) {
  const [h1, h2] = partirPortada(a.titulo), F = a.fotos || {}, P = F.portada || F.izq;
  const fs = Math.min(78, 400 / (ancho(h1, 'o') || 1));
  return `<article>
<header class="hero${P?.sin_degradado ? ' con' : ''}">
${foto(P, { sizes: '100vw', pronto: true })}
<div class="htxt">
<h1><span class="hs" style="--f:${fs.toFixed(1)}">${esc(h1)}</span> <span class="hc">${esc(h2)}</span></h1>
<p>${a.bajada ? esc(a.bajada) + ' ' : ''}<strong><time datetime="${esc(a.publicado_en)}">${esc(fechaLarga(a.publicado_en))}</time></strong></p>
<a class="hb" href="#texto">Leer más</a>
</div>
</header>
<div class="texto" id="texto">
${cuerpoConFotos(a, html)}
</div>
</article>`;
}

export const textoPlano = (h) => (h || '').replace(/<\/(p|h\d|li|blockquote)>|<br\s*\/?>/gi, ' ').replace(/<[^>]+>/g, '').replace(/&nbsp;/g, ' ').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();
/** Short text for the Blog page: the first lines of the article, with the last phrase in bold as in the design. */
export function extracto(html) {
  const ps = palabras(bloques(html || '').map(textoPlano).filter(Boolean).map((x) => (/[.!?…:,;]$/.test(x) || /[.!?…]["”’)]$/.test(x) ? x : x + '.')).join(' ')); let fin = 0;
  for (let i = 0; i < Math.min(ps.length, 56); i++) if (/[.!?…]["”’)]?$/.test(ps[i]) && i + 1 >= 26) fin = i + 1;
  const corta = !fin && ps.length > 46; if (!fin) fin = Math.min(ps.length, 46);
  const t = ps.slice(0, fin); if (corta) t[fin - 1] = t[fin - 1].replace(/[,;:.]$/, '') + '…';
  let k = 0;
  for (let i = t.length - 5; i >= t.length - 17 && i > 5; i--) if (/[,.;:!?…]["”’)]?$/.test(t[i - 1])) k = i;
  return k ? { corto: t.slice(0, k).join(' '), corto_negritas: t.slice(k).join(' ') } : { corto: t.join(' '), corto_negritas: '' };
}
