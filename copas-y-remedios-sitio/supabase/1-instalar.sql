-- =====================================================================
--  COPAS Y REMEDIOS · Base de datos del blog
--  Supabase > SQL Editor > New query > pegar todo > Run
--  Se puede ejecutar más de una vez sin dañar lo que ya existe.
-- =====================================================================

-- 1. Quién puede publicar (solo las cuentas que se agreguen aquí)
create table if not exists public.editoras (
  user_id uuid primary key references auth.users (id) on delete cascade
);
alter table public.editoras enable row level security;
revoke all on public.editoras from anon, authenticated;

create or replace function public.es_editora() returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.editoras e where e.user_id = (select auth.uid())) $$;
revoke all on function public.es_editora() from public, anon;
grant execute on function public.es_editora() to authenticated;

-- 2. Artículos
create table if not exists public.articulos (
  id             uuid primary key default gen_random_uuid(),
  slug           text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and length(slug) <= 100),
  titulo         text not null check (length(titulo) between 1 and 160),
  corte          smallint,
  bajada         text not null default '' check (length(bajada) <= 300),
  cuerpo         text not null default '' check (length(cuerpo) <= 400000),
  corto          text not null default '' check (length(corto) <= 900),
  corto_negritas text not null default '' check (length(corto_negritas) <= 400),
  corto_manual   boolean not null default false,
  fotos          jsonb not null default '{}'::jsonb,
  estado         text not null default 'borrador' check (estado in ('borrador', 'publicado')),
  publicado_en   date not null default ((now() at time zone 'America/Mexico_City')::date),
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index if not exists articulos_lista on public.articulos (estado, publicado_en desc, creado_en desc);

create or replace function public.tocar_articulo() returns trigger
language plpgsql set search_path = ''
as $$ begin new.actualizado_en := now(); return new; end $$;
drop trigger if exists articulos_tocar on public.articulos;
create trigger articulos_tocar before update on public.articulos for each row execute function public.tocar_articulo();

-- 3. Seguridad: el público solo lee lo publicado; solo las editoras escriben
alter table public.articulos enable row level security;
revoke all on public.articulos from anon, authenticated;
grant select on public.articulos to anon;
grant select, insert, update, delete on public.articulos to authenticated;

drop policy if exists "leer publicados" on public.articulos;
create policy "leer publicados" on public.articulos for select to anon, authenticated
  using (estado = 'publicado' and publicado_en <= (now() at time zone 'America/Mexico_City')::date);
drop policy if exists "editoras leen todo" on public.articulos;
create policy "editoras leen todo" on public.articulos for select to authenticated using ((select public.es_editora()));
drop policy if exists "editoras crean" on public.articulos;
create policy "editoras crean" on public.articulos for insert to authenticated with check ((select public.es_editora()));
drop policy if exists "editoras editan" on public.articulos;
create policy "editoras editan" on public.articulos for update to authenticated using ((select public.es_editora())) with check ((select public.es_editora()));
drop policy if exists "editoras borran" on public.articulos;
create policy "editoras borran" on public.articulos for delete to authenticated using ((select public.es_editora()));

-- 4. Fotos
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', true, 6291456, array['image/webp', 'image/jpeg', 'image/png'])
on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "fotos editoras ven" on storage.objects;
create policy "fotos editoras ven" on storage.objects for select to authenticated using (bucket_id = 'fotos' and (select public.es_editora()));
drop policy if exists "fotos editoras suben" on storage.objects;
create policy "fotos editoras suben" on storage.objects for insert to authenticated with check (bucket_id = 'fotos' and (select public.es_editora()));
drop policy if exists "fotos editoras cambian" on storage.objects;
create policy "fotos editoras cambian" on storage.objects for update to authenticated using (bucket_id = 'fotos' and (select public.es_editora())) with check (bucket_id = 'fotos' and (select public.es_editora()));
drop policy if exists "fotos editoras borran" on storage.objects;
create policy "fotos editoras borran" on storage.objects for delete to authenticated using (bucket_id = 'fotos' and (select public.es_editora()));

-- =====================================================================
--  COPAS Y REMEDIOS · Suscriptores y avisos por correo (fase 4)
-- =====================================================================
create extension if not exists pg_net;
create extension if not exists pg_cron;

-- 1. Acceso al panel: el correo permitido recibe permiso en cuanto se crea su cuenta
--    desde Supabase (Authentication > Users). Quien se registre por su cuenta NO lo recibe.
create table if not exists public.editoras_permitidas (email text primary key check (email = lower(email)));
alter table public.editoras_permitidas enable row level security;
revoke all on public.editoras_permitidas from anon, authenticated;
insert into public.editoras_permitidas values ('copasyremedios@gmail.com') on conflict do nothing;

create or replace function public.dar_acceso_editora() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin
  if new.email_confirmed_at is not null and new.confirmation_sent_at is null
     and exists (select 1 from public.editoras_permitidas p where p.email = lower(new.email)) then
    insert into public.editoras (user_id) values (new.id) on conflict do nothing;
  end if;
  return new;
end $$;
revoke all on function public.dar_acceso_editora() from public, anon, authenticated;
drop trigger if exists dar_acceso_editora on auth.users;
create trigger dar_acceso_editora after insert or update of email_confirmed_at on auth.users
  for each row execute function public.dar_acceso_editora();

-- 2. Avisos por artículo
alter table public.articulos
  add column if not exists avisar boolean not null default true,
  add column if not exists aviso_desde timestamptz,
  add column if not exists aviso_en timestamptz,
  add column if not exists aviso_total integer not null default 0;

create or replace function public.tocar_articulo() returns trigger
language plpgsql set search_path = ''
as $$ begin
  new.actualizado_en := now();
  if new.estado <> 'publicado' then new.aviso_desde := null;
  elsif new.aviso_desde is null then new.aviso_desde := now() + interval '5 minutes'; -- margen para corregir
  end if;
  return new;
end $$;
revoke all on function public.tocar_articulo() from public, anon, authenticated;
drop trigger if exists articulos_tocar on public.articulos;
create trigger articulos_tocar before insert or update on public.articulos for each row execute function public.tocar_articulo();

-- 3. Suscriptores
create table if not exists public.suscriptores (
  id        uuid primary key default gen_random_uuid(),
  email     text not null unique check (email = lower(email) and length(email) <= 254),
  estado    text not null default 'activo' check (estado in ('activo', 'baja', 'rebote')),
  token     uuid not null unique default gen_random_uuid(),
  creado_en timestamptz not null default now(),
  baja_en   timestamptz
);
alter table public.suscriptores enable row level security;
revoke all on public.suscriptores from anon, authenticated;
grant select, delete on public.suscriptores to authenticated;
drop policy if exists "editoras ven suscriptores" on public.suscriptores;
create policy "editoras ven suscriptores" on public.suscriptores for select to authenticated using ((select public.es_editora()));
drop policy if exists "editoras borran suscriptores" on public.suscriptores;
create policy "editoras borran suscriptores" on public.suscriptores for delete to authenticated using ((select public.es_editora()));

create table if not exists public.correos (
  id            bigint generated always as identity primary key,
  suscriptor_id uuid not null references public.suscriptores (id) on delete cascade,
  articulo_id   uuid references public.articulos (id) on delete cascade,
  tipo          text not null check (tipo in ('bienvenida', 'articulo')),
  estado        text not null default 'pendiente' check (estado in ('pendiente', 'enviando', 'enviado', 'error')),
  intentos      smallint not null default 0,
  error         text,
  creado_en     timestamptz not null default now(),
  tomado_en     timestamptz,
  enviado_en    timestamptz,
  unique nulls not distinct (suscriptor_id, tipo, articulo_id)
);
create index if not exists correos_pendientes on public.correos (id) where estado in ('pendiente', 'enviando');
create index if not exists correos_enviados on public.correos (enviado_en) where enviado_en is not null;
create index if not exists correos_articulo on public.correos (articulo_id);
create table if not exists public.intentos_suscripcion (id bigint generated always as identity primary key, ip text not null, creado_en timestamptz not null default now());
create index if not exists intentos_fecha on public.intentos_suscripcion (creado_en);
create table if not exists public.ajustes (clave text primary key, valor text not null);
alter table public.correos enable row level security;
alter table public.intentos_suscripcion enable row level security;
alter table public.ajustes enable row level security;
revoke all on public.correos, public.intentos_suscripcion, public.ajustes from anon, authenticated;

