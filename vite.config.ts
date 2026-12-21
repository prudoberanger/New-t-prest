import { defineConfig } from 'vite'
import { fileURLToPath } from 'node:url'
import { resolve } from 'node:path'

declare const process: { env: Record<string, string | undefined> }

const root = fileURLToPath(new URL('.', import.meta.url))

// Hôtes supplémentaires autorisés pour les aperçus distants (liste séparée par des virgules).
const extraAllowedHosts = (process.env.VITE_ALLOWED_HOSTS ?? '')
  .split(',')
  .map((host) => host.trim())
  .filter(Boolean)

// Sert /admin et /admin/ sur la page d'administration.
function adminRoute() {
  return {
    name: 'tpresta-admin-route',
    configureServer(server: { middlewares: { use: (fn: (req: { url?: string }, res: unknown, next: () => void) => void) => void } }) {
      server.middlewares.use((req, _res, next) => {
        if (req.url === '/admin' || req.url === '/admin/') req.url = '/admin/index.html'
        next()
      })
    },
  }
}

export default defineConfig(({ command }) => ({
  // Chemins relatifs : le site publié fonctionne à la racine (Vercel) comme
  // sous /New-t-prest/ (GitHub Pages), y compris les fichiers de langue.
  base: command === 'build' ? './' : '/',
  server: {
    host: '0.0.0.0',
    port: 3000,
    strictPort: true,
    allowedHosts: extraAllowedHosts.length > 0 ? extraAllowedHosts : undefined,
  },
  plugins: [adminRoute()],
  build: {
    // Dossier publié par GitHub Pages (branche main, répertoire /docs).
    outDir: 'docs',
    emptyOutDir: true,
    rollupOptions: {
      input: {
        main: resolve(root, 'index.html'),
        admin: resolve(root, 'admin/index.html'),
      },
    },
  },
}))
