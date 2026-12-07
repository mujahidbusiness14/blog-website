// The two emails readers receive: a welcome, and a short notice with the link to each new article.
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const fuente = "'Century Gothic',Futura,'Avenir Next',Verdana,sans-serif";

export function correo(c) {
  const art = c.tipo === 'articulo';
  const url = art ? `${c.sitio}/blog/${c.slug}` : `${c.sitio}/blog`;
  const baja = `${c.sitio}/baja?t=${c.token}`;
  const asunto = art ? `Nuevo artículo: ${c.titulo}` : '¡Gracias por suscribirte a Copas y Remedios!';
  const arriba = art ? 'Nuevo artículo en el blog' : '¡Gracias por suscribirte!';
  const titulo = art ? c.titulo : '';
  const texto = art ? c.bajada || '' : 'Tu suscripción quedó registrada. Te avisaremos por correo cada vez que haya un artículo nuevo en el blog.';
  const boton = art ? 'Leer artículo' : 'Ver blog';
  const html = `<!doctype html><html lang="es-MX"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light only"><title>${esc(asunto)}</title></head>
<body style="margin:0;padding:0;background:#faf3ed">
<div style="display:none;max-height:0;overflow:hidden">${esc(art ? texto || 'Ya puedes leerlo en el blog.' : texto)}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#faf3ed"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px">
<tr><td align="center" style="background:#8e9051;padding:26px 24px;border-radius:14px 14px 0 0"><a href="${esc(c.sitio)}" style="text-decoration:none"><img src="${esc(c.sitio)}/img/correo-logo.png" width="240" alt="Copas y Remedios" style="display:block;border:0;width:240px;max-width:100%;height:auto;color:#faf3ed;font:22px ${fuente}"></a></td></tr>
<tr><td align="center" style="background:#ffffff;padding:40px 32px 44px;border-radius:0 0 14px 14px;font-family:${fuente};color:#583517">
<p style="margin:0 0 14px;font-size:14px;line-height:1.5;letter-spacing:2px;text-transform:uppercase;color:#6c6e2d">${esc(arriba)}</p>
${titulo ? `<h1 style="margin:0 0 16px;font-size:28px;line-height:1.25;font-weight:normal;color:#583517">${esc(titulo)}</h1>` : ''}
${texto ? `<p style="margin:0 0 28px;font-size:16px;line-height:1.6;color:#583517">${esc(texto)}</p>` : '<div style="height:12px"></div>'}
<a href="${esc(url)}" style="display:inline-block;background:#6c6e2d;color:#faf3ed;text-decoration:none;font-size:15px;letter-spacing:2px;text-transform:uppercase;padding:15px 34px;border-radius:99px">${esc(boton)}</a>
</td></tr>
<tr><td align="center" style="padding:24px 16px;font-family:${fuente};font-size:13px;line-height:1.7;color:#6f5a44">Recibes este correo porque te suscribiste a Copas y Remedios.<br><a href="${esc(baja)}" style="color:#6f5a44">Cancelar suscripción</a></td></tr>
</table></td></tr></table></body></html>`;
  const plano = [arriba, titulo, texto, `${boton}: ${url}`, '', `Cancelar suscripción: ${baja}`].filter((x, i) => x || i === 4).join('\n\n');
  return { asunto: asunto.replace(/[\r\n]+/g, ' '), html, plano, un_clic: `${c.sitio}/api/baja?t=${c.token}` };
}
