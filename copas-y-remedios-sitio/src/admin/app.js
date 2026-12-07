import { createClient } from '@supabase/supabase-js';
import { Editor } from '@tiptap/core';
import StarterKit from '@tiptap/starter-kit';
import Image from '@tiptap/extension-image';
import Placeholder from '@tiptap/extension-placeholder';
import { esc, entrada, articulo, partirTitulo, extracto, slugify, fechaLarga, textoPlano } from '../lib/plantillas.js';

import { SUPABASE_URL as URL_SB, SUPABASE_KEY as KEY } from '../lib/config.js';
const raiz = document.getElementById('admin');
const $ = (s, e = raiz) => e.querySelector(s), $$ = (s, e = raiz) => [...e.querySelectorAll(s)];
const hoy = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Mexico_City' }).format(new Date());
const sb = URL_SB && KEY ? createClient(URL_SB, KEY) : null;
let art = null, editor = null, sucio = false, recuperando = false, subiendo = 0;

/* ---------- helpers ---------- */
const mensaje = (e) => {
  const t = `${e?.message || e || ''}`;
  if (/Invalid login/i.test(t)) return 'El correo o la contraseña no son correctos.';
  if (/Email not confirmed/i.test(t)) return 'Falta confirmar este correo en Supabase.';
  if (/rate limit|too many/i.test(t)) return 'Demasiados intentos. Espera unos minutos y vuelve a probar.';
  if (/at least \d+ char|weak/i.test(t)) return 'La contraseña es muy corta o muy fácil. Usa al menos 10 caracteres.';
  if (/should be different/i.test(t)) return 'La contraseña nueva debe ser distinta a la anterior.';
  if (/JWT|expired|not authenticated/i.test(t)) return 'Tu sesión terminó. Copia tu texto, vuelve a entrar y guarda de nuevo.';
  if (/schema cache|does not exist/i.test(t)) return 'Esta parte todavía se está instalando.';
  if (/row-level security|permission denied|violates/i.test(t)) return 'Tu cuenta no tiene permiso para hacer esto.';
  if (/fetch|network|load failed/i.test(t)) return 'No hay conexión con el servidor. Revisa tu internet e intenta de nuevo.';
  return 'Algo salió mal: ' + t;
};
function aviso(t, mal = false) {
  let a = document.getElementById('a-aviso');
  if (!a) { a = document.createElement('div'); a.id = 'a-aviso'; a.setAttribute('role', 'status'); a.popover = 'manual'; document.body.append(a); }
  a.textContent = t; a.className = mal ? 'mal' : ''; try { a.hidePopover(); } catch {} a.showPopover();
  clearTimeout(aviso.t); aviso.t = setTimeout(() => { try { a.hidePopover(); } catch {} }, mal ? 7000 : 3500);
}
function preguntar(titulo, texto, si, { peligro = false, casilla = '' } = {}) {
  return new Promise((ok) => {
    const d = document.createElement('dialog'); d.className = 'a-dialogo';
    d.innerHTML = `<h2>${esc(titulo)}</h2><p>${esc(texto)}</p>${casilla ? `<label class="a-check"><input type="checkbox" checked> ${esc(casilla)}</label>` : ''}<div class="a-fila"><button class="a-b2" value="no">Cancelar</button><button class="a-b ${peligro ? 'rojo' : ''}" value="si">${esc(si)}</button></div>`;
    d.addEventListener('click', (e) => { const b = e.target.closest('button'); if (b) d.close(b.value); });
    d.addEventListener('close', () => { const marcada = d.querySelector('input')?.checked; d.remove(); ok(d.returnValue === 'si' && (casilla ? { marcada } : true)); });
    document.body.append(d); d.showModal();
  });
}
async function ocupado(b, txt, fn) {
  const t = b.textContent; b.disabled = true; b.textContent = txt;
  try { return await fn(); } catch (e) { console.error(e); aviso(mensaje(e), true); } finally { b.disabled = false; if (b.textContent === txt) b.textContent = t; }
}
const barra = (extra = '<button data-lista>Artículos</button><button data-sus>Suscriptores</button>') => `<header class="a-barra"><a href="/admin" class="a-logo"><img src="/img/logo-crema.svg" width="2334" height="446" alt="Copas y Remedios"></a><nav>${extra}<a href="/blog" target="_blank">Ver el sitio</a><button data-salir>Salir</button></nav></header>`;
const cerrarEditor = () => { editor?.destroy(); editor = null; };

