# Hlang — identité et profils

## Décision d'architecture

Hlang utilise OpenID Connect (OIDC) pour authentifier les personnes. Le fournisseur
d'identité est interchangeable : l'application ne gère pas elle-même les mots de
passe et ne fait jamais confiance à un identifiant utilisateur transmis dans le
corps ou les paramètres d'une requête.

L'identité externe est le couple exact `iss` (issuer) + `sub` (subject).
Le UUID interne Hlang est stable et reste la référence des contributions, médias,
révisions et validations.

## Flux cible

1. Flutter lance Authorization Code + PKCE via le navigateur système.
2. Le fournisseur retourne un ID token et un access token destinés à leurs usages
   respectifs. L'application ne décode jamais un JWT pour prendre une décision
   d'autorisation.
3. Flutter conserve les jetons dans `AuthTokenStore` (Keystore/Keychain), jamais
   dans Continuum, SharedPreferences, logs ou analytics.
4. Flutter envoie l'access token en `Authorization: Bearer`.
5. Go valide signature, algorithme autorisé, issuer exact, audience attendue,
   expiration, not-before et présence de `sub` via les clés JWKS du fournisseur.
   Les clés sont mises en cache avec rafraîchissement contrôlé; un échec de
   validation ferme l'accès.
6. Le serveur résout `(iss, sub)` vers un UUID Hlang. Le client ne choisit jamais
   ce UUID.
7. `GET /v1/me` retourne uniquement le profil Hlang de l'identité authentifiée.

## Modèle de données

- `user_accounts`: compte interne et statut.
- `user_identities`: identité externe OIDC. La contrainte unique sur
  `(issuer, subject)` empêche la création de doublons pour la même identité.
- `user_profiles`: données de profil modifiables, séparées des identifiants
  d'authentification.

L'adresse e-mail est une donnée facultative et sa vérification est explicite.
Elle ne sert pas de clé d'identité : elle peut changer et n'est pas toujours
vérifiée. Aucun jeton OIDC brut n'est stocké en base.

## Règles de sécurité obligatoires

- Ne jamais accepter un algorithme JWT choisi librement par le token.
- Ne jamais faire confiance à `email` comme identifiant stable.
- Ne jamais accepter `iss`, `sub`, rôle ou UUID utilisateur depuis le client.
- Protéger les routes privées avec un middleware qui valide chaque requête.
- Ne pas journaliser les en-têtes Authorization, jetons, codes OAuth ou secrets.
- Refuser les jetons expirés, mal signés, d'un mauvais issuer/audience ou sans
  sujet.
- Le statut `suspended` ou `deleted` bloque l'accès même si le jeton est valide.
- Le compte et le profil sont créés dans une transaction lors du premier accès
  authentifié; les collisions d'identité sont résolues par la contrainte unique.
- Les routes de lecture du corpus public restent accessibles sans connexion.

## Configuration nécessaire avant d'activer le login

Le fournisseur doit fournir un issuer HTTPS, un client ID mobile public,
l'audience de l'API, les URLs de redirection Android/iOS et la politique de
rotation/révocation. Aucun secret client ne doit être embarqué dans Flutter.

Le middleware OIDC réel et `GET /v1/me` ne doivent être activés qu'une fois ces
valeurs confirmées et testées avec des jetons émis par le fournisseur choisi.
La migration SQL ne crée aucun compte et ne doit pas être exécutée sur la base
distante sans validation explicite de l'environnement.
