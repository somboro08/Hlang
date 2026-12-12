# Suppression sécurisée d'un compte Hlang

## Déclenchement
Dans l'application, la personne doit :
1. saisir son mot de passe actuel ;
2. saisir exactement `SUPPRIMER` ;
3. confirmer depuis une session ré-authentifiée par Supabase.

L'API vérifie le claim signé `auth_time` (moins de cinq minutes). Un simple rafraîchissement du JWT ne suffit pas.

## Traitement serveur
Le worker est lancé avec l'API lorsque `DATABASE_URL`, `SUPABASE_URL` et `SUPABASE_SERVICE_ROLE_KEY` sont configurés. Il utilise les buckets `HLANG_AUDIO_BUCKET` et `HLANG_IMAGE_BUCKET` existants.

Le compte est immédiatement suspendu dès la confirmation. Les routes authentifiées vérifient l'état du compte à chaque requête, car un JWT Supabase déjà émis peut rester cryptographiquement valide jusqu'à son expiration.

Le worker :
- supprime les fichiers audio et images connus de Hlang ;
- recherche aussi les objets des deux buckets dont le propriétaire Storage est l'utilisateur ou dont le chemin est préfixé par son identifiant ;
- supprime les contributions personnelles, fichiers, profils de locuteur, votes et historiques de revue liés à la personne ;
- anonymise l'attribution des entrées lexicales et unités pédagogiques partagées, au lieu de détruire le corpus collectif ;
- supprime définitivement l'utilisateur Supabase Auth avec l'Admin API ;
- efface le profil et l'adresse e-mail applicatifs, puis clôture la demande.

## Reprises et tombstone
Les jobs sont revendiqués avec `FOR UPDATE SKIP LOCKED` et un lease de quinze minutes. Les suppressions Storage et Auth sont idempotentes (un objet ou compte déjà absent est considéré comme supprimé). Les échecs restent en `processing` et sont retentés ; `last_error` ne stocke qu'un code générique.

Un tombstone minimal `user_accounts.status = 'deleted'` et le couple OIDC `issuer/subject` sont conservés, sans e-mail ni profil. Cette empreinte pseudonyme empêche un JWT déjà émis de recréer un nouveau compte Hlang après la suppression Auth. L'historique de la demande est conservé sans `user_id`.

## Migration
Appliquer `021_secure_account_deletion.sql` après fusion de la PR. Aucune nouvelle variable Render n'est requise.