/* ---------- session screens ---------- */
function pantalla(html) { const v = document.getElementById('a-aviso'); if (v?.classList.contains('mal')) try { v.hidePopover(); } catch {} cerrarEditor(); sucio = false; raiz.innerHTML = html; scrollTo(0, 0); }
function login() {
  pantalla(`<main class="a-login"><img src="/img/logo-oliva.svg" width="2334" height="446" alt="Copas y Remedios">
<form id="f-login"><h1>Entrar</h1><label>Correo<input type="email" name="correo" autocomplete="username" required></label><label>Contraseña<input type="password" name="clave" autocomplete="current-password" required></label>
<button class="a-b">Entrar</button><button type="button" class="a-liga" data-olvide>Olvidé mi contraseña</button></form></main>`);
  $('#f-login').onsubmit = (e) => {
    e.preventDefault(); const f = e.target;
    ocupado($('.a-b', f), 'Entrando…', async () => {
      const { error } = await sb.auth.signInWithPassword({ email: f.correo.value.trim(), password: f.clave.value });
      if (error) throw error; await entrar();
    });
  };
  $('[data-olvide]').onclick = (e) => {
    const c = $('[name=correo]').value.trim(); if (!c) return aviso('Escribe primero tu correo.', true);
    ocupado(e.target, 'Enviando…', async () => {
      const { error } = await sb.auth.resetPasswordForEmail(c, { redirectTo: location.origin + '/admin' });
      if (error) throw error; aviso('Si ese correo tiene acceso, te llegará un mensaje para crear otra contraseña.');
    });
  };
}
function claveNueva() {
  pantalla(`<main class="a-login"><img src="/img/logo-oliva.svg" width="2334" height="446" alt="Copas y Remedios"><form id="f-clave"><h1>Crea tu contraseña</h1><label>Contraseña nueva<input type="password" name="clave" minlength="10" autocomplete="new-password" required></label><p class="a-nota">Mínimo 10 caracteres.</p><button class="a-b">Guardar contraseña</button></form></main>`);
  $('#f-clave').onsubmit = (e) => {
    e.preventDefault();
    ocupado($('.a-b'), 'Guardando…', async () => {
      const { error } = await sb.auth.updateUser({ password: e.target.clave.value }); if (error) throw error;
      recuperando = false; history.replaceState(null, '', '/admin'); aviso('Contraseña guardada.'); await entrar();
    });
  };
}
async function entrar() {
  const { data, error } = await sb.rpc('es_editora');
  if (error) throw error;
  if (!data) { pantalla(`${barra()}<main class="a-cont"><div class="a-caja"><h1>Esta cuenta aún no puede publicar</h1><p>Pide a Kometa que le dé permiso y vuelve a entrar.</p></div></main>`); return; }
  await lista();
}

