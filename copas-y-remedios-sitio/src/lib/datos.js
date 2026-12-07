// Reads articles from Supabase. Until Supabase is connected, the 7 original articles are shown.
import { createClient } from '@supabase/supabase-js';
import limpiar from 'sanitize-html';
import iniciales from '../../contenido/articulos.json';
import { extracto } from './plantillas.js';
import { SUPABASE_URL as URL, SUPABASE_KEY as KEY } from './config.js';

const sb = URL && KEY ? createClient(URL, KEY, { auth: { persistSession: false, autoRefreshToken: false } }) : null;
const hoy = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'America/Mexico_City' }).format(new Date());
const conCorto = (a) => (a.corto || !a.cuerpo ? a : { ...a, ...extracto(a.cuerpo) });

export async function listar() {
  if (!sb) return iniciales.map(conCorto);
  const { data, error } = await sb.from('articulos').select('slug,titulo,corte,bajada,corto,corto_negritas,fotos,publicado_en').eq('estado', 'publicado').lte('publicado_en', hoy()).order('publicado_en', { ascending: false }).order('creado_en', { ascending: false });
  if (error) throw error;
  return data.length ? data : iniciales.map(conCorto); // before the first import
}
export async function obtener(slug) {
  if (!sb) return iniciales.map(conCorto).find((a) => a.slug === slug) || null;
  const { data, error } = await sb.from('articulos').select('slug,titulo,corte,bajada,cuerpo,corto,corto_negritas,fotos,publicado_en').eq('slug', slug).eq('estado', 'publicado').lte('publicado_en', hoy()).maybeSingle();
  if (error) throw error;
  if (data) return data;
  const inicial = iniciales.find((a) => a.slug === slug);
  if (!inicial) return null;
  const { count } = await sb.from('articulos').select('id', { count: 'exact', head: true });
  return count === 0 ? conCorto(inicial) : null;
}
export const limpio = (h) => limpiar(h || '', {
  allowedTags: ['p', 'h2', 'h3', 'strong', 'b', 'em', 'i', 'u', 's', 'a', 'ul', 'ol', 'li', 'blockquote', 'br', 'hr', 'img'],
  allowedAttributes: { a: ['href', 'target', 'rel'], img: ['src', 'alt', 'width', 'height'] },
  allowedSchemes: ['https', 'http', 'mailto', 'tel'], allowedSchemesByTag: { img: ['https'] },
  transformTags: { a: limpiar.simpleTransform('a', { target: '_blank', rel: 'noopener' }) },
});
// Vercel keeps a copy of each page close to the reader and refreshes it every few seconds.
export const CACHE = 'public, max-age=0, s-maxage=20, stale-while-revalidate=86400';
