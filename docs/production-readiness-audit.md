# HLang — audit de préparation et plan d'achèvement

Date de l'audit : 2026-12-12  
Dépôt : `somboro08/Hlang`  
Branche auditée : `feat/flutter-foundation`  
Commit audité : `8de31e1b7871ddf21b1b8e83fa31ac74cf8881b1`

## 1. Synthèse exécutive

HLang dispose d'un socle technique fonctionnel : application Flutter, framework Continuum Flutter, API Go, authentification Supabase, PostgreSQL, stockage audio privé, consentements versionnés, soumission de traductions côté API et validation communautaire des audios/traductions.

Le dépôt n'est toutefois pas encore un produit complet prêt pour une ouverture publique. Plusieurs fonctionnalités sont absentes du parcours mobile, certaines interfaces sont des maquettes statiques, et plusieurs garanties d'exploitation restent à mettre en place.

L'audit distingue :
- **Implémenté** : code présent et relié au parcours concerné.
- **Partiel** : fondation présente, mais flux utilisateur ou garanties incomplets.
- **Absent** : aucun parcours opérationnel identifié dans le dépôt.
- **À vérifier en E2E** : le code existe, mais l'intégration réelle n'est pas encore démontrée par des tests multi-comptes sur l'environnement déployé.

## 2. État observé

| Domaine | État | Constat |
|---|---|---|
| Navigation et thème mobile | Partiel | Shell Flutter et écrans principaux présents ; certains éléments d'interface sont encore décoratifs ou inactifs. |
| Continuum Flutter | Partiel | Brouillons, checkpoint et persistance locale utilisés pour les parcours de contribution/exploration ; reprise complète des transferts et gestion des conflits à renforcer. |
| Authentification e-mail/mot de passe | Implémenté dans le code | Inscription, connexion, renouvellement, stockage sécurisé et déconnexion locale présents. Récupération de mot de passe, magic link et OAuth non câblés. |
| Profil | Partiel | Création/récupération via `GET /v1/me` ; édition, avatar, préférences complètes et suppression de compte absents. |
| Catalogue des langues | Partiel | API de lecture et catalogue initial Français/Bariba ; sélection de langue de travail/dialecte/orthographe incomplète côté application. |
| Exploration du corpus | Partiel | Liste et fiche consultables, cache local et recherche simple ; pagination, filtres dynamiques et recherche avancée absents. |
| Fiches lexicales | Partiel | Sens, traductions acceptées et exemples lus par l'API ; favoris inactifs, lecture audio/image et navigation riche des relations absentes. |
| Contribution textuelle | Partiel / bloquant | L'API `POST /v1/translations` crée une proposition et une tâche de revue, mais le parcours mobile ne l'appelle pas. Le bouton de sauvegarde actuel enregistre un brouillon local, pas une soumission serveur. |
| Capture audio locale | Implémenté dans le code | WAV PCM mono 16 kHz, validation, empreinte, lecture, restauration et suppression locale. |
| Téléversement audio | Implémenté dans le code, E2E à vérifier | Ticket signé, identifiant stable, validation serveur et finalisation idempotente présents. |
| Consentement audio | Partiel | Consentements séparés et synchronisation versionnée présents ; le texte juridique, la preuve du consentement, l'écran de gestion/retrait et les conséquences sur les usages déjà autorisés doivent être finalisés. |
| Validation communautaire | Implémenté dans le code, E2E à vérifier | File, lecture privée, vote, quorum et anti-auto-validation côté serveur/base présents. Les demandes de révision n'ont pas encore un flux complet de correction et de resoumission. |
| Alignement texte-audio | Absent côté produit | Table `audio_segments` et états préparatoires présents ; aucun endpoint métier ni éditeur Flutter d'alignement identifié. |
| Portail pédagogique | Maquette statique | Alphabet, orthographe, grammaire, vocabulaire et clavier sont affichés comme rubriques ; les leçons et exercices ne sont pas implémentés. |
| Clavier Bariba | Absent | Aucune implémentation de clavier ou de méthode de saisie dédiée identifiée. |
| Images et médias du corpus | Absent | Pas de flux de recherche, d'ajout, de droits, de stockage et de consultation des images identifié. |
| Proverbes, chants et contenus culturels | Schéma générique, parcours partiel/absent | Le modèle accepte plusieurs types d'éléments, mais les formulaires spécialisés, médias, droits et écrans de consultation restent à construire. |
| Administration/modération | Absent | Pas de portail administrateur ni d'API de gestion du catalogue, des contenus, des utilisateurs ou des signalements identifiés. |
| Notifications | Absent | Aucun service ou endpoint de notification/push opérationnel identifié. |
| Import/export de corpus | Absent | Aucun pipeline versionné d'import/export ni manifeste de provenance/consentement identifié. |
| Sécurité applicative | Partiel | Vérification OIDC, séparation service-role/client, RLS et stockage privé présents ; limitation de débit, politique de rétention, suppression et surveillance restent à ajouter. |
| Observabilité/maintenance | Partiel | Logs JSON, health/readiness et arrêt propre présents ; métriques, alertes, suivi d'erreurs, sauvegarde/restauration testée et procédures d'exploitation absents. |
| Publication Android | Partiel | APK debug compilé ; signature release, configuration de publication et validation sur appareils réels à faire. |
| Publication iOS | Partiel | Compilation sans signature vérifiée ; signature, provisioning et validation sur appareil/TestFlight à faire. |

