# Hlang — identité et profils

## Décision d'architecture

Hlang utilise **Supabase Auth** comme fournisseur d'identité. Supabase gère les méthodes
de connexion, les sessions et le cycle de renouvellement des jetons. L'API Go reste
l'autorité métier : elle vérifie chaque access token et mappe l'identité Supabase
vers un UUID interne Hlang.

L'identité externe est le couple exact `iss` (issuer) + `sub` (subject).
Le UUID interne Hlang reste la référence des contributions, médias, révisions
et validations. L'adresse e-mail n'est jamais une clé d'identité.

## Flux cible

1. Flutter utilise le SDK Supabase pour démarrer une connexion avec le flux
   Authorization Code + PKCE et les redirections mobiles autorisées.
2. Supabase Auth retourne une session contenant access token et refresh token.
3. Flutter conserve les jetons dans `AuthTokenStore` (Keystore/Keychain).
   Ils ne sont jamais placés dans Continuum, SharedPreferences, les logs ou
   les analytics.
4. Flutter envoie uniquement l'access token à l'API Go dans
   `Authorization: Bearer`.
5. Go vérifie la signature via le JWKS public Supabase
   (`{issuer}/.well-known/jwks.json`), l'issuer exact, l'audience
   `authenticated`, l'expiration, le not-before et le sujet.
6. L'API exige également `role=authenticated` et
   `is_anonymous=false`. Les sessions anonymes Supabase ne créent donc pas
   de compte Hlang.
7. Le serveur résout `(iss, sub)` vers un UUID Hlang. Le client ne choisit
   jamais cet UUID.
8. `GET /v1/me` retourne uniquement le profil Hlang de l'identité authentifiée.

## Vérification JWT et clés de signature

L'API n'utilise pas de secret Supabase pour valider les utilisateurs. Elle
utilise exclusivement les clés publiques JWKS et vérifie les claims du token.
La configuration attend :

- `OIDC_ISSUER=https://<project-ref>.supabase.co/auth/v1`
- `OIDC_AUDIENCE=authenticated`

Le projet Supabase doit disposer d'une clé de signature asymétrique active
(ES256 ou RS256). Les jetons signés uniquement avec l'ancien secret symétrique
HS256 ne peuvent pas être vérifiés à partir d'un JWKS public. Lors d'une
rotation, garder l'ancienne clé disponible pendant la période de transition
et jusqu'à expiration des jetons qu'elle a signés.

Les champs de `user_metadata` sont modifiables par l'utilisateur : ils peuvent
servir uniquement de valeur initiale pour le nom affiché. Ils ne doivent
jamais participer à une décision d'autorisation ou de rôle.

## Modèle de données

- `user_accounts`: compte interne et statut.
- `user_identities`: identité externe. La contrainte unique sur
  `(issuer, subject)` empêche les doublons pour une même identité.
- `user_profiles`: données de profil modifiables, séparées des identifiants
  d'authentification.

Aucun jeton brut Supabase n'est stocké en base. Le compte et le profil sont
créés dans une transaction lors du premier accès authentifié. Une collision
d'identité est résolue par la contrainte unique.

## Règles de sécurité obligatoires

- Ne jamais accepter un algorithme JWT choisi librement par le token.
- Ne jamais faire confiance à `email` comme identifiant stable.
- Ne jamais accepter `iss`, `sub`, rôle ou UUID utilisateur depuis le client.
- Refuser les jetons expirés, mal signés, d'un mauvais issuer/audience ou sans
  sujet.
- Refuser les jetons Supabase anonymes pour les routes qui créent un compte.
- Ne jamais utiliser `user_metadata` pour les permissions.
- Ne pas journaliser les en-têtes Authorization, jetons, codes OAuth ou secrets.
- Le statut `suspended` ou `deleted` bloque l'accès même si le jeton est valide.
- Les routes de lecture du corpus public restent accessibles sans connexion.

## Configuration nécessaire avant d'activer le login

Le projet Supabase dédié à Hlang doit être identifié. Il faudra ensuite configurer
les méthodes de connexion, les URLs de redirection mobiles, la clé de signature
asymétrique, puis les variables du backend. Aucun secret service-role/secret ne
doit être embarqué dans Flutter.

La migration SQL `004_user_identity_profiles.sql` n'a pas été appliquée à une
base distante. Elle doit être exécutée explicitement sur le bon environnement,
après vérification de l'identifiant du projet et de l'état des migrations.
