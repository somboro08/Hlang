# 03 — Modèle linguistique et corpus

## 1. Principe

HLang ne doit pas réduire la langue à un couple mot/traduction. Une forme peut avoir plusieurs sens ; un sens plusieurs traductions ; une idée plusieurs réalisations selon dialecte, contexte, registre et orthographe.

Les identifiants sont stables et indépendants des libellés. Les relations sont explicites. Les noms exacts des tables sont définis par les migrations SQL, qui restent la source technique de vérité.

## 2. Concepts principaux

- **Langue** : code, noms, statut, script et métadonnées.
- **Dialecte / variété** : langue parente, nom, zone ou communauté d'usage, notes.
- **Orthographe** : langue, nom/version, règles, statut, date d'effet et références. Une version publiée ne se modifie pas silencieusement.
- **Graphème** : unité d'écriture, avec formes, exemples et éventuelles variantes.
- **Phonème** : unité sonore selon l'analyse linguistique retenue ; les relations graphème/phonème peuvent être plusieurs-à-plusieurs.
- **Entrée lexicale** : mot, expression ou unité linguistique avec identifiant stable, langue, type, statut et provenance.
- **Variante** : forme alternative, dialecte, orthographe, registre et lien vers la forme canonique.
- **Sens** : chaque entrée peut posséder plusieurs sens, définitions, domaines, registres et notes d'usage.
- **Traduction** : langue cible, texte, sens associé, dialecte/orthographe éventuels, note de confiance et statut.
- **Exemple** : phrase source, traduction, sens illustré, contexte, auteur/source, dialecte et orthographe.
- **Relation** : synonyme, antonyme, dérivé, composé, partie/tout, hyperonyme/hyponyme, collocation ou relation spécifique.
- **Proposition de relation** : lien soumis mais pas encore accepté.
- **Média** : fichier audio/image et métadonnées, droits, provenance et relations.

Une traduction doit être rattachée au sens qu'elle exprime. Plusieurs traductions concurrentes peuvent coexister ; ne pas écraser les alternatives.

## 3. Catégories

Les premières catégories sont animaux, plantes/arbres et objets domestiques. La taxonomie doit être extensible à d'autres domaines après validation éditoriale : alimentation, agriculture, santé, environnement, parenté, transport, artisanat et vie quotidienne.

Les catégories peuvent être globales ou propres à une langue, hiérarchiques et filtrables côté serveur.

## 4. Textes et traditions orales

Types prévus : proverbe, adage, chant, comptine, conte, récit, dialogue, expression idiomatique, texte documentaire et enregistrement oral transcrit.

Une ressource culturelle peut être liée à plusieurs entrées lexicales et sens. Conserver langue originale, traductions, variantes, contexte, provenance, informations de collecte et droits. Minimiser les informations personnelles concernant les personnes et communautés.

## 5. Médias

Audio et images résident dans des buckets privés. PostgreSQL conserve identifiant, type/MIME, clé de stockage, taille, durée/dimensions, empreinte, propriétaire interne, locuteur éventuel, langue, dialecte, orthographe, consentements, provenance, date et statut.

Les URL signées sont temporaires, ne sont pas persistées dans Continuum et ne doivent pas être journalisées. Un média n'est public que si les droits et consentements l'autorisent.

## 6. Provenance et qualité

Chaque donnée doit pouvoir répondre à : qui ou quelle source l'a proposée ? quand et dans quel contexte ? quelle langue, variété et orthographe ? qui l'a vérifiée ? quelle version est publiée ? quels droits autorisent consultation, recherche, diffusion ou entraînement ?

Préserver les états de brouillon, soumission, revue, acceptation/publication, rejet, demande de correction et retrait. Les corrections importantes doivent conserver l'historique.

## 7. Dataset Factory — ambition future

La future fabrique de corpus doit produire des jeux de données reproductibles avec sélection par langue, dialecte, type, statut et période ; filtrage selon consentements/licences ; déduplication ; contrôles qualité ; normalisation traçable ; splits train/validation/test ; séparation des locuteurs lorsque pertinent ; manifestes de version, provenance, critères, empreintes, licences et exclusions.

Ne jamais inclure une voix dans un dataset d'entraînement sans consentement model_training. Le consentement community_playback n'autorise pas l'entraînement. Le consentement public_distribution n'autorise pas automatiquement la recherche.

## 8. Import de livres et documents

Pipeline cible : dépôt sécurisé, enregistrement de source et droits, extraction OCR/texte traçable, segmentation, détection de doublons, propositions de liens/traductions, revue humaine puis publication versionnée. Un outil IA peut assister l'extraction, mais pas valider seul une donnée.