## 3. Vérifications de l'environnement Supabase

Projet : `yeocimdvrjseybsfxlll` — état `ACTIVE_HEALTHY`, PostgreSQL 17.12.

### Schéma et données

- Migrations 001 à 008 présentes dans l'historique Supabase.
- 22 tables publiques observées ; RLS activé sur les 22.
- Aucune policy RLS publique n'est définie. C'est cohérent avec l'architecture prévue : l'application ne doit pas accéder directement aux tables via Supabase Data API ; les accès passent par l'API Go avec une connexion serveur de confiance.
- Les rôles `anon` et `authenticated` disposent de privilèges SQL sur certaines tables, mais RLS sans policy bloque leurs accès aux lignes. Il faut conserver cette défense et contrôler que toute nouvelle table reçoit RLS.
- Données observées au moment de l'audit : 2 langues, 5 catégories, 0 entrée lexicale, 0 traduction, 0 exemple, 0 compte HLang, 0 contribution audio et 0 tâche de revue.
- Le bucket `hlang-audio` existe, est privé, accepte `audio/wav` et limite la taille à 12 582 912 octets (12 MiB).
- Aucune policy Storage dédiée n'est présente ; le flux actuel s'appuie sur les URL signées émises côté serveur.

### Alertes Supabase

- L'advisor sécurité signale 22 tables avec RLS activé et sans policy. Ce n'est pas une raison pour ouvrir des policies directes : c'est le modèle de sécurité intentionnel. Il faut documenter cette exception et garder le contrôle des privilèges et du rôle BYPASSRLS de l'API.
- L'advisor performance signale 21 clés étrangères sans index couvrant. Il faut examiner les plans et ajouter les index utiles avant montée en charge, sans ajouter aveuglément des index.
- Des index sont signalés comme inutilisés. La base étant encore neuve et vide, ces alertes ne justifient pas leur suppression.

## 4. Incohérences documentaires à corriger

1. `apps/mobile/README.md` contient deux descriptions contradictoires du bucket : `hlang-audio` et `hlang-audio-private`.
2. Les README évoquent une limite de 20 MiB alors que le bucket réel est configuré à 12 MiB.
3. Le README mobile classe la synchronisation des consentements « à venir », alors que le code mobile et les routes Go sont déjà présents.
4. Le README présente le portail d'apprentissage et le clavier comme présents, alors que l'écran d'apprentissage affiche actuellement des rubriques statiques.
5. La documentation doit distinguer les endpoints API implémentés des parcours réellement accessibles depuis Flutter.
6. Le fichier `backend/database/AUDIO_REVIEW_ALIGNMENT.md` décrit certaines validations et tâches comme futures ; il doit être mis à jour à mesure de l'implémentation réelle.

## 5. Risques et priorités bloquantes

### P0 — Sécurité et intégrité avant toute ouverture publique