-- 4. Clave interna con la que la base de datos llama a la función que envía los correos
do $$ begin
  if not exists (select 1 from vault.secrets where name = 'correo_clave') then
    perform vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'correo_clave');
  end if;
end $$;
create or replace function public.clave_correo_ok(p text) returns boolean
language sql stable security definer set search_path = ''
as $$ select coalesce(length(p) = 64 and p = (select decrypted_secret from vault.decrypted_secrets where name = 'correo_clave'), false) $$;

create or replace function public.despachar_correos() returns void
language plpgsql security definer set search_path = ''
as $$
declare f text; k text;
begin
  select valor into f from public.ajustes where clave = 'funcion_correo';
  if f is null or not exists (select 1 from public.ajustes where clave = 'sitio') then return; end if;
  if not exists (select 1 from public.correos where estado in ('pendiente', 'enviando'))
     and not exists (select 1 from public.articulos where estado = 'publicado' and avisar and aviso_en is null) then return; end if;
  select decrypted_secret into k from vault.decrypted_secrets where name = 'correo_clave';
  perform net.http_post(url := f, body := '{}'::jsonb, headers := jsonb_build_object('Content-Type', 'application/json', 'x-clave', k), timeout_milliseconds := 140000);
exception when others then raise warning 'despachar_correos: %', sqlerrm;
end $$;

-- 5. Formulario público: suscribirse y cancelar
create or replace function public.suscribir(correo text, web text default '') returns text
language plpgsql security definer set search_path = ''
as $$
declare
  c text := lower(btrim(coalesce(correo, '')));
  h json := nullif(current_setting('request.headers', true), '')::json;
  v_ip text := md5('cyr' || coalesce(h ->> 'cf-connecting-ip', split_part(coalesce(h ->> 'x-forwarded-for', ''), ',', 1)));
  v_id uuid;
begin
  if coalesce(web, '') <> '' then return 'ok'; end if;                       -- campo trampa para robots
  if length(c) > 254 or c !~ '^[a-z0-9.!#$%&''*+/=?^_`{|}~-]+@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,}$' then return 'invalido'; end if;
  delete from public.intentos_suscripcion where creado_en < now() - interval '1 day';
  if (select count(*) from public.intentos_suscripcion where ip = v_ip and creado_en > now() - interval '1 hour') >= 8
     or (select count(*) from public.intentos_suscripcion where creado_en > now() - interval '1 hour') >= 120 then return 'espera'; end if;
  insert into public.intentos_suscripcion (ip) values (v_ip);
  insert into public.suscriptores as s (email) values (c)
    on conflict (email) do update set estado = 'activo', baja_en = null where s.estado <> 'activo'
    returning id into v_id;
  if v_id is not null then
    insert into public.correos (suscriptor_id, tipo) values (v_id, 'bienvenida') on conflict do nothing;
    perform public.despachar_correos();
  end if;
  return 'ok';
end $$;

create or replace function public.cancelar_suscripcion(t uuid) returns boolean
language plpgsql security definer set search_path = ''
as $$
declare v_id uuid;
begin
  update public.suscriptores set estado = 'baja', baja_en = coalesce(baja_en, now()) where token = t returning id into v_id;
  if v_id is null then return false; end if;
  delete from public.correos where suscriptor_id = v_id and estado in ('pendiente', 'error');
  return true;
end $$;

-- 6. Cola de envío (solo la usa la función de correo). Gmail gratis permite 100 al día por esta vía: se usan 90.
create or replace function public.tomar_correos(p_limite integer)
returns table (id bigint, tipo text, email text, token uuid, titulo text, bajada text, slug text, sitio text)
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_column
declare v_sitio text; v_hoy integer; v_n integer; v_tope integer; a record;
begin
  select valor into v_sitio from public.ajustes where clave = 'sitio';
  if v_sitio is null then return; end if;
  select coalesce((select valor::integer from public.ajustes where clave = 'correos_por_dia'), 90) into v_tope;
  for a in select x.id from public.articulos x
    where x.estado = 'publicado' and x.avisar and x.aviso_en is null and x.aviso_desde <= now()
      and x.publicado_en <= (now() at time zone 'America/Mexico_City')::date
      -- los programados avisan a las 8 a. m. de México
      and ((x.aviso_desde at time zone 'America/Mexico_City')::date >= x.publicado_en
           or (x.publicado_en + time '08:00') at time zone 'America/Mexico_City' <= now())
    for update skip locked
  loop
    insert into public.correos (suscriptor_id, tipo, articulo_id)
      select s.id, 'articulo', a.id from public.suscriptores s where s.estado = 'activo' on conflict do nothing;
    get diagnostics v_n = row_count;
    update public.articulos set aviso_en = now(), aviso_total = v_n where articulos.id = a.id;
  end loop;
  update public.correos set estado = 'pendiente' where estado = 'enviando' and tomado_en < now() - interval '15 minutes';
  select count(*) into v_hoy from public.correos where enviado_en > now() - interval '24 hours';
  return query
  with t as (
    select c.id from public.correos c
      join public.suscriptores s on s.id = c.suscriptor_id and s.estado = 'activo'
      left join public.articulos r on r.id = c.articulo_id
    where c.estado = 'pendiente' and c.intentos < 4 and (c.articulo_id is null or r.estado = 'publicado')
    order by (c.tipo = 'bienvenida') desc, c.id
    limit greatest(0, least(p_limite, v_tope - v_hoy)) for update of c skip locked
  ), u as (
    update public.correos c set estado = 'enviando', tomado_en = now(), intentos = c.intentos + 1 from t where c.id = t.id
    returning c.id, c.tipo, c.suscriptor_id, c.articulo_id
  )
  select u.id, u.tipo, s.email, s.token, r.titulo, r.bajada, r.slug, v_sitio
  from u join public.suscriptores s on s.id = u.suscriptor_id left join public.articulos r on r.id = u.articulo_id;
end $$;

create or replace function public.marcar_correo(p_id bigint, p_error text default null, p_rebote boolean default false) returns void
language plpgsql security definer set search_path = ''
as $$ begin
  update public.correos set
    estado = case when p_error is null then 'enviado' when p_rebote or intentos >= 4 then 'error' else 'pendiente' end,
    error = left(p_error, 400), enviado_en = case when p_error is null then now() end
  where id = p_id;
  if p_rebote then
    update public.suscriptores set estado = 'rebote' where id = (select suscriptor_id from public.correos where id = p_id);
  end if;
end $$;

revoke all on function public.clave_correo_ok(text), public.despachar_correos(), public.tomar_correos(integer), public.marcar_correo(bigint, text, boolean),
  public.suscribir(text, text), public.cancelar_suscripcion(uuid) from public, anon, authenticated;
grant execute on function public.clave_correo_ok(text), public.tomar_correos(integer), public.marcar_correo(bigint, text, boolean) to service_role;
grant execute on function public.suscribir(text, text), public.cancelar_suscripcion(uuid) to anon, authenticated;

-- 7. Cada 5 minutos revisa si hay algo por enviar
select cron.schedule('copas-correos', '*/5 * * * *', 'select public.despachar_correos()');