/* ---------- list ---------- */
const etiqueta = (a) => a.estado !== 'publicado' ? ['borrador', 'Borrador'] : a.publicado_en > hoy() ? ['programado', 'Programado'] : ['publicado', 'Publicado'];
async function lista() {
  pantalla(`${barra()}<main class="a-cont"><p class="a-espera">Cargando tus artículos…</p></main>`);
  const { data, error } = await sb.from('articulos').select('id,slug,titulo,estado,publicado_en,fotos,avisar,aviso_en,aviso_total').order('publicado_en', { ascending: false }).order('creado_en', { ascending: false });
  if (error) { $('.a-cont').innerHTML = `<div class="a-caja"><h1>No se pudieron cargar los artículos</h1><p>${esc(mensaje(error))}</p><button class="a-b" data-lista>Intentar de nuevo</button></div>`; return; }
  $('.a-cont').innerHTML = `<div class="a-cabeza"><h1>Tus artículos</h1><button class="a-b" data-nuevo>Nuevo artículo</button></div>
${data.length ? `<ul class="a-lista">${data.map((a) => { const [c, t] = etiqueta(a), f = a.fotos?.centro || a.fotos?.izq; return `<li>
<button class="a-item" data-editar="${a.id}"><span class="a-mini">${f?.url ? `<img src="${esc(f.chica || f.url)}" alt="" loading="lazy">` : ''}</span><span class="a-tit"><strong>${esc(a.titulo)}</strong><small>${esc(fechaLarga(a.publicado_en))}${a.aviso_en && a.avisar && a.aviso_total ? ` · Aviso por correo a ${a.aviso_total} ${a.aviso_total === 1 ? 'persona' : 'personas'}` : ''}</small></span><span class="a-est ${c}">${t}</span></button>
<span class="a-acc"><button data-editar="${a.id}">Editar</button>${c === 'publicado' ? `<a href="/blog/${esc(a.slug)}" target="_blank">Ver</a>` : ''}<button data-borrar="${a.id}" data-t="${esc(a.titulo)}">Eliminar</button></span></li>`; }).join('')}</ul>` : '<div class="a-caja"><h1>Carga tus 7 artículos</h1><p>Los textos y fotos de Substack ya están listos. Este paso se hace una sola vez y no envía ningún correo.</p><div><button class="a-b" data-cargar>Cargar mis 7 artículos</button></div></div>'}`;
}
let subs = [];
const ESTADOS = { activo: ['publicado', 'Activo'], baja: ['borrador', 'Canceló'], rebote: ['programado', 'Correo no existe'] };
async function suscriptores() {
  pantalla(`${barra()}<main class="a-cont"><p class="a-espera">Cargando tus suscriptores…</p></main>`);
  subs = [];
  for (let i = 0; ; i += 1000) {
    const { data, error } = await sb.from('suscriptores').select('id,email,estado,creado_en').order('creado_en', { ascending: false }).range(i, i + 999);
    if (error) { $('.a-cont').innerHTML = `<div class="a-caja"><h1>No se pudo cargar la lista</h1><p>${esc(mensaje(error))}</p><button class="a-b" data-sus>Intentar de nuevo</button></div>`; return; }
    subs.push(...data); if (data.length < 1000) break;
  }
  const n = subs.filter((s) => s.estado === 'activo').length;
  $('.a-cont').innerHTML = `<div class="a-cabeza"><h1>${n} ${n === 1 ? 'suscriptor' : 'suscriptores'}</h1>${subs.length ? '<button class="a-b2" data-csv>Descargar lista</button>' : ''}</div>
${subs.length ? `<ul class="a-lista a-subs">${subs.map((s) => { const [c, t] = ESTADOS[s.estado]; return `<li><span class="a-tit"><strong>${esc(s.email)}</strong><small>${esc(fechaLarga(s.creado_en.slice(0, 10)))}</small></span><span class="a-est ${c}">${t}</span><span class="a-acc"><button data-quita="${s.id}" data-t="${esc(s.email)}">Eliminar</button></span></li>`; }).join('')}</ul>` : '<div class="a-caja"><p>Aún no hay suscriptores. Aparecerán aquí cuando alguien deje su correo en la página Suscríbete.</p></div>'}`;
}
async function quitarSub(id, t) {
  if (!(await preguntar('¿Eliminar este suscriptor?', `${t} dejará de recibir tus avisos y se borrará de la lista.`, 'Sí, eliminar', { peligro: true }))) return;
  const { error } = await sb.from('suscriptores').delete().eq('id', id);
  if (error) return aviso(mensaje(error), true);
  aviso('Suscriptor eliminado.'); suscriptores();
}
function bajarCsv() {
  const q = (v) => `"${String(v).replace(/^[=+\-@]/, "'$&").replace(/"/g, '""')}"`, f = ['Correo,Estado,Fecha', ...subs.map((s) => [s.email, ESTADOS[s.estado][1], s.creado_en.slice(0, 10)].map(q).join(','))].join('\r\n');
  const l = document.createElement('a'); l.href = URL.createObjectURL(new Blob(['\ufeff' + f], { type: 'text/csv;charset=utf-8' })); l.download = `suscriptores-${hoy()}.csv`; l.click(); setTimeout(() => URL.revokeObjectURL(l.href), 2000);
}
async function cargar(b) {
  await ocupado(b, 'Cargando…', async () => {
    const r = await fetch('/articulos-iniciales.json'); if (!r.ok) throw new Error('No se encontraron los artículos.');
    const filas = (await r.json()).reverse().map(({ slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, corto_manual, fotos, estado, publicado_en }) => ({ slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, corto_manual, fotos, estado, publicado_en, avisar: false }));
    const { error } = await sb.from('articulos').upsert(filas, { onConflict: 'slug', ignoreDuplicates: true }); if (error) throw error;
    aviso('Tus artículos ya están en el panel.'); await lista();
  });
}
async function borrar(id, t) {
  if (!(await preguntar('¿Eliminar este artículo?', `«${t}» desaparecerá del blog y no se podrá recuperar.`, 'Sí, eliminar', { peligro: true }))) return;
  const { error } = await sb.from('articulos').delete().eq('id', id);
  if (error) return aviso(mensaje(error), true);
  aviso('Artículo eliminado.'); lista();
}

