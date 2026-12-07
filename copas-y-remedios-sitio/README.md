# Copas y Remedios: website

Public site, blog and admin panel. Built with Astro, hosted on Vercel, with Supabase for the database, login and photos.

| Address | What it is |
| --- | --- |
| `/` | Home |
| `/blog` | Blog, approved design |
| `/blog/title-of-the-article` | Full article |
| `/suscribete` | Newsletter form |
| `/baja` | Cancel subscription (linked from every email) |
| `/admin` | Caro's panel |

Until Supabase is connected, the site shows the 7 original articles from `contenido/articulos.json`, and `/admin` shows a message asking to connect it.

## Setup

### 1. Supabase
1. Create a project at supabase.com. Region: **East US (North Virginia)**, close to Vercel's default servers.
2. **SQL Editor > New query**: paste all of `supabase/1-instalar.sql` and press **Run**. This creates the database, its security rules, the photo storage and the 7 articles.
3. **Authentication > Users > Add user > Create new user**: `copasyremedios@gmail.com`, choose a password, and mark **Auto Confirm User**. That email gets permission to publish automatically.
4. To let another person publish, create their account the same way and run `supabase/2-dar-acceso.sql` with their email.
5. **Authentication > Sign In / Providers**: turn off **Allow new users to sign up**.
6. **Project Settings > API Keys**: copy the project URL and the **publishable** key. Never use the secret key in this project.

### 2. GitHub
Upload this folder to a **private** repository. The Garet license does not allow giving the font files away publicly.

### 3. Vercel
1. **Add New > Project** and import the repository. Vercel detects Astro by itself.
2. Press **Deploy**. The connection to Supabase is already in `src/lib/config.js`; no settings are needed.

### 4. Last step in Supabase
**Authentication > URL Configuration**: put the Vercel address in **Site URL**, and `https://that-address/admin` in **Redirect URLs**. "Olvidé mi contraseña" needs this.

## Emails to subscribers
Emails go out from `copasyremedios@gmail.com`. Every 5 minutes the database checks whether there is something to send and calls the Supabase function in `supabase/functions/correo`, which hands the emails to a small Google Apps Script in that Gmail account. No app password or 2-Step Verification is needed. Free Gmail allows 100 emails a day this way, so the system sends 90 and continues the next day.
1. With that Gmail account, open script.google.com, create a project and paste `supabase/functions/correo/gmail-apps-script.js`. Run `probar` once to give permission.
2. **Deploy > New deployment > Web app**. Execute as: **Me**. Who has access: **Anyone**. Copy the address.
3. Save that address in Supabase as the Edge Function secret `GMAIL_SCRIPT_URL`. Treat it like a password.
4. Deploy the function with **Verify JWT** off (it checks its own key), then run in the SQL Editor, with the real addresses:
   `insert into public.ajustes values ('sitio', 'https://THE-SITE'), ('funcion_correo', 'https://THE-PROJECT.supabase.co/functions/v1/correo') on conflict (clave) do update set valor = excluded.valor;`

## Work on it locally
`npm install`, copy `.env.example` to `.env` with the two values, then `npm run dev`.