-- =====================================================================
--  5. Los 7 artículos de Caro (no se duplican si ya existen)
-- =====================================================================
insert into public.articulos (slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, fotos, estado, publicado_en, avisar) values (
  'lo-mas-humano-del-vino', $cyr$Lo más humano del Vino$cyr$, null, $cyr$Como nosotros, él también necesita tiempo, transformación y la compañía adecuada para revelar lo mejor de sí.$cyr$,
  $cyr$<p>Hay algo profundamente humano en el vino.</p><p>Desde siempre, el vino nos ha acompañado en la alegrías y en las penas, en la salud y en la enfermedad, en la abundancia y en la espera, en la fiesta y en el duelo. Desde siempre ha estado nuestras celebraciones, despedidas, pactos y banquetes. También en la soledad y silencios.</p><p>¡Ni siquiera la muerte ha logrado separarnos! acompañó a Faraones en su camino a la eternidad, ha estado presente en ofrendas y rituales antiguos, y sigue habitando en lo sagrado de nuestra fe</p><p>Y ahora creo saber por qué.</p><p>El vino, de alguna manera, se parece a nosotros.</p><p>La uva tarda 9 meses en formarse, crecer, madurar y llegar a su punto justo. Necesita sol, agua, tierra, viento, cuidado y paciencia. Como nosotros, no nace lista. Se desarrolla. Se transforma. Se expone al clima, a la adversidad, a los cambios del entorno. Hay años generosos y años difíciles. Hay cosechas luminosas y otras marcadas por la lucha.</p><p>Y aún cuando esta plena, madura, lista, la arrancan, la pisan, la transforman</p><p>Y, aun así, de todo eso, sale belleza.</p><p>El vino nos recuerda que la plenitud no ocurre de un día para otro. Que el tiempo no siempre envejece, a veces revela. Que las heridas, presiones, procesos, forjan carácter. Que algo tan pequeño y simple como la uva puede terminar siendo un vino profundo, complejo, lleno de matices.</p><p>Como nosotros.</p><p>Por si había dudas, llega el misterio del maridaje. Hace unos días tomé un taller de maridaje y hablábamos de cómo un platillo puede sacar lo mejor de un vino, y un vino puede sacar lo mejor de un platillo. No se trata de que uno opaque al otro. Se trata de acompañarse, elevarse, equilibrarse.</p><p>Qué hermosa analogía con la vida !!</p><p>Hay personas que nos apagan, pero también hay personas que nos revelan. Hay vínculos que nos vuelven más tensos, más amargos, más cerrados. Y hay otros que nos hacen florecer, que resaltan nuestras mejores notas, que nos ayudan a encontrar equilibrio. Una pareja maravillosa, una amistad honesta, un trabajo que nos apasiona o una familia que acompaña pueden ser, en cierto modo, nuestro mejor maridaje.</p><p>El vino entiende de compañía.</p><p>No todos los vinos van con todos los platos, así como no todas las personas encajan en todos los momentos de nuestra vida. Hay vinos ligeros que necesitan delicadeza y otros intensos que piden estructura. Hay vinos con acidez que despiertan lo dormido. Hay vinos profundos que necesitan paciencia y conversación.</p><p>Y así somos nosotros: estamos hechos de matices que no siempre aparecen a primera vista. Algunos necesitan tiempo, confianza y el “platillo” adecuado para revelarse. Como en un buen maridaje, se trata de encontrar ese equilibrio donde cada parte acompaña, sostiene y revela lo mejor de la otra, donde las virtudes se magnifican y las debilidades se mitigan.</p><p>Quizá por eso el vino ha sobrevivido a imperios, religiones, guerras, viajes, conquistas, descubrimientos y modas. Porque el vino no es una bebida común.</p><p>El vino nos enseña que todo cambia. Que lo vivo se transforma. Que la espera importa. Que el origen deja huella. Que el entorno influye. Que la compañía y el entorno puede elevarnos. Que algunas cosas, las que importan, necesitan espacio para expresarse.</p><p>Tal vez el vino no sea tan fancy y misterioso después de todo. Sólo es como nosotros, tal vez por eso a algunos de nostros nos apasiona tanto.</p><p>Porque en el fondo, cuando hablamos de él, buscamos entendernos a nosotros mismos. Sólo tal vez, sin darnos cuenta, en la copa vemos un espejo: un reflejo de historia y transformación, de virtudes y debilidades que sólo necesitan del tiempo y espacio para expresar nuestra mejor versión</p><p>Gracias por dejarme compartir con ustedes mi pasión y darme la oportunidad de seguir descubriendo juntos el maravilloso mundo del vino</p><p>Salud!! 🍷</p>$cyr$,
  $cyr$Hay algo profundamente humano en el vino. Desde siempre, el vino nos ha acompañado en la alegrías y en las penas, en la salud y en la enfermedad, en la abundancia y en la espera,$cyr$, $cyr$en la fiesta y en el duelo. Desde siempre ha estado nuestras celebraciones, despedidas, pactos y banquetes.$cyr$,
  $cyr${"izq":{"url":"/fotos/copa.webp","chica":"/fotos/copa-800.webp","w":1066,"h":1600,"x":50,"y":38,"alt":"Caro observa una copa de vino tinto en la cava"},"centro":{"url":"/fotos/espumoso.webp","chica":"/fotos/espumoso-800.webp","w":1066,"h":1600,"x":42,"y":20,"alt":"Caro brinda con una copa de vino rosado espumoso"},"der":{"url":"/fotos/decantar.webp","chica":"/fotos/decantar-800.webp","w":1484,"h":920,"x":50,"y":35,"alt":"Vino tinto al servirse en un decantador"},"portada":{"url":"/fotos/copas-portada.webp","chica":"/fotos/copas-portada-800.webp","w":1920,"h":929,"x":60,"y":50,"alt":"Copas de vino blanco, rosado y tinto sobre la mesa","sin_degradado":true}}$cyr$::jsonb,
  'publicado', '2026-07-10', false)
on conflict (slug) do nothing;

