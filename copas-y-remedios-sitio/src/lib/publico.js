import { SUPABASE_URL as URL_SB, SUPABASE_KEY as KEY } from './config.js';
export async function rpc(fn, args) {
  if (!URL_SB || !KEY) throw new Error('sin conexión');
  const h = { apikey: KEY, 'Content-Type': 'application/json' };
  if (KEY.startsWith('ey')) h.Authorization = `Bearer ${KEY}`;
  const r = await fetch(`${URL_SB}/rest/v1/rpc/${fn}`, { method: 'POST', headers: h, body: JSON.stringify(args) });
  if (!r.ok) throw new Error(r.status);
  return r.json();
}
