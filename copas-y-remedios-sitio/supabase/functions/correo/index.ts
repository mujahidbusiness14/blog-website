// Sends pending emails from copasyremedios@gmail.com. The database calls it every 5 minutes, only when there is something to send.
// The sending itself is done by a Google Apps Script in that Gmail account (see gmail-apps-script.js). Its address is the secret GMAIL_SCRIPT_URL.
import { correo } from './plantilla.js';

const URL_SB = Deno.env.get('SUPABASE_URL')!;
const llaves = JSON.parse(Deno.env.get('SUPABASE_SECRET_KEYS') || '{}');
const KEY: string = llaves.default || Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

async function rpc(fn: string, args: unknown) {
  const h: Record<string, string> = { apikey: KEY, 'Content-Type': 'application/json' };
  if (KEY.startsWith('ey')) h.Authorization = `Bearer ${KEY}`;
  const r = await fetch(`${URL_SB}/rest/v1/rpc/${fn}`, { method: 'POST', headers: h, body: JSON.stringify(args) });
  if (!r.ok) throw new Error(`${fn}: ${r.status} ${await r.text()}`);
  const t = await r.text();
  return t ? JSON.parse(t) : null;
}
const json = (o: unknown, status = 200) => new Response(JSON.stringify(o), { status, headers: { 'Content-Type': 'application/json' } });

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json({ error: 'método' }, 405);
  try {
    if (!(await rpc('clave_correo_ok', { p: req.headers.get('x-clave') || '' }))) return json({ error: 'no autorizado' }, 401);
    const gmail = (Deno.env.get('GMAIL_SCRIPT_URL') || '').trim();
    if (!/^https:\/\/script\.google\.com\//.test(gmail)) return json({ falta: 'GMAIL_SCRIPT_URL' });
    const pedir = async (cuerpo: unknown) => {
      const r = await fetch(gmail, { method: 'POST', headers: { 'Content-Type': 'text/plain;charset=utf-8' }, body: JSON.stringify(cuerpo), redirect: 'follow' });
      const t = await r.text();
      try { return JSON.parse(t); } catch { throw new Error(`Gmail respondió ${r.status}: ${t.slice(0, 120)}`); }
    };
    // ask Gmail how many emails are left today before taking any from the queue
    const { quedan } = await pedir({ accion: 'estado' });
    if (!(quedan > 0)) return json({ espera: 'límite diario de Gmail' });
    const lista = (await rpc('tomar_correos', { p_limite: Math.min(20, quedan) })) || [];
    if (!lista.length) return json({ enviados: 0 });
    let enviados = 0, fallas = 0;
    const { resultados } = await pedir({ accion: 'enviar', correos: lista.map((c: Record<string, string>) => { const m = correo(c); return { id: c.id, para: c.email, asunto: m.asunto, html: m.html, texto: m.plano }; }) });
    for (const x of resultados || []) {
      if (x.ok) { await rpc('marcar_correo', { p_id: x.id }); enviados++; }
      else { await rpc('marcar_correo', { p_id: x.id, p_error: x.error || 'error', p_rebote: /invalid email/i.test(x.error || '') }); fallas++; }
    }
    return json({ enviados, fallas });
  } catch (e) { console.error(e); return json({ error: String((e as Error).message || e) }, 500); }
});
