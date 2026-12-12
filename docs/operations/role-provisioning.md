# Provisionner un rôle Hlang

Le rôle est écrit uniquement dans le `app_metadata` Supabase, jamais dans `user_metadata`. La commande utilise le secret Supabase côté serveur et ne doit être exécutée que depuis un environnement de confiance.

Depuis `backend/api` :

```bash
export SUPABASE_URL="https://<project-ref>.supabase.co"
export SUPABASE_SERVICE_ROLE_KEY="<server-only-service-role-key>"

go run ./cmd/set-role --email "georgeskorogone1@gmail.com" --role language_author
go run ./cmd/set-role --email "georgeskorogone1@gmail.com" --role language_author --apply
```

La première commande est une simulation sans écriture. La seconde applique le rôle après vérification que l’utilisateur existe et que son adresse e-mail est confirmée. Les autres champs de `app_metadata` et les rôles déjà présents sont conservés.

Après l’opération, l’utilisateur doit se déconnecter puis se reconnecter (ou renouveler sa session) pour recevoir les nouveaux claims du JWT.

Rôles autorisés par cet outil : `language_author` et `language_reviewer`. L’attribution de `language_admin` reste volontairement hors de cette commande.