- Vérifier la configuration effective Render : `DATABASE_URL`, rôle BYPASSRLS, OIDC issuer/audience, clé de signature asymétrique, URL Supabase et service-role côté serveur uniquement.
- Vérifier `/readyz` sur le service réellement déployé et ses capacités database/authentication/audio_storage.
- Corriger et tester les limites de taille/durée : le bucket réel (12 MiB) et les validations Go/Flutter doivent être strictement cohérents.
- Ajouter une politique de limitation de débit et de taille de requête, et renforcer la protection contre les abus.
- Définir les procédures de sauvegarde et de restauration PostgreSQL et Storage.
- Finaliser consentement, rétention, retrait, suppression du compte et des données selon les finalités.
- Tester les permissions, l'isolation des comptes et les accès directs Supabase avec des jetons réels.

### P1 — MVP fonctionnel indispensable

- Relier le formulaire de contribution textuelle à `POST /v1/translations`, avec état de soumission, confirmation, erreurs, brouillon et suivi.
- Terminer le parcours complet de contribution audio et de revue à deux comptes.
- Ajouter le flux de correction et de resoumission après `needs_revision`.
- Construire le module d'alignement texte-audio (API, validation temporelle, édition, sauvegarde, revue).
- Rendre l'exploration réellement utile : catégories dynamiques, filtres serveur, pagination, recherche et médias.
- Ajouter édition du profil, paramètres de compte, récupération de mot de passe et suppression de compte.
- Construire un minimum d'administration et de modération.
- Ajouter tests d'intégration Go/PostgreSQL/Storage et tests Flutter sur les parcours critiques.

### P2 — Complétude de la plateforme linguistique

- Portail pédagogique avec contenu versionné, leçons, exercices et validation par des locuteurs/spécialistes.
- Gestion de dialectes et orthographes multiples.
- Clavier et assistance à la saisie Bariba.
- Images et médias avec provenance et droits.
- Modules dédiés aux proverbes, chants, récits et expressions.
- Notifications et historique d'activité.
- Favoris, collections et historique de recherche.
- Import/export de corpus versionnés avec manifestes de provenance et de consentement.

### P3 — Préparation à l'échelle et publication

- Indexation mesurée, pagination, cache et tests de charge.
- Observabilité, métriques, alertes et tableau de santé.
- Pipeline de sauvegarde/restauration et exercice de reprise.
- APK release signé, versionnement, captures, fiche Play Store et politique de confidentialité.
- Signature iOS, provisioning et distribution TestFlight si iOS est dans le périmètre du premier lancement.

## 6. Plan d'implémentation proposé

1. **Stabilisation de l'environnement** : vérifier Render/Supabase, variables, readiness, bucket, tailles, permissions et migrations ; résoudre les écarts de configuration.
2. **Parcours contribution complet** : soumission textuelle mobile, suivi des statuts, audio, reprise robuste, correction et resoumission.
3. **Alignement audio-texte** : modèle métier, endpoints transactionnels, règles temporelles, éditeur Flutter, brouillons Continuum et validation.
4. **Corpus et exploration** : CRUD métier contrôlé, catégories dynamiques, relations, médias, recherche, filtres et pagination.
5. **Identité et compte** : profil modifiable, récupération d'accès, préférences, suppression/anonymisation et gestion des sessions.
6. **Portail linguistique** : contenus pédagogiques versionnés, alphabet, orthographe, grammaire, exemples et clavier.
7. **Administration et qualité communautaire** : rôles d'administration, modération, signalements, quotas, notifications et audit.
8. **Production et publication** : sécurité, observabilité, sauvegardes, performance, tests E2E, release signée et procédures d'exploitation.

## 7. Définition de terminé

Une fonctionnalité ne sera considérée comme terminée que si :
- l'interface Flutter est reliée à l'API Go ;
- les règles métier sont validées côté serveur et en base ;
- les états d'erreur, hors ligne, reprise et permissions sont traités ;
- les tests unitaires, intégration et UI correspondants passent ;
- les migrations sont versionnées et vérifiées sur l'environnement cible ;
- la documentation décrit le comportement réellement livré ;
- aucun secret serveur n'est exposé au client ;
- les parcours critiques ont été vérifiés sur appareils réels et avec plusieurs comptes.

## 8. Limites de cet audit

Cet audit est basé sur le code de la branche et des lectures en base Supabase à la date indiquée. Les six tests manuels avec deux comptes n'étaient pas encore confirmés comme exécutés. L'état du service Render en production, la signature release, la restauration effective des sauvegardes et le comportement sur appareils réels restent donc à vérifier. Les données de démonstration ne sont pas des données linguistiques validées.
