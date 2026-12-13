# 11 — État du projet et guide de reconstruction

## 1. Référence

Dépôt somboro08/Hlang, branche feat/flutter-foundation, HEAD observé 26b9d0f16c93828f28b4d8de617d48769a40ff7d au 13 décembre 2026. Vérifier la référence courante avant toute intervention.

## 2. Capacités présentes dans le dépôt à la date de référence

### Mobile
- application Flutter et identité visuelle bleue/blanche ;
- configuration API et Supabase par Dart defines ;
- exploration lexicale et portail d'apprentissage ;
- authentification e-mail/mot de passe et stockage sécurisé des jetons ;
- profil de base ;
- brouillons Continuum et checkpoints ;
- capture WAV PCM mono 16 kHz et contrôles locaux ;
- consentements audio granulaires ;
- file de revue, lecture signée et votes ;
- service de synchronisation audio avec UUID stable et logique TUS ;
- écran de confidentialité, export JSON et ZIP des médias ;
- parcours de demande de suppression à vérifier avec compte de test.

### Backend
- API Go versionnée ;
- validation JWT Supabase ;
- PostgreSQL et migrations ;
- corpus, catégories, relations et traductions ;
- pipeline audio et tâches de revue ;
- consentements ;
- segments d'alignement ;
- portail pédagogique et workflow éditorial ;
- médias et traditions orales ;
- profil ;
- export JSON/ZIP ;
- worker de suppression.

La présence dans le dépôt ne prouve pas à elle seule l'intégration E2E ou le déploiement.

## 3. Écarts produit à ne pas masquer

À vérifier ou compléter selon le code courant :
- couverture réelle des six espaces ;
- contribution textuelle reliée de bout en bout ;
- correction et resoumission complètes ;
- éditeur visuel d'alignement audio ;
- clavier Bariba dynamique issu d'une orthographe validée ;
- recherche visuelle et gestion complète des droits images ;
- leçons/exercices Bariba validés ;
- import documentaire ;
- portail d'administration complet ;
- notifications et modération ;
- Dataset Factory et exports corpus versionnés ;
- rate limiting, métriques, sauvegarde/restauration ;
- APK release signé et distribution iOS.

Le portail pédagogique et le workflow éditorial ont été ajoutés récemment. Vérifier les écrans, rôles, contenus et données publiées. Ne jamais inventer de contenu Bariba pour remplir l'application.

## 4. Vérifications prioritaires

1. CI Go et Flutter sur le dernier HEAD.
2. TUS : renouvellement ticket/session expirée, reprise après redémarrage, HEAD/PATCH, auth et finalisation idempotente.
3. Offline : interruption réelle réseau/processus, stockage plein et changement de compte.
4. Auth : inscription, confirmation, récupération, changement mot de passe, refresh, logout et profil.
5. Privacy : export JSON/ZIP et suppression sur compte jetable.
6. Render : configuration, health/readiness, base, OIDC et Storage.
7. Storage : bucket privé, limite 12 MiB, MIME et cohérence du code.
8. RLS : conserver RLS activé et l'architecture API-only.
9. Données linguistiques : validation humaine avant publication.
10. Mobile : tests appareil Android, permissions micro, partage, fermeture forcée et restauration.

## 5. Décisions à préserver

- Bariba-first, mais multilingue.
- Français ↔ Bariba au démarrage.
- HLang est une infrastructure de données linguistiques, pas seulement un dictionnaire.
- Six espaces : Explorer, Contribuer, Apprendre, Lire/Découvrir, Écrire, Administration.
- Catégories initiales : animaux, plantes/arbres, objets domestiques.
- Recherche d'images avec provenance et droits.
- Entrées à plusieurs sens, traductions, exemples, variantes et relations.
- Proverbes, chants et traditions orales.
- Audio avec transcription, validation communautaire et alignement.
- Consentement distinct pour écoute, recherche, entraînement IA et diffusion publique.
- Design : bleu pur/dérivés, blanc, bleu nuit/gris, grands textes, Iconsax.
- Hors ligne prioritaire.
- Continuum préserve l'état sans prétendre empêcher l'OS d'arrêter le processus.
- Secrets et octets médias exclus des brouillons ordinaires.

## 6. Brief prêt à donner à un agent IA

Tu reprends HLang. Lis d'abord docs/README.md puis tous les documents numérotés. Inspecte ensuite le dépôt, HEAD, workflows, migrations et tests. La documentation préserve l'intention produit ; le code et les vérifications actuelles déterminent l'état technique.

Ne réécris rien avant un audit des écarts. Distingue implémenté, partiel, absent et non vérifié. Préserve les décisions : Bariba-first mais multilingue, six espaces, modèle relationnel, consentements granulaires, mode hors ligne et Continuum.

N'invente aucune donnée Bariba, traduction, règle ou exemple. Ne publie rien sans validation humaine. Ne fais pas confiance au client pour rôles, identité, propriétaire ou permissions. N'expose jamais la service-role key. N'enregistre pas jetons ou octets médias dans Continuum.

Avant chaque changement, vérifie l'état Git et les tests. Fais des modifications cohérentes, ajoute tests et migrations nécessaires, documente les décisions. N'affirme pas qu'une fonctionnalité est terminée si seul l'endpoint existe ou si la CI du commit final n'a pas été exécutée. N'effectue aucune suppression réelle sans autorisation explicite.

Priorise les parcours complets : auth/profil ; contribution texte/audio ; reprise après redémarrage ; revue multi-comptes ; export JSON/ZIP ; suppression de compte test ; contenus pédagogiques validés ; déploiement et tests appareil réel.

## 7. Définition de terminé

Écran utilisable, API reliée, règles serveur, migration versionnée, erreurs/offline/reprise/conflits gérés, tests pertinents réussis, sécurité et confidentialité vérifiées, documentation à jour, CI sur le commit final et test manuel sur appareil/environnement réel lorsque nécessaire.

## 8. Documents et sources internes

Consulter apps/mobile/README.md, backend/api/README.md, backend/database/README.md, backend/database/AUDIO_REVIEW_ALIGNMENT.md, docs/production-readiness-audit.md, docs/identity-and-profiles.md, docs/mobile-release.md, docs/operations/account-deletion.md, docs/operations/role-provisioning.md, migrations SQL 001 à 022 et tests Flutter/Go.

## 9. Journal

2026-12-13 : création de la documentation structurée de référence, à partir des décisions disponibles et de l'inspection du dépôt. Mettre à jour ce journal lors de chaque évolution majeure.
