# Documentation de référence HLang

Cette documentation est le manuel produit, fonctionnel, technique et opérationnel du projet. Elle doit permettre à un développeur, une équipe ou un agent IA de comprendre HLang, de le maintenir et de le reconstruire sans dépendre de l'historique des conversations.

## Sommaire

1. [Vision et principes](01-vision-et-principes.md)
2. [Expérience et fonctionnalités](02-experience-et-fonctionnalites.md)
3. [Modèle linguistique et corpus](03-modele-linguistique-et-corpus.md)
4. [Contributions, audio et validation](04-contributions-audio-et-validation.md)
5. [Application mobile et design](05-mobile-ux-et-design.md)
6. [Continuum Flutter](06-continuum-flutter.md)
7. [Architecture et données](07-architecture-et-donnees.md)
8. [Identité, sécurité et confidentialité](08-identite-securite-confidentialite.md)
9. [Synchronisation hors ligne](09-synchronisation-hors-ligne.md)
10. [Qualité, livraison et exploitation](10-qualite-livraison-exploitation.md)
11. [État et guide de reconstruction](11-etat-et-guide-de-reconstruction.md)

Les documents historiques restent utiles : production-readiness-audit.md, identity-and-profiles.md, mobile-release.md, operations/account-deletion.md, operations/role-provisioning.md et resend-password-recovery.md.

## Légende de statut

- **Implémenté** : code ou migration présent dans la branche inspectée.
- **Partiel** : fondation présente, parcours incomplet ou non relié de bout en bout.
- **Prévu** : exigence produit à construire.
- **À vérifier** : code présent, mais intégration réelle non démontrée.
- **À décider** : détail non arbitré ; ne pas l'inventer.

Un endpoint présent ne signifie pas que son écran Flutter est terminé. Une CI verte ne remplace pas un test réel sur appareil, réseau, Supabase ou Render. Les données de démonstration ne sont jamais des données linguistiques validées.

## Référence de rédaction

Dépôt somboro08/Hlang, branche feat/flutter-foundation, HEAD observé 26b9d0f16c93828f28b4d8de617d48769a40ff7d au 13 décembre 2026. Application Flutter : apps/mobile/. API principale : backend/api/. Migrations : backend/database/migrations/. Projet Supabase associé : yeocimdvrjseybsfxlll.

Ces références sont un instantané. Avant toute reprise, vérifier le HEAD, la branche, les migrations distantes, les secrets configurés et l'état des services.

## Maintenance

Toute évolution importante doit mettre à jour le document concerné, ce sommaire et le tableau d'état du document 11. Ne jamais committer de clés, jetons, mots de passe ou secrets dans docs.
