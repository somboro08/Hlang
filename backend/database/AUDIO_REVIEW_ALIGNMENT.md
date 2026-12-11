# Hlang — audio, revue communautaire et alignement

La migration `002_audio_review_alignment.sql` complète le noyau linguistique décrit dans la migration 001.

## Audio et stockage

Les octets audio ne sont pas stockés dans PostgreSQL. `audio_contributions.object_key` référence un objet dans un stockage compatible S3 (R2, S3 ou MinIO). La base conserve le type MIME, la taille, la durée, le taux d'échantillonnage, le nombre de canaux et éventuellement une empreinte SHA-256.

Un enregistrement est rattaché à une entrée linguistique ou à une traduction. Plusieurs clips peuvent donc documenter le même contenu, avec des locuteurs différents. Les états distinguent notamment l'envoi, la revue, la vérification communautaire, l'alignement, l'export, le rejet et la mise en quarantaine.

## Locuteurs et consentement

`speaker_profiles` sépare le profil de locuteur du compte utilisateur. Les autorisations sont enregistrées par finalité : écoute communautaire, recherche, entraînement de modèles ou distribution publique. Le retrait du consentement est représenté explicitement et daté ; une autorisation pour une finalité ne vaut pas autorisation pour les autres.

Avant tout enregistrement réel, l'interface devra expliquer clairement les usages et obtenir le consentement requis. Les exports d'entraînement devront exclure les clips dont le consentement actif ne couvre pas l'entraînement.

## Revue communautaire

Une tâche de revue porte sur une seule traduction ou un seul enregistrement et définit un quorum configurable. L'auteur est dérivé du contenu cible par trigger SQL, et la base refuse un vote de cet auteur. Une contrainte unique empêche un même compte de voter deux fois sur une même tâche.

Le quorum et la résolution finale doivent être calculés dans une transaction serveur afin d'éviter les doubles décisions lors de votes simultanés. La migration fournit les données et le garde-fou anti-auto-validation ; le service métier de décision reste à implémenter.

## Alignement audio-texte

`audio_segments` conserve les bornes temporelles en millisecondes, l'ordre des segments, le texte associé, la langue et l'état d'alignement. Les intervalles doivent être strictement positifs. La validation qu'un segment ne dépasse pas la durée totale du clip sera effectuée par le service métier ou une fonction SQL dédiée dans une prochaine itération.

## Traçabilité et export

`contribution_events` conserve un journal append-only des changements d'état et métadonnées d'événements. Les versions reproductibles du corpus, les règles de filtrage par consentement et les manifestes d'export seront ajoutés dans une migration dédiée.

## Sécurité et déploiement

Cette migration est versionnée dans le dépôt, mais n'a pas été exécutée sur une base distante. Les politiques RLS, les rôles d'accès au stockage, la validation MIME réelle, la protection contre les fichiers malveillants, les limites de taille/durée et les règles de conservation restent obligatoires avant mise en production.
