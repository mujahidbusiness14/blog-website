// Copas y Remedios: envía los avisos del blog desde copasyremedios@gmail.com
// Se pega en https://script.google.com con esa cuenta y se publica como "Aplicación web".
function doPost(e) {
  var d = JSON.parse(e.postData.contents), r = [];
  if (d.accion === 'enviar') {
    (d.correos || []).slice(0, 25).forEach(function (c) {
      try {
        MailApp.sendEmail({ to: c.para, subject: c.asunto, body: c.texto, htmlBody: c.html, name: 'Copas y Remedios' });
        r.push({ id: c.id, ok: true });
      } catch (x) { r.push({ id: c.id, ok: false, error: String(x.message || x) }); }
    });
  }
  return ContentService.createTextOutput(JSON.stringify({ quedan: MailApp.getRemainingDailyQuota(), resultados: r })).setMimeType(ContentService.MimeType.JSON);
}
// Ejecuta esta función una vez para dar permiso y comprobar que llega un correo a esta misma cuenta.
function probar() {
  MailApp.sendEmail({ to: Session.getEffectiveUser().getEmail(), subject: 'Prueba de Copas y Remedios', body: 'Los avisos del blog ya pueden salir desde esta cuenta.', name: 'Copas y Remedios' });
}
