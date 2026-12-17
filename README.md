# T-Presta

Application bancaire de démonstration, reconstruite à partir du fichier `tpresta_v7.html` d'origine en conservant exactement son design et son code.

- `index.html` : espace client (connexion uniquement) — CSS et JavaScript directement dans le fichier, comme l'original.
- `admin/index.html` : console d'administration servie sur `/admin` — création de compte avec choix de la devise, liste des comptes, réinitialisation de la démo.

## Démarrage

```bash
npm install
npm run dev      # http://localhost:3000 (admin : http://localhost:3000/admin)
npm run build    # génère dist/
```

## Comptes de démonstration

| Espace | Identifiants |
| --- | --- |
| Client (EUR) | `client@t-presta.app` · PIN `1234` · code d'activation `123456` |
| Client (CZK) | `jakub@t-presta.app` · PIN `4321` · code d'activation `654321` |
| Admin | `admin@t-presta.app` · `admin1234` |

## Fonctionnement

Les comptes et les transactions sont stockés dans une vraie base de données Supabase (projet « T-presta », tables `accounts` et `transactions`). L'application appelle des fonctions RPC (`tp_login`, `tp_get_account`, `tp_list_accounts`, `tp_create_account`, `tp_transactions`, `tp_transfer`, `tp_add_transaction`, `tp_settle`, `tp_reset`) avec la clé publiable définie dans `public/supabase-config.js`. Les tables sont protégées par RLS : la clé publiable ne peut pas les lire directement.

Il n'y a plus de stockage local des données : le navigateur ne garde que la session en cours (`sessionStorage`) et la préférence de thème (`localStorage`).

Un virement débite immédiatement le solde, crée une transaction au statut « En cours », puis celle-ci passe automatiquement à « Échoué » après 5 minutes. Le montant est alors recrédité et une ligne « Virement échoué — remboursement » apparaît dans l'historique, pour que la démo reste cohérente.

Les comptes créés depuis l'admin s'ouvrent dans la langue choisie (français, anglais, allemand, espagnol, italien — les seules langues réellement traduites dans l'interface) et dans sa devise.

L'application est installable (PWA) : `manifest.webmanifest`, service worker `sw.js` et icônes dans `public/`.
