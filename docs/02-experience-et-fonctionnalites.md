# 02 — Expérience utilisateur et fonctionnalités

## 1. Principes généraux

L'utilisateur doit pouvoir trouver une information sans être obligé de contribuer, et contribuer sans maîtriser le vocabulaire scientifique du corpus. Les parcours doivent rester utilisables avec une connexion intermittente, après fermeture forcée de l'application, avec le clavier ouvert, ou lorsque l'envoi d'un fichier est interrompu.

Toujours distinguer **sauvegardé localement** et **synchronisé avec le serveur**.

## 2. Explorer

L'espace Explorer commence par le choix des langues et un champ de recherche. La configuration initiale est Français ↔ Bariba. Les langues, catégories et contenus doivent venir du catalogue serveur, et non être figés dans le code.

Premières catégories demandées :
- animaux ;
- plantes et arbres ;
- objets domestiques et objets de la maison.

Les résultats doivent pouvoir être filtrés par catégorie, type de ressource, langue, dialecte et statut public. La recherche doit supporter pagination stable, états vides, cache et erreurs réseau.

Une fiche linguistique peut contenir :
- forme principale et variantes ;
- un ou plusieurs sens ;
- définitions, notes d'usage et domaine ;
- plusieurs traductions ;
- exemples bilingues et contexte ;
- dialecte et orthographe/version ;
- prononciation et audio autorisé ;
- images et médias dont les droits autorisent l'affichage ;
- relations vers mots, concepts, expressions et textes ;
- provenance et statut éditorial.

Les propositions non validées ne doivent jamais être présentées comme des faits. Elles doivent être clairement étiquetées.

### Recherche et découverte par image
L'utilisateur doit pouvoir parcourir des images d'objets, animaux, plantes ou situations et découvrir les ressources linguistiques associées. Une image est un point d'entrée sémantique, pas une preuve automatique d'une traduction. Source, droits, auteur et relations doivent être conservés.

## 3. Contribuer

Types de contributions :
- forme lexicale ou variante ;
- nouveau sens ou précision ;
- traduction ;
- phrase d'exemple ;
- proverbe, expression ou adage ;
- chant, récit ou tradition orale ;
- enregistrement audio ;
- image ou média ;
- correction ;
- alignement de segments texte-audio.

Parcours générique :
1. choisir langue, dialecte et orthographe si disponibles ;
2. choisir le type de contribution ;
3. saisir le contenu et son contexte ;
4. ajouter les informations facultatives ;
5. déclarer les droits et consentements pour les médias ;
6. laisser le brouillon être sauvegardé automatiquement ;
7. soumettre lorsque le réseau est disponible ;
8. suivre le statut ;
9. corriger et resoumettre si nécessaire.

Les formulaires doivent rester simples pour les débutants. Les champs avancés peuvent être repliés. Une erreur doit conserver les valeurs. Une fermeture d'écran déclenche un checkpoint. Les octets audio et image ne sont jamais intégrés aux brouillons ordinaires Continuum.

États à distinguer : brouillon local, en attente d'envoi, transfert en cours, envoyé, en revue, accepté/publié, rejeté, à corriger et erreur récupérable.

## 4. Apprendre

Le portail est organisé par langue et niveau :
- alphabet et graphèmes ;
- phonèmes et exemples sonores ;
- orthographe, règles et exceptions versionnées ;
- grammaire ;
- vocabulaire thématique ;
- leçons et exercices ;
- références linguistiques.

Les contenus sont structurés et versionnés. Ils passent par un workflow éditorial : brouillon, soumission, revue, publication ou rejet. Les ressources consultées doivent être mises en cache pour lecture hors ligne.

Ne jamais inventer du contenu Bariba pour remplir l'interface. En l'absence de validation humaine, afficher honnêtement un contenu indisponible ou en préparation.

## 5. Lire et découvrir

Cet espace accueille proverbes, chants, contes, récits, expressions idiomatiques, textes et dialogues. Une ressource peut être reliée à plusieurs mots, sens, événements, lieux et médias.

Conserver texte original, traductions, variantes, contexte culturel, informations de collecte et droits. Les contenus protégés ne sont pas publiables sans autorisation.

## 6. Écrire

L'expérience cible comprend un clavier Bariba configurable depuis l'alphabet et l'orthographe publiés, des graphèmes spécifiques, diacritiques, variantes, suggestions orthographiques non intrusives et accès au dictionnaire pendant la saisie.

Le clavier ne doit pas figer des caractères supposés. Il doit être généré à partir des graphèmes validés pour la langue et la version d'orthographe choisies.

## 7. Vérifier

La file de revue propose les tâches éligibles. L'utilisateur reçoit les informations nécessaires sans exposer inutilement l'identité du contributeur. La lecture audio utilise une URL privée de courte durée. Les votes possibles sont approuver, rejeter ou demander une révision.

Le serveur et la base interdisent l'auto-validation, les votes en double et les décisions hors quorum. Une demande de révision doit permettre à l'auteur de comprendre le problème, corriger puis soumettre à nouveau. Les décisions doivent être auditables.

## 8. Administration et import documentaire

Administration : catalogue de langues, dialectes, orthographes, catégories, contenus, rôles, revue, modération, signalements, consentements, droits et exports.

L'import d'un livre ou document suit un pipeline contrôlé : dépôt, provenance et droits, extraction OCR/texte, segmentation, dédoublonnage, propositions assistées, revue humaine et publication versionnée. L'IA peut suggérer, jamais déclarer seule une donnée linguistique validée.

## 9. Compte et paramètres

Parcours attendus : inscription, confirmation d'e-mail, connexion, restauration de session, récupération du mot de passe, profil modifiable, historique des contributions, consentements, export des données, suppression du compte et déconnexion hors ligne.

L'adresse e-mail et les métadonnées sensibles ne doivent pas être exposées publiquement par défaut.

## 10. États transverses

Chaque écran réseau distingue chargement, contenu, cache périmé, absence de résultat, erreur réseau récupérable, erreur serveur, session expirée et action locale en attente. Aucune erreur ne doit provoquer une perte silencieuse de saisie.
