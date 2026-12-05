# Hlang Mobile

Application Flutter de Hlang. Cette première tranche pose l'identité visuelle, la navigation principale, l'exploration lexicale, le portail d'apprentissage et le premier parcours de contribution.

## Démarrer

```bash
cd apps/mobile
flutter pub get
flutter run
```

Flutter 3.32+ et Dart 3.3+ sont requis.

## Continuum Flutter

Le formulaire de contribution utilise `continuum_drafts` pour restaurer et sauvegarder automatiquement un brouillon local. Le stockage concret est fourni par un adaptateur SharedPreferences qui implémente le contrat `ContinuumStore`. Les champs secrets ne sont jamais enregistrés.

La dépendance pointe sur le commit `8723dad` de `somboro08/continuum-flutter`, branche de fondation du framework. Elle sera mise à jour vers une version stable lorsque les modules correspondants seront stabilisés.

## Périmètre actuel

- Interface mobile française, avec un espace initial configuré Français → Bariba.
- Accueil de découverte, recherche locale de démonstration et univers thématiques.
- Fiche lexicale de démonstration sans inventer de traduction Bariba.
- Formulaire de contribution avec sauvegarde de brouillon Continuum et checkpoint au passage en arrière-plan.
- Portail d'apprentissage : alphabet, orthographe, grammaire, vocabulaire et clavier.
- Données de démonstration isolées derrière des écrans de présentation ; aucune API distante n'est simulée comme si elle existait.

## À venir

Authentification, backend et synchronisation, modèle relationnel linguistique, enregistrement audio, validation communautaire, import documentaire et export de corpus. Les données de démonstration ne sont pas des données linguistiques validées.
