-- Da permiso de publicar a una cuenta que YA existe en Authentication > Users.
-- Cambia el correo y ejecuta. Se repite una vez por cada persona.
insert into public.editoras (user_id)
select id from auth.users where lower(email) = lower('CORREO-DE-CARO@ejemplo.com')
on conflict do nothing
returning user_id;  -- si no devuelve ninguna fila, ese correo todavía no existe en Users