/* ---------- editor ---------- */
const RANURAS = [['izq', 'Foto izquierda', 'Horizontal. En el blog sale en blanco y negro.', 377 / 217], ['centro', 'Foto del centro', 'Vertical.', 190 / 392], ['der', 'Foto derecha', 'Horizontal.', 233 / 144], ['portada', 'Portada del artículo', 'Opcional. Si la dejas vacía se usa la foto izquierda.', 1009 / 488]];
const vacio = () => ({ id: null, slug: '', titulo: '', corte: null, bajada: '', cuerpo: '', corto: '', corto_negritas: '', corto_manual: false, fotos: {}, estado: 'borrador', publicado_en: hoy() });

async function abrir(id) {
  let a = vacio();
  if (id) { const { data, error } = await sb.from('articulos').select('*').eq('id', id).single(); if (error) return aviso(mensaje(error), true); a = data; }
  art = { ...a, fotos: structuredClone(a.fotos || {}) };
  pantalla(`${barra('<button data-volver>← Artículos</button>')}
<form class="a-edit" id="f-art" autocomplete="off">
<div class="a-herr"><span class="a-est"></span><span class="a-hueco"></span><button type="button" class="a-b2" data-vista>Vista previa</button><button type="button" class="a-b2" data-guardar="borrador"></button><button type="button" class="a-b" data-guardar="publicado"></button></div>
<section><label class="a-grande">Título<input name="titulo" maxlength="140" placeholder="Escribe el título" value="${esc(art.titulo)}"></label>
<div class="a-corte" hidden><span>Toca la palabra donde empieza la letra manuscrita:</span><div class="a-chips"></div></div>
<div class="a-dos"><label>Frase bajo el título <i>(opcional)</i><input name="bajada" maxlength="250" value="${esc(art.bajada)}"></label><label>Fecha<input type="date" name="publicado_en" required value="${esc(art.publicado_en)}"></label></div></section>
<section><h2>Texto del artículo</h2><div class="a-editor"><div class="a-tool" role="toolbar" aria-label="Formato">
<button type="button" data-f="bold" title="Negritas"><b>N</b></button><button type="button" data-f="italic" title="Cursiva"><i>C</i></button><button type="button" data-f="h2">Subtítulo</button><button type="button" data-f="quote">Cita</button><button type="button" data-f="ul">Lista</button><button type="button" data-f="link">Enlace</button><button type="button" data-f="img">Foto</button><span class="a-hueco"></span><button type="button" data-f="undo" title="Deshacer" aria-label="Deshacer">↺</button><button type="button" data-f="redo" title="Rehacer" aria-label="Rehacer">↻</button></div><div id="a-texto" class="texto"></div></div></section>
<section><h2>Fotos</h2><p class="a-nota">Arrastra cada foto dentro de su marco para elegir qué parte se ve. Las 3 primeras salen en el blog y también dentro del artículo.</p><div class="a-fotos">${RANURAS.map(([k, t, n, r]) => `<div class="a-ran" data-k="${k}"><strong>${t}</strong><div class="a-marco" style="aspect-ratio:${r.toFixed(4)}"></div><small>${n}</small><div class="a-btns"></div></div>`).join('')}</div></section>
<section><h2>Así se verá en el blog</h2><div class="a-previa"><div class="a-lienzo papel"></div></div>
<label class="a-check"><input type="checkbox" name="corto_manual" ${art.corto_manual ? 'checked' : ''}> Quiero escribir yo el texto corto</label>
<div class="a-dos a-corto" hidden><label>Texto corto<textarea name="corto" rows="4" maxlength="600">${esc(art.corto)}</textarea></label><label>Frase final en negritas <i>(opcional)</i><textarea name="corto_negritas" rows="4" maxlength="250">${esc(art.corto_negritas)}</textarea></label></div></section>
</form><input type="file" id="a-archivo" accept="image/*" hidden>`);
  editor = new Editor({
    element: $('#a-texto'), content: art.cuerpo,
    extensions: [StarterKit.configure({ heading: { levels: [2, 3] }, codeBlock: false, code: false, link: { openOnClick: false, autolink: true, defaultProtocol: 'https' } }), Image.configure({ allowBase64: false }), Placeholder.configure({ placeholder: 'Escribe aquí, o pega tu texto…' })],
    editorProps: { attributes: { 'aria-label': 'Texto del artículo', lang: 'es-MX', spellcheck: 'true' } },
    onUpdate: () => { cambio(); pintarPrevia(); }, onTransaction: () => botones(),
  });
  RANURAS.forEach(([k]) => pintarFoto(k)); estado(); chips(); pintarPrevia(); sucio = false;
  if (!id) $('[name=titulo]').focus();
}
const cambio = () => { sucio = true; };
function estado() {
  const [c, t] = art.id ? etiqueta(art) : ['borrador', 'Nuevo'], pub = art.id && art.estado === 'publicado', e = $('.a-herr .a-est');
  e.className = 'a-est ' + c; e.textContent = t;
  $('[data-guardar=borrador]').textContent = pub ? 'Quitar del blog' : 'Guardar borrador';
  $('[data-guardar=publicado]').textContent = pub ? 'Guardar cambios' : 'Publicar';
}
function leer() {
  const f = $('#f-art'), cuerpo = editor.getHTML(), manual = f.corto_manual.checked;
  const auto = extracto(cuerpo);
  return { ...art, titulo: f.titulo.value.trim().replace(/\s+/g, ' '), bajada: f.bajada.value.trim(), publicado_en: f.publicado_en.value || hoy(), cuerpo, corto_manual: manual, corto: manual ? f.corto.value.trim() : auto.corto, corto_negritas: manual ? f.corto_negritas.value.trim() : auto.corto_negritas };
}
function chips() {
  const t = $('[name=titulo]').value.trim(), p = t.split(/\s+/).filter(Boolean), c = $('.a-corte'); c.hidden = p.length < 2;
  if (p.length < 2) return; const [a] = partirTitulo(t, art.corte), k = a ? a.split(/\s+/).length : 0;
  $('.a-chips').innerHTML = p.map((w, i) => `<button type="button" data-corte="${i}" class="${i >= k ? 'mano' : ''}" aria-pressed="${i >= k}" ${i === 0 ? 'disabled' : ''}>${esc(w)}</button>`).join('');
}
let tPrevia;
function pintarPrevia() {
  clearTimeout(tPrevia); tPrevia = setTimeout(() => {
    if (!editor) return; const a = leer(), L = $('.a-lienzo'), caja = $('.a-previa');
    $('.a-corto').hidden = !a.corto_manual;
    L.innerHTML = entrada({ ...a, titulo: a.titulo || 'Título del artículo' }, { url: '#' });
    $$('a', L).forEach((x) => { x.tabIndex = -1; x.onclick = (e) => e.preventDefault(); });
    const movil = innerWidth <= 820, base = movil ? caja.clientWidth : 1009, z = caja.clientWidth / base;
    L.style.width = base + 'px'; L.style.transform = `scale(${z})`; caja.style.height = L.offsetHeight * z + 'px';
  }, 160);
}
addEventListener('resize', () => editor && pintarPrevia());
function botones() {
  if (!editor) return; const on = { bold: 'bold', italic: 'italic', quote: 'blockquote', ul: 'bulletList', link: 'link' };
  $$('.a-tool [data-f]').forEach((b) => b.classList.toggle('on', b.dataset.f === 'h2' ? editor.isActive('heading') : !!on[b.dataset.f] && editor.isActive(on[b.dataset.f])));
}
function formato(f) {
  const c = editor.chain().focus();
  if (f === 'bold') c.toggleBold().run(); else if (f === 'italic') c.toggleItalic().run(); else if (f === 'h2') c.toggleHeading({ level: 2 }).run();
  else if (f === 'quote') c.toggleBlockquote().run(); else if (f === 'ul') c.toggleBulletList().run(); else if (f === 'undo') c.undo().run(); else if (f === 'redo') c.redo().run();
  else if (f === 'img') elegir('texto'); else if (f === 'link') enlace();
}
function enlace() {
  const previo = editor.getAttributes('link').href || '';
  if (editor.state.selection.empty && !previo) return aviso('Primero selecciona las palabras que llevarán el enlace.', true);
  const d = document.createElement('dialog'); d.className = 'a-dialogo';
  d.innerHTML = `<form method="dialog"><h2>Enlace</h2><label>Dirección<input name="u" type="text" inputmode="url" placeholder="https://" value="${esc(previo)}"></label><div class="a-fila"><button class="a-b2" value="no">${previo ? 'Quitar enlace' : 'Cancelar'}</button><button class="a-b" value="si">Guardar</button></div></form>`;
  d.addEventListener('close', () => {
    let u = $('[name=u]', d).value.trim(); d.remove(); const c = editor.chain().focus().extendMarkRange('link');
    if (d.returnValue === 'si' && u) { if (!/^(https?:|mailto:|tel:)/i.test(u)) u = 'https://' + u; c.setLink({ href: u }).run(); } else if (d.returnValue === 'no' && previo) c.unsetLink().run();
  });
  document.body.append(d); d.showModal(); $('.a-b', d).type = 'submit';
  $('[name=u]', d).addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); d.close('si'); } });
}

