# 08 — Identité, sécurité et confidentialité

## 1. Identité

Supabase Auth gère les identités et sessions. Flutter envoie l'access token à l'API Go. Go vérifie le JWT avec JWKS public, issuer, audience, signature et expiration. L'identité interne est le couple issuer + subject.

Tables principales : user_accounts pour le compte interne et son statut ; user_identities pour le lien issuer/subject ; user_profiles pour les champs de profil. L'e-mail n'est jamais l'identifiant interne.

## 2. Parcours compte

Parcours à couvrir : inscription e-mail/mot de passe, confirmation e-mail, connexion, restauration de session, renouvellement, déconnexion locale hors ligne, récupération du mot de passe, vérification du code/lien, nouveau mot de passe et gestion du profil.

Les jetons sont conservés dans flutter_secure_storage (Keystore/Keychain), jamais dans SharedPreferences, Continuum, logs ou analytics. La publishable key Supabase peut être utilisée côté client ; la service-role/secret reste côté serveur.

## 3. Profil

Champs déjà prévus dans le modèle : nom d'affichage, bio, URL d'avatar et langue préférée. Le profil est distinct de l'identité. L'e-mail et les informations sensibles ne sont pas publics par défaut. Les modifications passent par l'API et les règles de propriété.

## 4. Rôles éditoriaux

Rôles : language_author, language_reviewer et language_admin. Ils sont provisionnés par une procédure administrative contrôlée et portés par app_metadata signé. Pas d'auto-attribution. Un auteur ne peut pas examiner ses propres ressources.

## 5. Export des données

Le parcours de confidentialité doit produire deux fichiers :
- export JSON structuré ;
- archive ZIP séparée des fichiers audio/images personnels exportables.

Routes connues : GET /v1/me/export et GET /v1/me/export/archive. Le mobile récupère les deux, vérifie leur présence et leur taille, puis les partage via le mécanisme natif. Contrôles nécessaires : authentification, propriété, limites de taille, validation MIME et Cache-Control no-store.

Ce n'est pas une publication publique. Nettoyer les fichiers temporaires selon une politique définie. Ne pas conserver les URL signées.

## 6. Suppression de compte

Le parcours exige confirmation explicite et réauthentification adaptée. Le backend crée une demande et un worker la traite avec verrouillage/lease et idempotence. Le traitement supprime les objets personnels du Storage, efface les données personnelles et contributions selon la politique de conservation, anonymise les références d'auteur/réviseur nécessaires à l'intégrité du corpus, supprime profil et compte interne, puis supprime l'utilisateur Supabase Auth via l'API Admin côté serveur.

Un tombstone non personnel peut être conservé pour empêcher qu'un ancien JWT encore valide recrée le compte. La demande est finalisée. Les détails exacts sont décrits dans operations/account-deletion.md et le code privacy/deletion.go.

Ne jamais lancer une suppression sur le compte réel pour tester. Utiliser un compte jetable et obtenir une confirmation explicite. Les données communautaires peuvent être conservées anonymisées lorsque cela protège l'intégrité du corpus ; cette règle doit être expliquée à l'utilisateur.

## 7. Consentement et retrait

Finalités distinctes : écoute communautaire, recherche, entraînement IA et diffusion publique. Le retrait est historisé et bloque les nouveaux usages non autorisés. Les règles d'effacement/anonymisation doivent correspondre aux finalités et obligations applicables.

## 8. Défense en profondeur

- Vérifier signature, issuer, audience, expiration et claims.
- Refuser les sessions anonymes pour les actions nécessitant un compte.
- Vérifier le statut du compte et la propriété côté serveur.
- Ne jamais accepter l'UUID propriétaire ou les rôles depuis le client.
- Garder les buckets privés et limiter les URLs signées.
- Valider MIME, taille, durée et format réel des fichiers.
- Ajouter rate limiting et protections anti-abus avant ouverture publique.
- Ne jamais journaliser Authorization, secrets, OTP ou URLs signées.
- Activer RLS sur les tables exposées et ne pas ouvrir de policies directes sans justification.
- Auditer les privilèges SQL du rôle backend.

## 9. Gouvernance à valider

Faire valider textes de consentement, politique de confidentialité, conditions d'utilisation, droits sur chants/textes/livres/images, conservation, retrait, partage avec partenaires et usages des corpus pour entraînement. Ce document n'est pas un avis juridique.