insert into public.articulos (slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, fotos, estado, publicado_en, avisar) values (
  'la-magia-del-tres', $cyr$La Magia del Tres$cyr$, null, $cyr$$cyr$,
  $cyr$<p>Hagamos un pequeño ejercicio.</p><p>¿Podrías nombrar de memoria, sin buscar en Google ni ChatGPT, las siete maravillas del mundo? ¿Listar los doce apóstoles? ¿Recuerdas con facilidad los nueve planetas de nuestro Sistema Solar? ¿Y los colores del arcoíris?</p><p>Ahora una pregunta más sencilla: ¿Cuáles eran las carabelas de Colón? ¿Cómo se llamaban los Reyes Magos?</p><p>Seguramente aparecieron en tu memoria casi de inmediato.</p><p>Hay algo especial en el número tres. No parece tan escaso como el uno ni tan cargado como un siete o un doce. El 3 tiene principio, desarrollo y final y eso nos permite recordarlo fácilmente</p><p>Nuestra historia, cultura y hasta nuestras conversaciones cotidianas están llenas de tríos imposibles de olvidar: Padre, Hijo y Espíritu Santo; Pasado, Presente y Futuro; Salud, dinero y amor; bueno, bonito y barato, son sólo algunos</p><p>Nuestra memoria agradece los patrones, las pequeñas estructuras y las ideas agrupadas de una manera sencilla. Tres elementos parecen suficientes para construir una historia sin convertirla en una lista difícil de retener.</p><p>Pensaba en todo esto mientras me agobiaba por los “miles” de pendientes que tenía por hacer. Así que hice una lista mental de los 3 más importantes: enviar un correo urgente de trabajo, llamar a mi hermana y hacer la tarea encargada en nuestro curso de Sommelier: catar un vino mexicano.</p><p>Para optimizar, me serví una copa del vino de la tarea y llamé a mi hermana. Hora y media y 2 copas después ya tenía completado uno, es más, casi dos, de mis 3 pendientes.</p><p>Me dispuse a culminar el pendiente dos: ponerme seria y mandar el audio con la cata (que mi hermana escucharía pacientemente al teléfono). Mientras divagaba un poco en mi ejercicio mi mente volaba en paralelo y me di cuenta de que, momentos antes mientras reflexionaba sobre el número 3, el vino se aparecía una vez más y decía: ¡Presente!</p><p>Resulta que el vino se vuelve más cercano si lo analizas, entiendes y trasciendes de tres en tres.</p><p>En nuestro curso de sommelier, tenemos nuestro mantra de confianza: <strong>Uva. Región. Proceso</strong>, los tres grandes condicionantes del vino.</p><p>Tres piezas que no actúan de manera aislada, sino que dialogan entre sí. Misma uva puede convertirse en vinos diferentes dependiendo de la región donde crezca y de lo que el productor decida hacer con ella.</p><p>Uva, región y proceso. Ese trío nos ayuda a comprender de dónde vienen los aromas, su estructura y su manera de expresarse.</p><p>Por otro lado, para analizar el vino, aparece otra tripleta: <strong>Vista. Nariz. Boca</strong>,</p><p>Vista, dame color, dame brillo, dame capa. Nariz, dame 3 aromas. Boca, dame acidez, dame dulzor, dame astringencia</p><p>Vista, nariz y boca, nos da el orden que necesitamos para acercarnos y entender al vino. No significa que los demás sentidos permanezcan fuera de la experiencia. Sabemos por ejemplo que la temperatura correcta es fundamental y, estoy convencida, que otros factores como el ambiente donde estamos, la música que escuchamos y el ánimo en el que estemos influyen también en nuestra percepción.</p><p>En realidad, el vino juega con todos nuestros sentidos.</p><p>Pero esos tres —vista, nariz y boca— nos ayudan a organizar lo que percibimos y a convertir sensaciones dispersas en una historia que podemos comprender, describir y recordar.</p><p>Sin contar otro trío, menos técnico, más emocional: <strong>Lugar. Compañía. Emoción</strong>, Podemos olvidar el nombre exacto de un vino, de qué uva era o cuántos meses pasó en barrica. Pero difícilmente olvidamos dónde estábamos, con quién compartimos la botella y cómo nos hizo sentir. Otra vez, tres.</p><p>El vino, entonces, necesita:</p><p>Para entenderlo: <strong>Uva. Región. Proceso.</strong></p><p>Para describirlo: <strong>Vista. Nariz. Boca.</strong></p><p>Para recordarlo: <strong>Lugar. Compañía. Emoción.</strong></p><p>He ahí la verdadera magia del número tres: simplifica sin empobrecer, explica sin abrumar y ordena sin restringir</p><p>Como era de esperarse, la reflexión aplica a la vida misma. Al igual que el vino, la vida no se descubre con prisa. Hay que <strong>Ver</strong> con atención a nuestro alrededor; apreciar los colores y reconocer la luz en los grises. Detenernos a <strong>“oler”</strong> el momento, a percibir todo aquello que no necesita verse para saber que existe. Y, finalmente, <strong>saborear</strong> cada experiencia, reconocerla y abrazarla para aprender de ella</p><p>Maravilloso… Una vez más, el vino nos da pistas, indicios, enseñanzas, para vivir nuestra vida con plenitud.</p><p>Ya colgué con mi hermana y envié la cata de mi tarea. Dos pendientes, ¡check!</p><p>Aun no mando el correo del trabajo, como que no era tan urgente después de todo. En su lugar, terminé escribiendo esta nota. Así que, de una manera inesperada, hoy también cumplí con la regla mágica del tres. ¿Qué puede salir mal?</p><p><strong>Salud! 🍷</strong></p>$cyr$,
  $cyr$Hagamos un pequeño ejercicio. ¿Podrías nombrar de memoria, sin buscar en Google ni ChatGPT, las siete maravillas del mundo? ¿Listar los doce apóstoles? ¿Recuerdas con facilidad los nueve planetas de nuestro Sistema Solar? ¿Y los colores del arcoíris?$cyr$, $cyr$Ahora una pregunta más sencilla: ¿Cuáles eran las carabelas de Colón? ¿Cómo se llamaban los Reyes Magos?$cyr$,
  $cyr${"izq":{"url":"/fotos/decantar.webp","chica":"/fotos/decantar-800.webp","w":1484,"h":920,"x":50,"y":35,"alt":"Vino tinto al servirse en un decantador"},"centro":{"url":"/fotos/descorche.webp","chica":"/fotos/descorche-800.webp","w":1600,"h":1066,"x":52,"y":0,"alt":"Caro descorcha una botella de vino espumoso"},"der":{"url":"/fotos/copas.webp","chica":"/fotos/copas-800.webp","w":1500,"h":760,"x":60,"y":40,"alt":"Copas de vino blanco, rosado y tinto sobre la mesa"},"portada":{"url":"/fotos/copa.webp","chica":"/fotos/copa-800.webp","w":1066,"h":1600,"x":60,"y":34,"alt":"Caro observa una copa de vino tinto en la cava"}}$cyr$::jsonb,
  'publicado', '2026-07-16', false)
on conflict (slug) do nothing;

insert into public.articulos (slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, fotos, estado, publicado_en, avisar) values (
  'detras-de-la-botella-que-no-pedimos', $cyr$Detrás de la Botella que no Pedimos$cyr$, null, $cyr$$cyr$,
  $cyr$<p>Hace unos días leía sobre cómo ha disminuido la costumbre de pedir botellas de vino en los restaurantes. Explicaban que las mesas cada vez menos piden botellas completas y las personas se inclinan más por el vino por copa, los cocteles, la cerveza o bebidas más ligeras, más rápidas y personales.</p><p>Y me quedé pensando…. Esta “evolución” en los hábitos de los comensales dice mucho más que una simple estadística de consumo…</p><p>Vivimos en una época que premia lo inmediato. Lo rápido. Lo práctico. Lo que no compromete demasiado. Pedimos una copa, un trago, algo individual, algo que se pueda terminar pronto o cambiar por otra cosa si deja de gustarnos. Todo a nuestro alrededor parece diseñado para evitar la espera, el compromiso, la pausa o la permanencia.</p><p>Ahora lo que está de moda es el autocuidado, el “yo primero”: mi gusto, mi copa, mi control. Pues claro, en ese contexto, pedir una botella es too much. Demasiado compromiso.</p><p>Una botella no se pide con prisa. Se elige cuidadosamente, se considera al otro, se comparte, y se acepta un ritmo común. Pedir una botella es decir sin palabras: queremos quedarnos aquí un rato.</p><p>Compartir una botella de vino, crea un espacio de atención plena hacia la otra persona. Pequeños gestos como brindar, volver a servir o dividir la última copa construyen cercanía a través del cuidado y la presencia. Y no hablo sólo de romance, sino de algo cada vez más raro: estar con alguien sin prisas, sin distracciones y disfrutar del compartir no sólo una foto o una historia en instagram, sino nuestro tiempo y atención.</p><p>Pareciera que en un mundo cada vez más acelerado, más que el romance mismo, la atención plena es la verdadera intimidad. Y la intimidad, aunque muchas veces la deseamos, también nos asusta e incomoda. La botella en la mesa nos invita a bajar la guardia; a escuchar, compartir y quedarnos, sin huir hacia el celular, hacia el ruido, hacia lo siguiente. Al menos mientras haya vino en ella.</p><p>Pedir una botella, entonces, no es un gesto cualquiera. Es un pequeño pacto. Es el acuerdo tácito de que, por un rato, no todo será inmediato y no todo será individual.</p><p>En lo personal estoy convencida de que todavía hay cosas, como el tiempo, la atención plena y el vino, que son mucho más valiosos cuando se comparten.</p><p>Por eso, la próxima vez que salgamos a cenar, antes de precipitarnos a pedir cada uno lo suyo, ¿no sería mejor hacer una pausa y preguntar,</p><p><strong>Y si pedimos la botella?</strong></p><img src="/fotos/mesa.webp" alt="Mesa de restaurante con un cóctel y una copa de vino tinto; al centro, la sombra de una botella" width="1731" height="909">$cyr$,
  $cyr$Hace unos días leía sobre cómo ha disminuido la costumbre de pedir botellas de vino en los restaurantes. Explicaban que las mesas cada vez menos piden botellas completas y las personas se inclinan más por el vino por copa,$cyr$, $cyr$los cocteles, la cerveza o bebidas más ligeras, más rápidas y personales. Y me quedé pensando….$cyr$,
  $cyr${"izq":{"url":"/fotos/mesa.webp","chica":"/fotos/mesa-800.webp","w":1731,"h":909,"x":50,"y":45,"alt":"Mesa de restaurante con un cóctel y una copa de vino tinto; al centro, la sombra de una botella"},"centro":{"url":"/fotos/espumoso.webp","chica":"/fotos/espumoso-800.webp","w":1066,"h":1600,"x":42,"y":20,"alt":"Caro brinda con una copa de vino rosado espumoso"},"der":{"url":"/fotos/decantar.webp","chica":"/fotos/decantar-800.webp","w":1484,"h":920,"x":50,"y":35,"alt":"Vino tinto al servirse en un decantador"},"portada":{"url":"/fotos/mesa.webp","chica":"/fotos/mesa-800.webp","w":1731,"h":909,"x":60,"y":60,"alt":"Mesa de restaurante con un cóctel y una copa de vino tinto; al centro, la sombra de una botella"}}$cyr$::jsonb,
  'publicado', '2026-07-21', false)
