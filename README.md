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
| Admin | `admin@t-presta.app` · mot de passe non publié (fichier privé `admins.json`) |

## Fonctionnement

Les comptes et les transactions sont stockés dans une vraie base de données Supabase (projet « T-presta », tables `accounts`, `transactions`, `admins` et `admin_sessions`). L'application appelle des fonctions RPC avec la clé publiable définie dans `public/supabase-config.js`. Les tables sont protégées par RLS : la clé publiable ne peut pas les lire directement.

Côté client : `tp_login`, `tp_get_account`, `tp_transactions`, `tp_transfer`, `tp_settle`. Un client peut se connecter depuis n'importe quel téléphone ou ordinateur avec son e-mail et son PIN : tout est vérifié sur le serveur, rien n'est lié à l'appareil.

Côté admin : `tp_admin_login` vérifie l'e-mail et le mot de passe (haché avec bcrypt) et renvoie un jeton de session stocké dans `admin_sessions` (12 h). `tp_list_accounts`, `tp_create_account`, `tp_add_transaction`, `tp_regenerate_code` et `tp_reset` exigent ce jeton et échouent sans lui. Le code d'activation d'un nouveau compte est généré automatiquement par le système (14 caractères alphanumériques, majuscules et minuscules, ex. `wAAeKYdi4QFhKu`) ; l'admin le copie pour le transmettre au client. En cliquant sur un compte dans la liste, l'admin voit son code d'activation et peut le copier ou en générer un nouveau. Chaque admin ne voit et ne gère que les comptes qu'il a créés (`accounts.owner_admin_id`). 21 comptes admin existent : `admin@t-presta.app` (principal) et `admin1@t-presta.app` à `admin20@t-presta.app`.

Il n'y a plus de stockage local des données : le navigateur ne garde que la session en cours (`sessionStorage`) et la préférence de thème (`localStorage`).

Un virement débite immédiatement le solde, crée une transaction au statut « En cours » avec une échéance à 5 minutes (`fail_at`), puis celle-ci passe automatiquement à « Échoué » à cette échéance, que quelqu'un soit connecté ou non : un job `pg_cron` (`tp_settle_due_transfers`, toutes les secondes) appelle `tp_settle()`, et `tp_get_account` / `tp_transactions` le font aussi à chaque lecture. Le montant est alors recrédité et une ligne « Virement échoué — remboursement » apparaît dans l'historique, pour que la démo reste cohérente. L'heure du remboursement et de la mise à jour est `fail_at`, l'heure exacte des 5 minutes.

Les comptes créés depuis l'admin s'ouvrent dans la langue choisie (24 langues traduites : fr, en, de, es, it, pt, nl, pl, ro, cs, hu, sv, el, da, fi, sk, hr, bg, no, sr, sl, et, lv, lt) et dans sa devise. Traductions dans `public/i18n-a.js`, `i18n-b.js` et `i18n-c.js`.

L'application est installable (PWA) : `manifest.webmanifest`, service worker `sw.js` et icônes dans `public/`.

## Site en ligne et sauvegarde

Le site est publié par GitHub Pages depuis le dossier `docs/` de la branche `main` (généré par `npm run build`) :

- Client : https://prudoberanger.github.io/New-t-prest/
- Admin : https://prudoberanger.github.io/New-t-prest/admin/

Le site fonctionne donc même si l'espace de travail Freebuff est supprimé : le code est dans le dépôt GitHub et la base de données est dans Supabase (projet « T-presta »), deux services externes. Une sauvegarde du schéma est dans `supabase/schema.sql`.
