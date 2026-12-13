# 04 — Contributions, audio, consentements et validation

## 1. Contribution textuelle

Une contribution peut ajouter une forme, variante, sens, traduction, exemple, relation, proverbe, chant, récit ou correction. Chaque proposition possède auteur interne, langue, statut, horodatages, provenance et événements d'audit.

Le mobile doit conserver le brouillon localement, soumettre à l'API Go, afficher un accusé de réception serveur et suivre le statut. Une sauvegarde locale ne doit jamais être présentée comme une publication.

## 2. Capture audio

Format de référence mobile observé :
- WAV PCM ;
- mono ;
- 16 000 Hz ;
- durée client : 0,5 à 120 secondes ;
- limite de taille documentée : 12 MiB ;
- empreinte SHA-256.

Le serveur doit revalider conteneur, codec, canaux, fréquence, durée, taille et métadonnées. Le client n'est pas une frontière de sécurité.

Parcours : explication des usages, consentements, permission micro, enregistrement, écoute, réenregistrement ou suppression locale, sauvegarde du brouillon, mise en file, upload reprenable, finalisation serveur et création de tâche de revue.

Le fichier audio reste dans le stockage privé de l'application. Continuum ne conserve que chemin contrôlé et métadonnées minimales, jamais les octets audio.

## 3. Consentements granulaires

Finalités distinctes définies dans l'API :
- **community_playback** : écoute pour revue communautaire ;
- **research** : recherche scientifique ;
- **model_training** : entraînement de modèles IA ;
- **public_distribution** : diffusion publique.

Chaque finalité est désactivée par défaut et doit être expliquée séparément. La décision est versionnée et horodatée. Le retrait est historisé et synchronisé même après une période hors ligne.

Le retrait bloque les nouveaux usages non autorisés. Les conséquences sur les médias déjà exportés ou les travaux déjà réalisés doivent être décrites dans les conditions et la politique de confidentialité.

## 4. Upload et finalisation

Le client crée un UUID stable par contribution. L'API authentifiée émet un ticket d'upload limité à un objet. Le transfert s'effectue vers le bucket privé avec une URL/session signée. La clé service-role ne quitte jamais le serveur.

Le endpoint de finalisation vérifie l'existence de l'objet, valide les métadonnées et effectue une transaction : statut under_review, création de tâche de revue et événement d'audit. Les retries ne doivent pas créer plusieurs contributions ni plusieurs tâches.

## 5. Revue communautaire

La file exclut les propres tâches du contributeur. La lecture demande une URL privée courte durée au moment de l'écoute. Cette URL ne doit pas être sauvegardée.

Votes supportés : approve, reject, needs_revision. Les doublons sont refusés. L'anti-auto-validation existe côté API et base. La clôture dépend du quorum configuré.

Le parcours needs_revision doit être complet : motif compréhensible, correction par l'auteur, nouvelle soumission, nouvelle revue et conservation de l'historique.

## 6. Alignement texte-audio

L'alignement associe des segments textuels à des intervalles temporels. Chaque segment possède ordre, texte, début/fin, auteur d'annotation, statut et référence lexicale éventuelle.

Validations minimales : début inférieur à fin, limites dans la durée du fichier, ordre cohérent, absence de chevauchement non autorisé, indices valides, langue et orthographe identifiées.

L'API possède des routes de lecture et remplacement des segments du propriétaire avec validation atomique. L'éditeur Flutter avec timeline, lecture segmentée, ajustement temporel et revue dédiée doit être vérifié et complété si absent.

## 7. Proverbes, chants, images et droits

Les formulaires spécialisés doivent enregistrer contexte culturel, variantes, transcription, traductions, provenance et autorisations. Les chants et textes protégés ne sont pas publiés sans droits. Les images ont source, licence/droit, auteur, description, langue et liens vers concepts. Les uploads ne rendent pas les fichiers publics par défaut.

## 8. Audit

Tracer les actions significatives : création, modification, soumission, lecture, vote, décision, retrait de consentement, suppression et export. Les logs ne contiennent ni jetons, ni URL signées, ni données personnelles inutiles, ni audio brut.
