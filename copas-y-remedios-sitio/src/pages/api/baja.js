// "Unsubscribe" button that Gmail and other mail apps show next to the sender (RFC 8058 one-click).
export const prerender = false;
import { createClient } from '@supabase/supabase-js';
import { SUPABASE_URL as URL_SB, SUPABASE_KEY as KEY } from '../../lib/config.js';
const UUID = /^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
export async function POST({ url }) {
  const t = url.searchParams.get('t') || '';
  if (!UUID.test(t) || !URL_SB) return new Response(null, { status: 400 });
  const { error } = await createClient(URL_SB, KEY, { auth: { persistSession: false } }).rpc('cancelar_suscripcion', { t });
  return new Response(null, { status: error ? 502 : 200 });
}
export const GET = ({ url, redirect }) => redirect(`/baja?t=${encodeURIComponent(url.searchParams.get('t') || '')}`, 302);