on conflict (slug) do nothing;

insert into public.articulos (slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, fotos, estado, publicado_en, avisar) values (
  'el-beneficio-de-la-duda', $cyr$El beneficio de la duda$cyr$, null, $cyr$In dubio pro reo. ¿Ver la copa "medio llena" me nublará el juicio? ¿o me hará ser mejor Sommelier?$cyr$,
  $cyr$<p>Hoy en clase catamos un Pinot Noir de California.</p><p>La consigna de la cata era clara, evaluar cómo la fancy Pinot Noir , con la sutileza y complejidad que la caracteriza y cuya ficha permanece reluciente y nuevecita en nuestra memoria, se expresaría en los vinos de las recién estudiadas tierras californianas</p><p>Mi primera duda llegó al ver en la etiqueta: Central Coast. Busqué mis apuntes. Nada, No tenía información de que esa zona fuera digna de la pinot noir..</p><p>Sospechoso. ¿Por qué lo cataríamos entonces? Tome nota mental de investigarlo más tarde y abrí la botella</p><p>¿Que les digo?</p><p>El pinot californiano llegó abriendo plaza, buchón, gritando fruta madura, con un dulzor irreverente y una acidez y una astringencia perceptibles y sin aspavientos. No había tierra mojada , ni hongos, ni flores, ni cuero. Solo una tímida hojarasca y un estallido de mermelada y especias</p><p>Y bueno , el comité evaluador de la clase, con ficha implacable en la mano, describió con cierto desprecio lo que encontramos y con nostalgia lo que debimos encontrar y nos convertimos en la Santa Inquisición pro-derechos del Pinot Noir, concluyendo con decepción, “que lástima pinot california , hasta pareces Shiraz”</p><p>He de confesar que, en secreto, no estaba tan de acuerdo con las percepciones generales, al menos no con la certeza e intensidad con la que sentencias cuando te asiste la lógica y confianza en tus sentidos. No perdía la esperanza de que, en algún momento, en vista, nariz y/o boca, el vino se revelara y nos dijera: “Ey, sigo siendo yo! Pinot!”</p><p>Y, por alguna razón, terminé asumiendo la defensa del acusado:</p><p>—Bueno… no es su culpa, tampoco está tan mal. Salió así el pobre porque no tuvo de otra, además así les gusta allá.</p><p>Aunque tuviera todo en contra, seguía esperando una confesión varietal y estaba dispuesta a concederle al vino el beneficio de la duda.</p><p>Mi mente se debatía entre lo que percibía y mis inseguridades de calibración. ¿De verdad estaba tan dulce y tan malo? Súbitamente me pregunté ¿lo estaré evaluando con criterio de sommelier o con mi costumbre de ver siempre la copa medio llena?</p><p>¿Fuimos demasiado duros con el vino porque no se parecía al Pinot que debería ser? ¿O soy yo demasiado indulgente porque en mi positivismo tóxico suelo buscar algo rescatable hasta en el más sospechoso de los vinos?</p><p>No sé todavía si ver siempre la copa medio llena me hará mejor o peor sommelier.</p><p>Lo que sí creo es que el principal aprendizaje para mí el día de hoy, no estuvo en cómo son los vinos californianos , sino en considerar que quizás no deba confundir comprensión con absolución: puedo defender el derecho de un vino a ser distinto y, al mismo tiempo, reconocer que carece de aquello que, con el poder que nos concede el conocimiento, tenemos derecho a exigir</p><p>Espero que para aprender a catar y a ser buen Sommelier no deba renunciar a lo que, para mí, ha sido el secreto de la felicidad: ver siempre la copa medio llena . Solo debo evitar que esa mirada me haga absolver lo que debo sentenciar, al menos cuando cate un vino.</p><p>Al Pinot californiano y a la Carolina de hoy, por ahora, los perdono y a ambos les concedo in dubio pro reo: el beneficio de la duda.</p>$cyr$,
  $cyr$Hoy en clase catamos un Pinot Noir de California. La consigna de la cata era clara, evaluar cómo la fancy Pinot Noir , con la sutileza y complejidad que la caracteriza y cuya ficha permanece reluciente y nuevecita en nuestra memoria,$cyr$, $cyr$se expresaría en los vinos de las recién estudiadas tierras californianas.$cyr$,
  $cyr${"izq":{"url":"/fotos/descorche.webp","chica":"/fotos/descorche-800.webp","w":1600,"h":1066,"x":50,"y":0,"alt":"Caro descorcha una botella de vino espumoso"},"centro":{"url":"/fotos/copa.webp","chica":"/fotos/copa-800.webp","w":1066,"h":1600,"x":42,"y":40,"alt":"Caro observa una copa de vino tinto en la cava"},"der":{"url":"/fotos/copas.webp","chica":"/fotos/copas-800.webp","w":1500,"h":760,"x":60,"y":40,"alt":"Copas de vino blanco, rosado y tinto sobre la mesa"},"portada":{"url":"/fotos/decantar.webp","chica":"/fotos/decantar-800.webp","w":1484,"h":920,"x":45,"y":20,"alt":"Vino tinto al servirse en un decantador"}}$cyr$::jsonb,
  'publicado', '2026-07-26', false)
on conflict (slug) do nothing;

