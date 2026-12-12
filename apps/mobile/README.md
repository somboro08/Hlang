# Hlang Mobile

Application Flutter de Hlang. Cette version pose l'identité visuelle, la navigation principale, l'exploration lexicale, le portail d'apprentissage, l'authentification et le premier parcours de contribution.

## Démarrer

```bash
cd apps/mobile
flutter pub get
flutter run --dart-define=HLANG_API_BASE_URL=http://10.0.2.2:8080 --dart-define=HLANG_SUPABASE_URL=https://yeocimdvrjseybsfxlll.supabase.co --dart-define=HLANG_SUPABASE_PUBLISHABLE_KEY=sb_publishable_...
```

Flutter 3.32+ et Dart 3.5+ sont requis. Le module d'enregistrement utilise `record`.

## Continuum Flutter

Le formulaire de contribution et l'exploration utilisent `continuum_drafts` pour restaurer et sauvegarder automatiquement les brouillons locaux. Les octets audio et les secrets ne sont jamais enregistrés dans Continuum.

La dépendance pointe sur le commit `8723dad` de `somboro08/continuum-flutter`, branche de fondation du framework.

## Périmètre actuel

- Interface française, espace initial configuré Français → Bariba.
- Accueil et exploration alimentés par l'API Go (`GET /v1/items`). `HLANG_API_BASE_URL` configure l'API ; `10.0.2.2` correspond à l'émulateur Android.
- Fiches lexicales avec sens, traductions acceptées et exemples ; les propositions non validées ne sont pas présentées comme des faits.
- Formulaire de contribution avec sauvegarde de brouillon Continuum et checkpoint au passage en arrière-plan.
- Capture audio locale en WAV PCM, mono, 16 kHz, durée de 0,5 à 120 secondes et taille maximale de 12 Mio. Contrôle du conteneur WAV, du format, de la durée et calcul SHA-256.
- Lecture, reprise du brouillon et suppression de l'enregistrement local. Lors de la restauration, le fichier est contrôlé et son empreinte, sa taille et sa durée sont comparées aux métadonnées du brouillon.
- Les fichiers audio restent dans le stockage privé de l'application. Continuum conserve uniquement leur chemin et leurs métadonnées, jamais les octets audio. Les chemins sont confinés au répertoire privé, y compris en présence de liens symboliques.
- Consentement audio granulaire par finalité : écoute communautaire, recherche scientifique, entraînement de modèles IA et diffusion publique. Chaque choix est désactivé par défaut, sauvegardé avec version et horodatage, puis synchronisé avec Go. Les changements hors ligne restent dans une file ordonnée Continuum et sont retentés à la réouverture de l’écran de contribution ou au prochain changement.
- Permissions microphone déclarées dans Android et iOS avec une explication destinée à l'utilisateur.
- Portail d'apprentissage : alphabet, orthographe, grammaire, vocabulaire et clavier.
- Cache local des listes et fiches déjà consultées ; les données déjà synchronisées restent accessibles hors ligne.
- Authentification Supabase par e-mail et mot de passe, renouvellement des jetons et déconnexion locale sécurisée. Les jetons restent dans `flutter_secure_storage` (Keystore/Keychain), jamais dans Continuum.
- Supabase est utilisé uniquement pour Auth depuis l'application ; toutes les données applicatives passent par l'API Go.
- Onglet Compte avec inscription, connexion, état de confirmation e-mail, restauration de session et profil.

## À venir

- Synchronisation serveur des consentements via les routes Go déjà préparées.
- Sélection dynamique des langues, dialectes et orthographes dans les parcours de contribution.
- Alignement texte-audio avec édition temporelle et validation communautaire dédiée.
- Import documentaire et export de corpus versionnés.

## Audio et vérification communautaire

L'envoi audio utilise un UUID stable, une URL signée à usage unique et des checkpoints Continuum. Après une interruption, le même identifiant permet de reprendre ou de reconnaître un objet déjà transféré. Le serveur contrôle le fichier et crée la tâche de vérification après confirmation. L'onglet **Vérifier** affiche les tâches ouvertes, récupère une URL de lecture privée de courte durée et transmet les votes à l'API Go. La règle anti-auto-vérification est appliquée côté serveur et en base.

Le bucket Storage configuré par défaut côté API est `hlang-audio`. Il doit rester privé, autoriser `audio/wav` et accepter les fichiers jusqu'à la limite définie dans Supabase (12 Mio maximum).

La compilation mobile et les tests doivent rester verts avant toute livraison. Les données de démonstration ne sont pas des données linguistiques validées.

## Configuration Storage côté serveur

Le bucket Supabase existant **privé** `hlang-audio` est configuré avec une limite de 12 Mio et le type `audio/wav` autorisé. Ne pas créer un second bucket. Sur Render, configurer `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` et éventuellement `HLANG_AUDIO_BUCKET` sur le service Go. La clé service-role reste strictement côté serveur.

Appliquer `backend/database/migrations/007_audio_upload_pipeline.sql` après les migrations précédentes avant d'activer les routes audio.


## Community review

The **Vérifier** destination loads the authenticated review queue from the Go API. Audio tasks request a fresh five-minute private playback URL only when the user presses play; the app never stores that URL in Continuum. Voting is sent to the API and the task is removed from the local queue only after the server confirms the vote. The server remains authoritative for self-review prevention, consent eligibility, duplicate votes and task closure.
