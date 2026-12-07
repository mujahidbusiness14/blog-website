export const prerender = false;
import { listar, CACHE } from '../lib/datos.js';
export async function GET({ site, url }) {
  const base = site || url.origin, arts = await listar();
  const filas = [['/'], ['/blog', arts[0]?.publicado_en], ['/suscribete'], ...arts.map((a) => [`/blog/${a.slug}`, a.publicado_en])];
  const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${filas.map(([p, f]) => `<url><loc>${new URL(p, base).href}</loc>${f ? `<lastmod>${f}</lastmod>` : ''}</url>`).join('\n')}\n</urlset>`;
  return new Response(xml, { headers: { 'Content-Type': 'application/xml; charset=utf-8', 'Cache-Control': CACHE } });
}
