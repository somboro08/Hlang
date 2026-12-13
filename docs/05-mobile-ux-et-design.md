# 05 — Application mobile, UX et design

## 1. Technologie

L'application mobile est développée en Flutter dans apps/mobile/. Elle doit rester utilisable sur des appareils Android modestes et avec une connexion irrégulière. Le dépôt contient également les projets natifs iOS et les workflows de compilation.

## 2. Identité visuelle décidée

- Fond majoritairement blanc.
- Bleu pur et dérivés pour les actions principales.
- Bleu nuit et gris pour textes, icônes et éléments secondaires.
- Typographie assez grande et lisible.
- Icônes de la famille Iconsax.
- Interface épurée, minimaliste, claire et non générique.

Éviter les interfaces surchargées, les petits textes, les décorations sans fonction et les cartes répétitives. Le bleu guide l'action sans colorer chaque composant. L'icône de l'application doit provenir d'un asset de marque versionné et être déclinée pour les plateformes natives.

## 3. Langues

L'interface initiale est en français et le couple de travail initial est Français ↔ Bariba. Distinguer langue d'interface, langue source, langue cible, langue du contenu, dialecte et orthographe.

Les langues et ressources doivent provenir du catalogue API ; ne pas coder Bariba comme unique langue.

## 4. Navigation

Les six espaces conceptuels sont Explorer, Contribuer, Apprendre, Lire/Découvrir, Écrire et Administration. Le shell mobile peut regrouper ou déplacer certaines destinations selon la place disponible, mais toute entrée visible doit être réellement fonctionnelle. Éviter les boutons décoratifs ou les écrans qui donnent l'impression d'être opérationnels alors qu'ils ne le sont pas.

## 5. Formulaires et clavier

- sauvegarde automatique locale ;
- restauration après navigation et redémarrage ;
- checkpoint lors du passage en arrière-plan ;
- validation sans perdre les valeurs ;
- indication distincte de sauvegarde locale et de synchronisation ;
- suppression explicite d'un brouillon ;
- prévention des doubles soumissions ;
- confirmation des opérations irréversibles.

Les champs actifs doivent rester visibles au-dessus du clavier. La restauration ne doit pas déplacer le curseur ou ouvrir le clavier de façon inattendue.

## 6. Accessibilité

Cibles tactiles confortables, contraste suffisant, libellés explicites, état actif non indiqué uniquement par la couleur, support lecteur d'écran, adaptation aux petits écrans et animations légères.

## 7. Cache et hors ligne

Les listes, fiches et leçons consultées peuvent être mises en cache. Afficher fraîcheur et disponibilité hors ligne. Une contribution en attente ne doit pas être présentée comme publiée. Les médias lourds ne sont pas téléchargés automatiquement sans contrôle. Les URL signées ne sont pas des URLs permanentes.

## 8. Erreurs

Réseau absent : conserver et réessayer. Session expirée : reconnexion sans perte de brouillon. Conflit : expliquer la résolution. Fichier local manquant : signaler que l'audio doit être refait si aucune copie ne subsiste. Refus serveur : conserver le brouillon et afficher le motif utile. Erreur inattendue : diagnostic non sensible, sans stack trace.

## 9. Organisation du code

Respecter les responsabilités existantes : core pour configuration, réseau, auth, stockage sécurisé, thème et erreurs ; features pour les domaines ; contribution pour capture et synchronisation ; account pour profil et confidentialité ; learning pour portail pédagogique ; explore pour recherche et fiches. Ne pas refactoriser massivement sans bénéfice vérifiable et tests de non-régression.
