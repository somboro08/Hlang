# 06 — Continuum Flutter : continuité d'expérience

## 1. Origine

Continuum Flutter est une fondation réutilisable imaginée pour éviter qu'une application perde le travail et le contexte de l'utilisateur lorsque celui-ci change d'écran, ferme un formulaire, perd le réseau ou revient après que le système a arrêté le processus.

HLang est le premier projet où cette approche est appliquée. La dépendance mobile référence le dépôt somboro08/continuum-flutter ; le README mobile indiquait le commit 8723dad. Vérifier la version exacte dans le lockfile et le dépôt du package avant une reprise.

Continuum ne doit pas empêcher Android ou iOS de tuer un processus, contourner les optimisations de batterie ou promettre une exécution permanente en arrière-plan. Le système garde le contrôle du cycle de vie. Continuum rend la reprise fiable lorsque l'application revient.

## 2. Objectifs du framework

- Sauvegarder automatiquement les brouillons.
- Restaurer champs et état de page après navigation ou redémarrage du processus.
- Effectuer des checkpoints lors des transitions de cycle de vie.
- Conserver l'historique de recherche non sensible.
- Fournir des suggestions issues de données locales autorisées.
- Coordonner clavier, focus, scroll et restauration du curseur.
- Éviter la perte d'une saisie après fermeture accidentelle.
- Proposer une confirmation de double-retour lorsque quitter ferait perdre un travail.
- Faciliter les erreurs récupérables.
- Fournir des primitives de file locale si le module de synchronisation est activé.

## 3. Contrat de persistance

Peuvent être persistés : valeurs de champs explicitement autorisées, identifiant du brouillon/écran, langue et dialecte sélectionnés, progression non sensible, horodatage, chemin local contrôlé d'un média, métadonnées minimales et identifiant idempotent.

Ne doivent jamais être stockés dans les brouillons ordinaires : mots de passe, access/refresh tokens, clés API, secrets, OTP, liens de récupération, URL signées, octets audio/image ou données biométriques.

Les jetons Supabase restent dans flutter_secure_storage (Keystore/Keychain). Les médias restent dans le répertoire privé de l'application. Continuum ne conserve que le chemin et les métadonnées nécessaires.

## 4. Sauvegarde et restauration

Une implémentation robuste doit :
1. créer un identifiant stable de brouillon ;
2. sauvegarder après modification avec debounce ;
3. faire un checkpoint aux transitions importantes ;
4. restaurer avant de rendre le formulaire interactif ;
5. tolérer les champs inconnus et les évolutions de schéma ;
6. versionner le format de brouillon ;
7. nettoyer un brouillon vide ou explicitement abandonné ;
8. empêcher un checkpoint ancien d'écraser une version plus récente ;
9. vérifier existence et intégrité des fichiers référencés ;
10. signaler une incompatibilité sans supprimer silencieusement le travail.

Dans HLang, les parcours de contribution et d'exploration utilisent continuum_drafts et une persistance SharedPreferences pour les données non sensibles. Le README décrit aussi un checkpoint au passage en arrière-plan.

## 5. Cycle de vie

Le framework écoute les transitions pertinentes et enregistre un checkpoint dans les limites de temps données par le système. Il ne faut pas compter uniquement sur un callback de fermeture : le processus peut être tué brutalement. Sauvegarder régulièrement.

Au retour : restaurer les champs, vérifier les chemins médias, afficher l'état local, puis réconcilier la file avec le serveur lorsque réseau et session sont disponibles. Ne pas lancer d'upload inattendu avant cette réconciliation.

## 6. Clavier, focus et scroll

La restauration prend en compte le champ précédemment actif, le curseur lorsque cela est sûr, le scroll nécessaire et les changements de taille d'écran. Ne pas rouvrir automatiquement le clavier sur un écran sensible ou surprendre l'utilisateur. Restaurer le contenu d'abord, laisser l'utilisateur reprendre la saisie.

## 7. Historique et suggestions

L'historique de recherche doit pouvoir être effacé. Les suggestions proviennent de données non sensibles. Ne jamais utiliser mots de passe, e-mails privés, OTP ou valeurs de récupération. Les suggestions linguistiques doivent respecter langue, dialecte et version d'orthographe et ne pas corriger automatiquement une variante valide.

## 8. Double retour et navigation

Le double-retour ne doit pas être intercepté partout. Il sert à prévenir la perte d'un brouillon modifié ou d'une opération en attente. La navigation standard doit rester prévisible. Aucune opération ne doit être abandonnée silencieusement.

## 9. Erreurs récupérables

Sauvegarde locale impossible, restauration partielle, fichier manquant, schéma incompatible, réseau absent, session expirée, upload interrompu et conflit doivent produire un état explicite. Le framework ne doit jamais transformer une erreur en succès apparent.

## 10. Réutilisabilité

Le package doit rester indépendant du domaine HLang. Il ne contient ni termes Bariba, ni routes HLang, ni tables du corpus. L'application consommatrice fournit les clés de brouillon, sérialisation, version de schéma, politique d'exclusion des champs sensibles, stockage et règles de nettoyage.

La persistance de formulaires et le transfert de gros médias peuvent être des modules séparés. Le contrat doit préciser ce qui est durable, temporaire et dépendant de l'OS.

## 11. Tests du framework

Tests requis : restauration après navigation et redémarrage simulé, champs inconnus, migration de schéma, brouillon vide, sauvegardes concurrentes, fichier supprimé, exclusion des secrets, effacement historique, suggestions sûres, clavier/scroll, double-retour, interruption réseau et respect du cycle de vie OS.

## 12. Limite documentaire

Ce document décrit l'intention et l'intégration HLang, pas une garantie que toutes les capacités listées sont déjà présentes dans la version publiée de Continuum. Avant de réutiliser le package, inspecter son code, ses tests et sa version exacte.