insert into public.articulos (slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, fotos, estado, publicado_en, avisar) values (
  'entre-lo-facil-y-lo-memorable', $cyr$Entre lo fácil y lo memorable$cyr$, null, $cyr$¿Por qué gusta tanto lo que no incomoda?$cyr$,
  $cyr$<p>Hay una expresión en el argot del vino que me molesta un poco: “Es muy fácil de beber”</p><p>Quien la dice suele hacerlo con una sonrisa, como si acabara de anunciar una cualidad extraordinaria</p><p>—Pruébalo, te va a gustar. Es muy fácil de beber.</p><p>¿Fácil de beber?</p><p>El agua es fácil de beber. Una coca fría es fácil de beber. Hasta un jarabe para la tos, si tiene suficiente azúcar y sabor a fresa, puede ser fácil de beber.</p><p>Pero ¿por qué un vino fácil de beber debería entusiasmarme?</p><p>Generalmente, la frase quiere decir que no te va a incomodar, que no tendrás que pensar demasiado y que seguramente te gustará desde el primer sorbo. Como a todo el mundo.</p><p>El “fácil de beber” es casi una garantía social. Nadie hará muecas ni preguntará por qué el vino huele a tierra mojada, cuero, gasolina, establo o pipí de gato Todos estarán contentos, sí, pero nadie demasiado sorprendido. Será fácil de beber porque lo disfrutarás de inmediato, sin tener que pensar. Sólo te gustará. Y ya.</p><p>Y claro que eso está bien. El problema no es que el vino sea sencillo o agradable, sino el convertir su facilidad en su mejor virtud, como si eso lo hiciera mejor que otros. Como si todo lo que exige atención, paciencia o cierta resistencia fuera automáticamente menos disfrutable.</p><p>Ahí empieza mi conflicto con la expresión. Quien la utiliza generalmente está asumiendo, sin conocerte demasiado, que la facilidad es algo que inmediatamente vas a agradecer.</p><p>Y bueno, si lo piensas un poco, no los culpo. El “fácil de beber” es un argumento de venta muy muy poderoso en el mundo del vino y en otros muchos contextos. Nos gustan las películas fáciles de ver, los libros fáciles de leer, los trabajos fáciles de hacer y, por supuesto, las personas fáciles de tratar.</p><p>Sí. Lo fácil suele ser muy popular, incluso cuando nos referimos a las personas.</p><p>El “es muy fácil de beber” es el equivalente vinícola de decir:</p><p>—Es simpático, no da lata, te va a caer bien.</p><p>Queremos gente fácil de tratar del mismo modo que queremos vinos fáciles de beber: suaves, complacientes y disponibles para adaptarse a nuestras expectativas. Claro que a todos nos gustan las personas fáciles de beber. Que sean amables, ligeras y te hagan sentir cómodo. Estar con alguien agradable y fácil de tratar nos hace sentir bien y eso es una gran cualidad.</p><p>Para mí el problema no está en la facilidad, sino en convertirla en una descripción absoluta, mágica y suficiente para describir algo bueno. Como si su mayor virtud fuera agradar, no incomodar y hacerte sentir bien de inmediato.</p><p>Queremos conversaciones fluidas, relaciones sin conflicto y opiniones que no nos cuestionen. Queremos personas que escuchen, sonrían y se adapten al ambiente sin alterar demasiado el sabor de nuestra vida.</p><p>Pero algunas de las personas más interesantes no son fáciles de tratar.</p><p>Pueden ser serias, intensas, reservadas o difíciles. No reaccionan a todas tus historias con entusiasmo. No se ríen automáticamente de cada chiste. Tienen límites, rarezas y opiniones propias. Incluso pueden cometer el atrevimiento de decirte lo que piensan cuando se los preguntas.</p><p>No siempre sabes cómo tomarlas. Como algunos vinos.</p><p>Hay vinos que tampoco buscan agradar desde el primer sorbo. Tienen una acidez que despierta, taninos que agreden y aromas que no sabemos nombrar. Pueden parecer cerrados, ásperos o difíciles. Curiosamente ésos, y no los fáciles, suelen ser los que más recuerdas y no porque te hayan gustado inmediatamente, sino porque te obligaron a detenerte y preguntarte si te gustaron o no. He ahí lo interesante.</p><p>Lo mismo nos pasa con las personas.</p><p>Las que no son tan dulces ni complacientes, las que te hicieron ver algo de otra manera, las que te desafiaron y te obligaron a pensar; son, aunque incómodas, imposibles de ignorar y las que suelen quedarse más tiempo en la memoria.</p><p>Definitivamente el “fácil de beber” no describe tanto a los vinos ni a las personas como lo hacen las expectativas que tenemos sobre ellos</p><p>No estoy proponiendo que cada copa de vino o cada conversación deba convertirse en un desafío intelectual. Hay días para un vino complejo y días para uno que simplemente refresque y acompañe. Hay días para conversaciones profundas y otros en los que solo queremos relajarnos, reírnos y no cuestionar el sentido de nuestra existencia</p><p>Pero la facilidad también tiene su momento. Sólo me gustaría que dejemos de utilizarla como una descripción magna, absoluta y suficiente para describir virtud.</p><p>Creo que, de vez en cuando, vale la pena elegir un vino que no sea tan fácil y que nos obligue a prestar atención. Y definitivamente también vale la pena conservar cerca a algunas personas que, con carácter, límites y rarezas, nos incomoden y nos hagan crecer.</p><p>Tal vez no sean para todas las ocasiones y seguramente no le gusten a todo el mundo.</p><p>Pero ¿desde cuándo fácil es sinónimo de memorable?</p>$cyr$,
  $cyr$Hay una expresión en el argot del vino que me molesta un poco: “Es muy fácil de beber”. Quien la dice suele hacerlo con una sonrisa, como si acabara de anunciar una cualidad extraordinaria. —Pruébalo, te va a gustar.$cyr$, $cyr$Es muy fácil de beber. ¿Fácil de beber? El agua es fácil de beber.$cyr$,
  $cyr${"izq":{"url":"/fotos/copas.webp","chica":"/fotos/copas-800.webp","w":1500,"h":760,"x":50,"y":40,"alt":"Copas de vino blanco, rosado y tinto sobre la mesa"},"centro":{"url":"/fotos/descorche.webp","chica":"/fotos/descorche-800.webp","w":1600,"h":1066,"x":52,"y":0,"alt":"Caro descorcha una botella de vino espumoso"},"der":{"url":"/fotos/decantar.webp","chica":"/fotos/decantar-800.webp","w":1484,"h":920,"x":50,"y":35,"alt":"Vino tinto al servirse en un decantador"},"portada":{"url":"/fotos/copa.webp","chica":"/fotos/copa-800.webp","w":1066,"h":1600,"x":60,"y":34,"alt":"Caro observa una copa de vino tinto en la cava"}}$cyr$::jsonb,
  'publicado', '2026-08-06', false)
on conflict (slug) do nothing;

