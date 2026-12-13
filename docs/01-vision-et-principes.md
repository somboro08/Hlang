# 01 — Vision, origine et principes

## 1. Qu'est-ce que HLang ?

HLang est une plateforme de préservation, de structuration, d'apprentissage et de valorisation des langues, pensée à partir des langues africaines insuffisamment représentées dans les ressources numériques et les jeux de données d'intelligence artificielle.

Le premier terrain est le Bariba (Baatonum), avec un axe initial Français ↔ Bariba. L'architecture doit toutefois permettre d'ajouter d'autres langues sans reconstruire le produit.

HLang n'est pas simplement un dictionnaire mobile, un traducteur automatique ou une application d'enregistrement audio. C'est une infrastructure communautaire de données linguistiques : elle permet d'explorer, documenter, enrichir, vérifier, apprendre et publier des ressources fiables.

## 2. Problème à résoudre

Les langues peu dotées numériquement souffrent souvent de plusieurs manques simultanés :
- vocabulaire et sens dispersés dans des documents, livres, travaux, conversations et mémoires individuelles ;
- orthographes, variantes et usages dialectaux difficiles à retrouver ;
- exemples bilingues peu nombreux et rarement contextualisés ;
- enregistrements vocaux insuffisants, non transcrits ou dépourvus de métadonnées ;
- absence de provenance, de validation et de droits de réutilisation explicites ;
- difficulté à mobiliser une communauté pour contribuer et vérifier ;
- ressources pédagogiques et outils de saisie adaptés manquants ;
- données peu accessibles aux chercheurs et développeurs.

Le problème n'est donc pas seulement de traduire un mot. Il faut construire une matière première linguistique structurée, contextualisée, documentée, consentie et vérifiable.

## 3. Ambition à long terme

Construire un patrimoine linguistique numérique structuré et vivant, utilisable par les locuteurs, apprenants, enseignants, chercheurs, communautés et équipes de développement.

À terme, les données doivent pouvoir soutenir :
- traduction automatique et traduction en temps réel ;
- reconnaissance automatique de la parole (ASR) ;
- synthèse vocale (TTS) et parole fluide ;
- outils pédagogiques et dictionnaires ;
- recherches linguistiques et corpus scientifiques.

La collecte n'est pas une fin en soi. Elle doit produire des corpus de qualité, puis des usages éducatifs, scientifiques et technologiques. Quelques enregistrements ne suffisent pas à garantir un modèle performant.

## 4. Périmètre linguistique

### Première étape
- Langue prioritaire : Bariba / Baatonum.
- Langue d'interface et langue de traduction initiale : français.
- Couple de travail initial : Français → Bariba et Bariba → Français.

### Conception multilingue
Chaque langue doit pouvoir définir ses propres codes, noms, dialectes, zones d'usage, systèmes d'écriture, graphèmes, règles orthographiques versionnées, catégories, ressources pédagogiques et corpus.

Ne pas supposer qu'une langue utilise l'alphabet latin standard, qu'une correspondance caractère/son est simple ou qu'une orthographe est unique et immuable.

## 5. Six espaces fonctionnels

1. **Explorer** : chercher et consulter mots, sens, traductions, exemples, images, sons, catégories et relations.
2. **Contribuer** : ajouter mots, traductions, phrases, textes, enregistrements, images et traditions orales.
3. **Apprendre** : alphabet, sons, orthographe, grammaire, vocabulaire, leçons et exercices.
4. **Lire / découvrir** : proverbes, chants, récits, expressions et ressources culturelles.
5. **Écrire** : clavier adapté, caractères spécifiques, assistance orthographique et outils de saisie.
6. **Administration** : catalogue, contenus, rôles, validations, modération, imports et exports.

Ce sont les espaces conceptuels de la plateforme. Ils ne signifient pas que chaque parcours est déjà entièrement livré dans l'application.

## 6. Utilisateurs et rôles

- Visiteur : explore les ressources publiques.
- Locuteur / contributeur : propose des données, enregistre sa voix et suit ses contributions.
- Réviseur communautaire : vérifie les contributions d'autres personnes.
- Auteur pédagogique : rédige les leçons et ressources linguistiques.
- Réviseur linguistique : contrôle et publie les contenus pédagogiques.
- Administrateur linguistique : administre le catalogue, les contenus et les rôles.
- Chercheur / partenaire : utilise des corpus dont les droits autorisent l'usage.

Une personne peut avoir plusieurs usages. Un auteur ne doit jamais approuver sa propre ressource. Un contributeur ne doit jamais valider son propre enregistrement ou sa propre proposition.

## 7. Principes non négociables

### Qualité linguistique
- Ne jamais inventer un mot, une traduction, une règle ou un exemple Bariba.
- Distinguer brouillon, proposition, revue, acceptation, publication et rejet.
- Préserver les variantes et désaccords documentés.
- Conserver provenance, contexte, langue, dialecte et version d'orthographe.

### Respect des personnes
- Consentement explicite, granulaire, compréhensible et révocable pour les enregistrements.
- L'autorisation d'écoute communautaire ne donne pas automatiquement le droit d'entraîner une IA ou de diffuser publiquement.
- Expliquer les finalités avant la capture.
- Protéger l'identité des locuteurs et limiter les données personnelles.

### Contexte d'utilisation
- Concevoir pour connexions instables, forfaits limités et téléphones Android modestes.
- Autoriser la consultation hors ligne des ressources déjà téléchargées.
- Sauvegarder le travail localement et reprendre les envois interrompus.
- Ne pas exiger une connexion permanente.

### Architecture durable
- Bariba-first, mais multilingue.
- Identifiants stables et relations explicites.
- API métier comme autorité ; aucune sécurité critique uniquement côté client.
- Médias dans un stockage objet privé, métadonnées en base.
- Données et jeux de données versionnés.

## 8. Ce que HLang ne doit pas devenir

Ce n'est pas un traducteur qui présente des réponses non vérifiées comme certaines, une base ouverte à toutes les contributions sans revue, une application qui cède automatiquement les voix à l'entraînement IA, ni un dictionnaire limité à une seule traduction par mot.

## 9. Indicateurs de réussite

Mesurer la qualité plutôt que le seul volume : sens validés, couverture des catégories, exemples contextualisés, heures audio consenties par finalité, alignements validés, diversité des locuteurs, taux de correction, couverture pédagogique, corpus reproductibles et qualité des modèles sur des jeux de test indépendants.