/* ---------- photos ---------- */
let destino = null;
function elegir(k) { destino = k; const i = $('#a-archivo'); i.value = ''; i.click(); }
async function achicar(archivo, max, q) {
  let bmp; try { bmp = await createImageBitmap(archivo, { imageOrientation: 'from-image' }); } catch { throw new Error('FOTO'); }
  const z = Math.min(1, max / Math.max(bmp.width, bmp.height * 0.75)), w = Math.round(bmp.width * z), h = Math.round(bmp.height * z);
  const c = document.createElement('canvas'); c.width = w; c.height = h; const x = c.getContext('2d'); x.imageSmoothingQuality = 'high'; x.fillStyle = '#fff'; x.fillRect(0, 0, w, h); x.drawImage(bmp, 0, 0, w, h); bmp.close();
  let b = await new Promise((r) => c.toBlob(r, 'image/webp', q)); if (!b || b.type !== 'image/webp') b = await new Promise((r) => c.toBlob(r, 'image/jpeg', q));
  return { b, w, h, ext: b.type === 'image/webp' ? 'webp' : 'jpg' };
}
async function subir(archivo) {
  if (!/^image\//.test(archivo.type) && !/\.(jpe?g|png|webp|heic)$/i.test(archivo.name)) throw new Error('FOTO');
  const g = await achicar(archivo, 1920, 0.82), ch = await achicar(archivo, 800, 0.8), n = `${hoy().slice(0, 7)}/${crypto.randomUUID()}`;
  const manda = async (ruta, b) => { const { error } = await sb.storage.from('fotos').upload(ruta, b, { contentType: b.type, cacheControl: '31536000' }); if (error) throw error; return sb.storage.from('fotos').getPublicUrl(ruta).data.publicUrl; };
  const [url, chica] = await Promise.all([manda(`${n}.${g.ext}`, g.b), manda(`${n}-800.${ch.ext}`, ch.b)]);
  return { url, chica, w: g.w, h: g.h, x: 50, y: 40, alt: '' };
}
async function recibir(archivo, k) {
  if (!archivo) return; const R = k !== 'texto' && $(`.a-ran[data-k=${k}] .a-marco`);
  subiendo++; if (R) R.classList.add('sube'); else aviso('Subiendo foto…');
  try {
    const f = await subir(archivo);
    if (!editor) return;
    f.alt = k === 'texto' ? '' : art.fotos[k]?.alt || '';
    if (k === 'texto') editor.chain().focus().setImage({ src: f.url, alt: art.titulo || 'Foto del artículo', width: f.w, height: f.h }).run();
    else { art.fotos[k] = f; pintarFoto(k); pintarPrevia(); }
    cambio(); aviso('Foto lista.');
  } catch (e) { console.error(e); aviso(e.message === 'FOTO' ? 'No pude abrir esa foto. Usa una en formato JPG o PNG.' : mensaje(e), true); }
  finally { subiendo--; R && R.classList.remove('sube'); }
}
function pintarFoto(k) {
  const r = $(`.a-ran[data-k=${k}]`), m = $('.a-marco', r), f = art.fotos[k];
  if (!f) { m.innerHTML = `<button type="button" class="a-sube" data-foto="${k}">+ Subir foto</button>`; $('.a-btns', r).innerHTML = ''; return; }
  m.innerHTML = `<img src="${esc(f.chica || f.url)}" alt="" draggable="false" style="object-position:${f.x}% ${f.y}%">`;
  $('.a-btns', r).innerHTML = `<button type="button" data-foto="${k}">Cambiar</button>${k === 'portada' ? `<button type="button" data-quitar="${k}">Quitar</button>` : ''}`;
  const i = $('img', m); let p = null;
  i.onpointerdown = (e) => { p = [e.clientX, e.clientY, f.x, f.y]; i.setPointerCapture(e.pointerId); };
  i.onpointermove = (e) => {
    if (!p) return; const b = m.getBoundingClientRect(), z = Math.max(b.width / f.w, b.height / f.h), ox = f.w * z - b.width, oy = f.h * z - b.height, lim = (v) => Math.round(Math.min(100, Math.max(0, v)));
    if (ox > 1) f.x = lim(p[2] - ((e.clientX - p[0]) / ox) * 100); if (oy > 1) f.y = lim(p[3] - ((e.clientY - p[1]) / oy) * 100);
    i.style.objectPosition = `${f.x}% ${f.y}%`; cambio();
  };
  i.onpointerup = i.onpointercancel = () => { p = null; pintarPrevia(); };
}

/* ---------- save ---------- */
async function guardar(estadoNuevo, boton) {
  if (subiendo) return aviso('Espera a que termine de subir la foto.', true);
  const a = leer(), publicar = estadoNuevo === 'publicado', eraPublico = art.id && art.estado === 'publicado';
  if (!a.titulo) { $('[name=titulo]').focus(); return aviso('Falta el título.', true); }
  if (publicar) {
    if (textoPlano(a.cuerpo).length < 40) { editor.commands.focus(); return aviso('Falta el texto del artículo.', true); }
    const falta = RANURAS.slice(0, 3).filter(([k]) => !a.fotos[k]);
    if (falta.length) { $('.a-fotos').scrollIntoView({ block: 'center' }); return aviso(`Para publicar faltan fotos: ${falta.map((x) => x[1].toLowerCase()).join(', ')}.`, true); }
    if (!eraPublico) {
      const r = await preguntar('¿Publicar este artículo?', a.publicado_en > hoy() ? `Aparecerá solo en el blog el ${fechaLarga(a.publicado_en)}.` : 'Aparecerá en el blog para todos tus lectores.', 'Sí, publicar', { casilla: art.aviso_en ? '' : 'Avisar por correo a mis suscriptores' });
      if (!r) return; if (!art.aviso_en) a.avisar = r.marcada;
    }
  } else if (eraPublico && !(await preguntar('¿Quitar del blog?', 'Dejará de verse en el sitio, pero se guarda como borrador.', 'Sí, quitar'))) return;
  for (const f of Object.values(a.fotos)) if (f && !f.alt) f.alt = a.titulo;
  const fila = { titulo: a.titulo, corte: Number.isInteger(art.corte) && art.corte < a.titulo.split(' ').length ? art.corte : null, bajada: a.bajada, cuerpo: a.cuerpo, corto: a.corto, corto_negritas: a.corto_negritas, corto_manual: a.corto_manual, fotos: a.fotos, estado: estadoNuevo, publicado_en: a.publicado_en, avisar: a.avisar ?? true };
  await ocupado(boton, 'Guardando…', async () => {
    let r;
    if (art.id) {
      // a draft whose title changed gets a web address that matches the new title
      const base = slugify(a.titulo), deTitulo = art.slug.replace(/-\d+$/, '') === slugify(art.titulo), mover = !eraPublico && deTitulo && base !== slugify(art.titulo);
      for (let i = 1; i < 30; i++) { r = await sb.from('articulos').update(mover ? { ...fila, slug: i === 1 ? base : `${base}-${i}` } : fila).eq('id', art.id).select().single(); if (!mover || r.error?.code !== '23505') break; }
    } else {
      const base = slugify(a.titulo);
      for (let i = 1; i < 30; i++) { r = await sb.from('articulos').insert({ ...fila, slug: i === 1 ? base : `${base}-${i}` }).select().single(); if (r.error?.code !== '23505') break; }
    }
    if (r.error) throw r.error;
    art = { ...r.data, fotos: structuredClone(r.data.fotos) }; sucio = false; RANURAS.forEach(([k]) => pintarFoto(k)); estado();
    const prog = art.estado === 'publicado' && art.publicado_en > hoy();
    aviso(!publicar ? 'Borrador guardado.' : prog ? 'Artículo programado.' : eraPublico ? 'Cambios guardados. Se verán en el sitio en menos de un minuto.' : '¡Publicado!');
    if (publicar && !prog) for (const u of ['/blog', `/blog/${art.slug}`]) fetch(u, { cache: 'no-store' }).catch(() => {}); // refresh the public copy
    if (publicar && !eraPublico && !prog) publicado();
  });
  if (editor) estado();
}
function publicado() {
  const d = document.createElement('dialog'); d.className = 'a-dialogo';
  d.innerHTML = `<h2>¡Tu artículo ya está publicado!</h2><p>En menos de un minuto lo verán todos en el blog.${art.avisar && !art.aviso_en ? ' Tus suscriptores recibirán el aviso por correo en unos 10 minutos.' : ''}</p><div class="a-fila"><button class="a-b2">Seguir aquí</button><a class="a-b" target="_blank" href="/blog/${esc(art.slug)}?v=${Date.now()}">Ver artículo</a></div>`;
  d.addEventListener('click', (e) => e.target.closest('button,a') && d.close()); d.addEventListener('close', () => d.remove()); document.body.append(d); d.showModal();
}
function vista() {
  const a = leer(); a.titulo ||= 'Título del artículo';
  const d = document.createElement('dialog'); d.className = 'a-vista papel';
  d.innerHTML = `<div class="a-vbarra"><span>Vista previa</span><button class="a-b2" autofocus>Cerrar</button></div><div class="a-vcont">${articulo(a, a.cuerpo)}</div>`;
  $('.a-vbarra button', d).onclick = () => d.close(); $$('a', d).forEach((x) => (x.onclick = (e) => { e.preventDefault(); if (x.classList.contains('hb')) $('#texto', d).scrollIntoView({ behavior: 'smooth' }); }));
  d.addEventListener('close', () => d.remove()); document.body.append(d); d.showModal(); d.scrollTop = 0;
}
const puedeSalir = async () => !sucio || (await preguntar('¿Salir sin guardar?', 'Los cambios que hiciste se van a perder.', 'Salir sin guardar', { peligro: true }));

/* ---------- events ---------- */
raiz.addEventListener('click', async (e) => {
  const b = e.target.closest('button,a'); if (!b) return; const d = b.dataset;
  if ('salir' in d) { if (await puedeSalir()) { await sb.auth.signOut({ scope: 'local' }); login(); } }
  else if ('nuevo' in d) abrir(); else if ('lista' in d) lista(); else if ('cargar' in d) cargar(b); else if ('sus' in d) suscriptores(); else if (d.quita) quitarSub(d.quita, d.t); else if ('csv' in d) bajarCsv(); else if (d.editar) abrir(d.editar); else if (d.borrar) borrar(d.borrar, d.t);
  else if ('volver' in d) { if (await puedeSalir()) lista(); }
  else if (b.classList.contains('a-logo')) { e.preventDefault(); if (editor ? await puedeSalir() : true) lista(); }
  else if (d.f) formato(d.f); else if (d.foto) elegir(d.foto); else if (d.quitar) { delete art.fotos[d.quitar]; pintarFoto(d.quitar); pintarPrevia(); cambio(); }
  else if (d.corte) { art.corte = +d.corte; chips(); pintarPrevia(); cambio(); }
  else if (d.guardar) guardar(d.guardar, b); else if ('vista' in d) vista();
});
raiz.addEventListener('mousedown', (e) => { if (e.target.closest('.a-tool button')) e.preventDefault(); });
raiz.addEventListener('input', (e) => { if (!e.target.closest('#f-art') || e.target.closest('#a-texto')) return; cambio(); if (e.target.name === 'titulo') { art.corte = null; chips(); } if (e.target.name === 'corto_manual' && e.target.checked) { const x = extracto(editor.getHTML()), f = $('#f-art'); if (!f.corto.value) { f.corto.value = x.corto; f.corto_negritas.value = x.corto_negritas; } } pintarPrevia(); });
raiz.addEventListener('submit', (e) => e.target.id === 'f-art' && e.preventDefault());
raiz.addEventListener('change', (e) => e.target.id === 'a-archivo' && recibir(e.target.files[0], destino));
raiz.addEventListener('dragover', (e) => { const m = e.target.closest('.a-marco'); if (m) { e.preventDefault(); m.classList.add('cae'); } });
raiz.addEventListener('dragleave', (e) => e.target.closest('.a-marco')?.classList.remove('cae'));
raiz.addEventListener('drop', (e) => { const m = e.target.closest('.a-marco'); if (!m) return; e.preventDefault(); m.classList.remove('cae'); recibir(e.dataTransfer.files[0], m.closest('.a-ran').dataset.k); });
addEventListener('beforeunload', (e) => { if (sucio) e.preventDefault(); });

/* ---------- start ---------- */
(async () => {
  if (!sb) { pantalla('<main class="a-login"><div class="a-caja"><h1>Falta conectar Supabase</h1><p>Agrega en Vercel las variables <b>PUBLIC_SUPABASE_URL</b> y <b>PUBLIC_SUPABASE_KEY</b> y vuelve a publicar el sitio.</p></div></main>'); return; }
  recuperando = /type=(recovery|invite)/.test(location.hash);
  sb.auth.onAuthStateChange((ev) => { if (ev === 'PASSWORD_RECOVERY') { recuperando = true; setTimeout(claveNueva); } else if (ev === 'SIGNED_OUT' && editor && sucio) aviso('Tu sesión terminó. Copia tu texto antes de volver a entrar.', true); });
  const { data: { session } } = await sb.auth.getSession();
  if (recuperando && session) return claveNueva();
  if (!session) return login();
  try { await entrar(); } catch (e) { login(); aviso(mensaje(e), true); }
})();
