import { defineConfig } from 'astro/config';
import vercel from '@astrojs/vercel';
// Vercel tells us the public address; it follows the custom domain automatically once there is one.
const dominio = process.env.SITE_URL || (process.env.VERCEL_PROJECT_PRODUCTION_URL && `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}`);
export default defineConfig({ site: dominio || undefined, adapter: vercel(), trailingSlash: 'never', security: { checkOrigin: false }, build: { inlineStylesheets: 'always' }, devToolbar: { enabled: false } });
