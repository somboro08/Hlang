# Hlang Mobile

Application Flutter de Hlang. Cette première tranche pose l'identité visuelle, la navigation principale, l'exploration lexicale, le portail d'apprentissage et le premier parcours de contribution.

## Démarrer

```bash
cd apps/mobile
flutter pub get
flutter run --dart-define=HLANG_API_BASE_URL=http://10.0.2.2:8080 --dart-define=HLANG_SUPABASE_URL=https://yeocimdvrjseybsfxlll.supabase.co --dart-define=HLANG_SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
```

Flutter 3.32+ et Dart 3.5+ sont requis (le module d'enregistrement audio utilise `record`).

## Continuum Flutter

Le formulaire de contribution utilise `continuum_drafts` pour restaurer et sauvegarder automatiquement un brouillon local. Le stockage concret est fourni par un adaptateur SharedPreferences qui implémente le contrat `ContinuumStore`. Les champs secrets ne sont jamais enregistrés.

La dépendance pointe sur le commit `8723dad` de `somboro08/continuum-flutter`, branche de fondation du framework. Elle sera mise à jour vers une version stable lorsque les modules correspondants seront stabilisés.

## Périmètre actuel

- Interface mobile française, avec un espace initial configuré Français → Bariba.
- Accueil de découverte et exploration alimentée par `GET /v1/items` de l'API Go. L'API est configurable avec `HLANG_API_BASE_URL`; `10.0.2.2` correspond à l'émulateur Android. Sur un appareil physique, utiliser l'adresse LAN du serveur ou l'URL HTTPS déployée.
- Fiches lexicales alimentées par l'API : sens, traductions acceptées et exemples, sans présenter les propositions non validées comme des faits.
- Formulaire de contribution avec sauvegarde de brouillon Continuum et checkpoint au passage en arrière-plan.\n- Capture audio locale en WAV PCM, mono, 16 kHz, limitée à 2 minutes et 20 Mio ; contrôle de l'en-tête WAV, de la durée, du format et calcul SHA-256.\n- Les fichiers audio sont conservés dans le stockage privé de l'application ; Continuum ne conserve que leur chemin et leurs métadonnées, jamais les octets audio. Les chemins restaurés sont confinés au répertoire privé, y compris en présence de liens symboliques.\n- Permissions microphone déclarées dans Android et iOS avec une explication destinée à l'utilisateur.\n- Portail d'apprentissage : alphabet, orthographe, grammaire, vocabulaire et clavier.
- Cache local des listes et fiches déjà consultées ; l'exploration et les fiches précédemment synchronisées restent accessibles sans réseau.
- Fondation d'authentification Supabase : inscription/connexion par e-mail et mot de passe, renouvellement du couple access/refresh token, déconnexion distante au mieux et déconnexion locale même hors ligne. Les jetons restent dans `flutter_secure_storage` (Keystore/Keychain), jamais dans Continuum.
- Le client Supabase est limité à Auth : toutes les données applicatives passent par l'API Go.
- Onglet Compte avec écrans de connexion et d'inscription, état de confirmation e-mail, restauration de session, conservation d'une session valide lors d'une indisponibilité réseau et déconnexion locale avec nettoyage sécurisé.

## À venir

Configuration du fournisseur e-mail et de la clé de signature JWT asymétrique, vérification réelle du parcours Auth de bout en bout, envoi sécurisé des fichiers audio vers un stockage objet via l'API Go, synchronisation serveur du consentement, file d'attente et synchronisation hors ligne, sélection dynamique de langue, validation communautaire, alignement texte-audio, import documentaire et export de corpus. Les données de démonstration ne sont pas des données linguistiques validées.