insert into public.articulos (slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, fotos, estado, publicado_en, avisar) values (
  'italia-empieza-en-el-po', $cyr$Italia empieza en el Po$cyr$, 2, $cyr$Y la certeza de que aquí el lugar lo cambia todo.$cyr$,
  $cyr$<p>Ayer me fui a Italia</p><p>Bueno, no literalmente. Pero en Ronda de Vinos comenzamos el <em>Ciclo de Italia</em> y, como los viajes primero se desean, luego se planean y sólo después se recorren, la ruta de este viaje maravilloso comenzó a tomar forma ayer y empezó en el norte, en el que enigmáticamente llamaron el <em>Valle del Po</em></p><p>Empezamos el viaje sobrevolando Italia, viéndola desde arriba, una península larga, estrecha, montañosa, rodeada de mar y cubierta de viñedos casi de punta a punta. Un país que parece empeñado en complicarle la vida a cualquiera que intente aprenderse sus vinos: 20 regiones, cientos de denominaciones y una colección de uvas autóctonas Nebbiolo. Barbera. Sangiovese. Montepulciano, Moscato. Arneis. Cortese, que te dan un baño de humildad si creías saber mucho de vinos conociendo un poco a la Cabernet, Merlot y Chardonnay</p><p>Pero detrás de esa avalancha de nombres hay algo mucho más bonito: en Italia, el vino pertenece al lugar. Cambian las montañas, cambia el clima, cambia la uva, cambia la comida, cambia el vino. Aquí no basta con preguntar ¿qué uva es?  Hay que preguntar de dónde viene, cómo se llama ese pequeño pedazo de tierra, qué se come ahí y, probablemente, qué lleva haciendo la familia que lo produce durante  generaciones.</p><p>Pero apenas estamos calentando y como por algo hay que empezar, lo hicimos en el <em>Piamonte</em>, al pie de las montañas</p><p>El río Po, el más largo de Italia, nace en los Alpes, y atraviesa el norte del país de oeste a este hasta llegar al Adriático. A su alrededor se extiende la gran llanura del Po, rodeada por algunos de los paisajes vitivinícolas más importantes de Italia.</p><p>Alpes, Apeninos, colinas, niebla y viñedos. Nos ayuda a entender por qué aquí el lugar importa tanto y el porqué de que, sólo en el Piemonte, haya decenas de estilos y denominaciones de origen, que empezaron a aparecer conforme nos adentrábamos en la región</p><p>El zoom de ayer llegó hasta las colinas de Langhe y Monferrato,</p><p>Yo estaba expectante y ansiosa por saber más de la Nebbiolo en todas sus formas pues, en mi inexperto cuaderno, la tenía anotada como la “representante oficial” del Piamonte…. Pero yo era ingenua e inocente y la noche era joven..Lo supe cuando empezó el festín.</p><p>Angie y Dany tenían en su mesa un blanco Langhe DOC Favorita 2024. Pablo nos contó que la Favorita es la expresión piamontesa de la Vermentino. Ellas nos hablaron de la cáscara de lima, lo cítricos y las flores blancas, de su carácter seco y de su frescura. “Buscar un Langhe DOC Favorita”, apunté apurada</p><p>Luego Julieta y Abel hicieron un zoom adicional  y nos compartieron su maravillosa cata de otro blanco piamontés, un DOCG Roero Arneis 2024,  y nos contaron del limón amarillo,  del heno y la manzanilla, de su cremosidad y acidez chispeante, que hizo que incluyera en mi pocket list el probar algún día el pescado Orange roughly en salsa de citricos que sugirieron como maridaje.</p><p>La siguiente parada fue Monferrato, y llegó en rosado.</p><p>Edith nos habló del Monferrato DOC Chiaretto 2023, un interesante vino rosado con sangrado, seco, fresco y aromático, mostrándonos las múltiples personalidades vinícolas que puede tener una región que territorialmente es más pequeña que Nayarit.</p><p>Y finalmente, ahora sí, llegó el tinto, abrí mi botella, una Langhe DOC Nebbiolo 2024 de CA del BAIO, que compartí virtualmente con Marina, Norma y Edith, seguramente con alguien más que no alcance a anotar. Julieta abrió un Cren del Gufo</p><p>Aunque cada uno tenía sus peculiaridades, uno más rústico y tánico que el otro, ambos tenían un denominador común:  la Nebbiolo, que más adelante en el curso encontraremos detrás de algunos de los vinos más célebres —y serios— de Italia, llegaría en una expresión más joven, más directa y menos solemne, pero no por ello menos interesante y compleja</p><p>En nariz aparecieron enseguida muchas de las pistas que ya nos sugería la ficha: cereza y frambuesa, pétalos de rosa, tierra húmeda, té negro, hojarasca y regaliz. En boca se mostró seco, con acidez marcada y una astringencia tosca muy interesante además del cuerpo y persistencia que le daban estructura y equilibrio.</p><p>La verdad tanta complejidad y carácter me sorprendieron, no me esperaba que todo eso viniera de una copa cuyo color, pálido y delicado, parecía anunciar mucho menos.</p><p>Un poco más tarde apareció el fancy Pio Cesare Langhe Nebbiolo 2022, que entre la cata de Dany y los elogios de Pablo terminó por antojarnos a todos. Compartía con los anteriores esa apariencia clara y translúcida, la cereza y los pétalos de rosa, pero aquí la fruta se mostarba más madura y profunda, tonos herbales y terrosos más marcados, taninos más firmes y una mayor sensación de cuerpo y persistencia.</p><p>Lo interesante fue que en unos el vino nos dijo "mira qué aromatico , delicado y fresco puedo ser" y en el otro "mira qué estructura puedo llegar a desarrollar" Espectacular</p><p>Parece que así es la Nebbiolo, maravillosamente contradictoria y encantadora. En lo personal me gustó conocerla así, joven y sin demasiada ceremonia, antes de encontrarla la próxima semana convertida en Barolo o Barbaresco.  Fue un poco como una primera cita, donde todavía no sabes demasiado, pero alcanzas a ver suficientes pistas para despertar el gusto y la curiosidad. El Pio Cesare no hizo más que azuzar la intriga. Quiero saber más</p><img src="/fotos/mapa-piamonte.webp" alt="Mapa ilustrado del Valle del Po y el Piamonte con Roero, Langhe y Monferrato" width="723" height="481"><p>La próxima semana seguiremos caminando y nos vamos a adentrar un poco más en el Piamonte. Mismas uvas, otras reglas o mismas reglas y otras uvas. Porque en Italia ya empezamos a entender que en el vino no sólo importa el con qué, sino el cómo y el en donde: la magia del terroir</p><p>Hoy apenas llegamos y nos fuimos</p><p>Y ya quiero volver.</p>$cyr$,
  $cyr$Ayer me fui a Italia. Bueno, no literalmente. Pero en Ronda de Vinos comenzamos el Ciclo de Italia y, como los viajes primero se desean, luego se planean y sólo después se recorren,$cyr$, $cyr$la ruta de este viaje maravilloso comenzó a tomar forma ayer y empezó…$cyr$,
  $cyr${"izq":{"url":"/fotos/decantar.webp","chica":"/fotos/decantar-800.webp","w":1484,"h":920,"x":50,"y":35,"alt":"Vino tinto al servirse en un decantador"},"centro":{"url":"/fotos/copa.webp","chica":"/fotos/copa-800.webp","w":1066,"h":1600,"x":42,"y":40,"alt":"Caro observa una copa de vino tinto en la cava"},"der":{"url":"/fotos/mapa-piamonte.webp","chica":"/fotos/mapa-piamonte-800.webp","w":723,"h":481,"x":55,"y":60,"alt":"Mapa ilustrado del Valle del Po y el Piamonte con Roero, Langhe y Monferrato"},"portada":{"url":"/fotos/descorche.webp","chica":"/fotos/descorche-800.webp","w":1600,"h":1066,"x":50,"y":0,"alt":"Caro descorcha una botella de vino espumoso"}}$cyr$::jsonb,
  'publicado', '2026-08-09', false)
on conflict (slug) do nothing;

insert into public.articulos (slug, titulo, corte, bajada, cuerpo, corto, corto_negritas, fotos, estado, publicado_en, avisar) values (
  'espana-la-belleza-de-un-mapa-imperfecto', $cyr$España, la belleza de un dibujo imperfecto$cyr$, null, $cyr$$cyr$,
  $cyr$<p>Tengo 3 semanas peleándome con el mapa de España.</p><p>En nuestro curso de Sommelier, empezamos a estudiar España, uno de los grandes referentes del vino del Viejo Mundo, con una gran diversidad de uvas, regiones y algunas de las denominaciones de origen más reconocidas en el mundo.</p><p>Como era de esperarse, tanta historia y diversidad, viene con su respectiva dosis de complicación.</p><p>Pues resulta que, en España, aunque tiene 17 comunidades autónomas, hay 69 denominaciones de origen, 26 Vinos de Pago y 7 Vinos de Calidad. Además, todas esas categorías fueron agrupadas democráticamente en la comunidad europea bajo un gran paraguas que las bautizó a todas por igual como DOP. Para acabar pronto, para Europa, España tiene 102 DOPs.</p><p>Por otro lado, hay más de 40 IGPs o Vinos de la Tierra, con un vínculo geográfico un poco más flexible y que juegan en otra categoría. Algo así como la Liga Nacional y la Liga Americana, todas participan en España, pero juegan en series distintas.</p><p>Hasta ahí iba bien y hasta pude aceptar rápidamente que una comunidad autónoma tenga varias DOs y varias IGPs. Después de todo, hay muchas más denominaciones que comunidades y si California tiene a los Dodgers de LA, los Gigantes de San Francisco y los Padres de San Diego ¿por qué Aragón no podría tener 4 DOs?</p><p>Lo que me empezó a estresar fue el descubrir que también funciona al revés: hay DOs que se extienden por más de una comunidad autónoma. Es decir, hay denominaciones que les importa muy poco la raya del mapa que indica claramente donde empieza y termina políticamente una región.</p><p>Resulta que la archiconocida DOCa Rioja pertenece, no sólo a la comunidad La Rioja, sino que se extiende por País Vasco y Navarra; la famosa DO Cava no sólo está en Cataluña, sino que salpica a 6 comunidades más que también saben hacer espumosos con el método tradicional. Y ni hablar de la DO Jumilla que se reparte entre Murcia y Castilla-La Mancha; y ni siquiera fifty-fifty, para al menos ser políticamente correcta, sino que sus límites responden a fronteras naturales donde su uva, la Monastrell, se siente cómoda y donde a ella y a los “jumilleros” les tiene sin cuidado que para cumplir las leyes y aplicar a su manera el mantra uva–región–proceso haya que atravesar dos comunidades autónomas.</p><p>En fin. He de confesar que todas esas “excepciones” me molestaban un poco. Sobre todo, después de arrugar 15 hojas (casi una por comunidad) intentando hacer a mano el dichoso “esquema de España” y de darme cuenta de que Claude, ChatGpt y Copilot, son más artificiales que inteligentes cuando les pedimos ayuda.</p><p>Pero bueno, en algún punto dejé de pelearme con las excepciones y empecé a sospechar que el problema no era el mapa. Estaba, otra vez, intentando meter al vino dentro del esquema cuadrado de “lo que debe ser”, buscando fronteras claras, coordenadas precisas, cada DO dentro de su comunidad y cada comunidad con sus DOs, sin invasiones de leyes, nombres ni territorios.</p><p>Cuando finalmente me resigné a que los mapas no son cuadrados, paradójicamente todo se aclaró y pude avanzar un poco.</p><p>Respiré profundo y me puse en el lugar de un vino.</p><p>A ver, si yo fuera una uva, ¿de verdad me importaría la línea gruesa que alguien dibujó sobre un mapa? ¿O me importarían mucho más el río que pasa cerca, la montaña que me protege, la orientación de la ladera, el viento, la lluvia y las horas de sol?</p><p>Por otro lado, si yo fuera un vitivinicultor español y mi familia llevara generaciones haciendo vino en Viana, Laguardia y Haro, ¿cambiaría realmente mi relación con esa tierra porque hoy el mapa político coloque a mis pueblos en 3 comunidades distintas?</p><p>Y la respuesta llegó sola: NO.</p><p>Una frontera política puede decir exactamente dónde termina una comunidad autónoma y empieza otra, pero el paisaje y la tradición no funciona así. El suelo no cambia de composición al cruzar una raya. Las montañas continúan y los ríos siguen su camino. Las costumbres se mezclan y las familias siguen haciendo vino como lo han hecho durante generaciones., con mapa o sin él.</p><p>El terroir, es el terroir, punto. Diga lo que diga el mapa.</p><p>Cuando lo entendí, dejé de arrugar hojas y de pelearme con la IA. Dibujé feliz las DOs con sus nombres y sus uvas. Unas más grandes, otras más pequeñas y más arriba o más abajo de donde deberían, pero todas ahí, para mí claras y reconocibles dentro de un mapa con fronteras desdibujadas y, definitivamente, imperfecto.</p><p>¡Y me encantó el resultado!, porque ahí, una vez más, en mi estudio del vino, con un mapa lejos de ser exacto y preciso, encontré analogías con la vida misma.</p><p>Entendí que las fronteras, las definiciones y las clasificaciones sirven, y mucho, pero también, muchas veces, sus límites no nos ayudan a entender el mundo. Es como cuando en primaria nos explicaban el cuerpo humano dibujando el aparato digestivo en amarillo, el respiratorio en azul y el circulatorio en rojo. El dibujo funcionaba perfecto para empezar, pero ningún médico cree que dentro de nosotros todo esté realmente separado por colores.</p><p>Con los mapas y con la vida pasa algo parecido. La realidad tiene mucho menos definidos sus bordes de los que nos empeñamos en dibujarle, aunque nos encante clasificar y encerrar en categorías a regiones, vinos y personas.</p><p>Poque sí, seguramente de manera inconsciente y aunque nos cueste reconocerlo, solemos meter a las personas en clasificaciones acotadas y perfectamente definidas con una etiqueta que lo identifica.</p><p>Es introvertido, racional, simpático, amargado, irreverente, inteligente, emocional, conservador, arriesgado, disciplinado, sensible, frío, creativo, complicado, intenso, irresponsable.</p><p>Sin contar las etiquetas que vienen con profesión incluida.</p><p>Es ingeniero, cuadrado, lógico, frío. Es músico, bohemio, irreverente, caótico. Es médico, racional, escéptico, altivo</p><p>Pero la vida real es distinta. Podemos ser racionales y supersticiosos en pequeñas dosis, necesitar estructura y disfrutar profundamente lo impredecible. Ser tremendamente prácticos para algunas cosas y absolutamente emocionales para otras. Podemos pasar buena parte de la vida hablando de números y emocionarnos con una melodía, una pintura o al descubrir pétalos de rosa y alquitrán coexistiendo en una copa que se supone sólo huele a vino.</p><p>En la vida real, nuestro mapa no es una suma de casillas perfectamente delimitadas y excluyentes, sino una mezcla bastante más compleja y rica, en la que el resultado es mucho más que la suma de las partes que lo integran, y aunque esas partes estén “divididas” por líneas imaginarias, difusas y grises, se enriquecen y complementan entre sí. Y son precisamente esas líneas grises, las que nos hace únicos y especiales, donde aparece nuestra identidad, lo que nos hace diferentes y reconocibles, nuestro “terroir” personal.</p><p>Tal vez nos parecemos más a esas denominaciones que tanto trabajo me costó dibujar en el mapa. Hay quienes parecen muy fáciles de ubicar —o eso creemos— en una región acotada, y otros que, como Rioja, pertenecen a más de un territorio al mismo tiempo y construyen una identidad única: un ingeniero que se emociona con el arte, un contador fascinado por la historia, un chef que devora libros, un músico amante del orden, un médico sommelier.</p><p>Tener varias facetas no nos hace incoherentes, como tampoco una DO pierde identidad porque atraviese una línea administrativa. Sólo significa que nuestra geografía personal es bastante más compleja que un conjunto de características y las líneas con la que intentamos delimitarlas.</p><p>Después de varios días dibujando mapas de España, creo que finalmente estoy entendiendo que las líneas son necesarias, pero no suficientes, para comprender sus vinos. También entendí que, como nosotros, el vino puede pertenecer a un lugar sin quedar completamente definido por los límites que alguien decidió trazar. Puede compartir territorio, atravesar fronteras, cambiar de nombre y seguir conservando su esencia.</p><p>Al fin de cuentas, lo importante es entender que, como el vino, aunque necesitemos el mapa para saber dónde estamos y adonde queremos ir, sus fronteras nunca nos definirán del todo. Porque nuestra identidad, nuestro terroir, no existe gracias al mapa. Ocurre a pesar de él</p><p>Me alegra haberlo entendido antes de empezar Italia</p><img src="/fotos/mapa-espana.webp" alt="Mapa de España con sus denominaciones de origen y uvas" width="727" height="543">$cyr$,
  $cyr$Tengo 3 semanas peleándome con el mapa de España. En nuestro curso de Sommelier, empezamos a estudiar España, uno de los grandes referentes del vino del Viejo Mundo, con una gran diversidad de uvas,$cyr$, $cyr$regiones y algunas de las denominaciones de origen más reconocidas en el mundo.$cyr$,
  $cyr${"izq":{"url":"/fotos/copa.webp","chica":"/fotos/copa-800.webp","w":1066,"h":1600,"x":50,"y":38,"alt":"Caro observa una copa de vino tinto en la cava"},"centro":{"url":"/fotos/espumoso.webp","chica":"/fotos/espumoso-800.webp","w":1066,"h":1600,"x":42,"y":20,"alt":"Caro brinda con una copa de vino rosado espumoso"},"der":{"url":"/fotos/mapa-espana.webp","chica":"/fotos/mapa-espana-800.webp","w":727,"h":543,"x":60,"y":30,"alt":"Mapa de España con sus denominaciones de origen y uvas"},"portada":{"url":"/fotos/copas-portada.webp","chica":"/fotos/copas-portada-800.webp","w":1920,"h":929,"x":60,"y":50,"alt":"Copas de vino blanco, rosado y tinto sobre la mesa","sin_degradado":true}}$cyr$::jsonb,
  'publicado', '2026-09-16', false)
on conflict (slug) do nothing;

