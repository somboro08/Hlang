# 09 — Synchronisation hors ligne et reprise

## 1. Objectif

L'utilisateur doit pouvoir commencer une contribution sans réseau, sauvegarder localement, quitter l'application, revenir plus tard et reprendre l'envoi sans recommencer ni créer de doublon.

États à distinguer : brouillon local, prêt à envoyer, envoi en cours, interruption récupérable, objet transféré mais non finalisé, finalisé serveur, en revue et erreur nécessitant une action.

## 2. Responsabilités

- Continuum : persister les champs non sensibles, identifiant stable, chemin privé du média et métadonnées.
- Stockage sécurisé : conserver les tokens temporaires d'upload lorsque nécessaire.
- contribution_sync_service.dart : coordonner la file et les transferts, sans disperser la logique dans les widgets.
- API Go : authentifier, créer/retrouver l'opération idempotente, émettre ticket, vérifier objet et finaliser transactionnellement.
- Supabase Storage : bucket privé et accès signé limité.

## 3. Idempotence

Créer un UUID client stable une seule fois par contribution. Le conserver à travers retries et redémarrages. Le serveur doit reconnaître la même opération. La clé objet reste stable. L'empreinte SHA-256, taille et métadonnées permettent de détecter un fichier altéré.

Si le fichier local manque ou ne correspond plus à son empreinte, ne pas reprendre comme si de rien n'était. Une réponse réseau perdue ne signifie pas que le serveur n'a rien reçu : vérifier l'état avec le même identifiant avant de créer une nouvelle opération.

## 4. Upload TUS

Le backend peut fournir un ticket TUS avec endpoint, token, bucket, nom d'objet et méthode. Le client :
1. crée une session ;
2. envoie les métadonnées requises ;
3. récupère l'offset serveur ;
4. envoie des blocs (taille observée : 6 MiB) ;
5. après interruption, interroge l'offset par HEAD ;
6. reprend au dernier offset confirmé par le serveur ;
7. finalise l'upload ;
8. appelle le endpoint Go de finalisation.

L'offset serveur est la source de vérité, jamais l'offset local. Les sessions/tokens temporaires sont stockés dans flutter_secure_storage avec namespace hlang.secure., pas dans les brouillons ordinaires.

## 5. Renouvellement et expiration

Point critique à vérifier : le renouvellement d'un ticket expiré. Le client doit demander un nouveau ticket pour le même upload ID, sans réutiliser aveuglément un ancien token et sans créer un nouvel objet.

Cas à gérer :
- session valide : reprendre ;
- session expirée et objet incomplet : renouveler selon une stratégie idempotente ;
- objet complet : vérifier puis finaliser sans re-upload ;
- métadonnées ou fichier différents : refuser et demander une nouvelle contribution explicite.

Tester le renouvellement avec faux transport HTTP et environnement de test.

## 6. Interruptions

Tester perte réseau avant session, timeout après création, interruption pendant PATCH, arrêt du processus, expiration du token, session expirée, objet déjà complet, réponse finale perdue, fichier supprimé, compte déconnecté/suspendu et double clic.

Une seule contribution, un seul objet attendu et une seule tâche de revue doivent résulter des retries.

## 7. Consentements hors ligne

Les décisions sont historisées et les changements doivent être envoyés dans l'ordre. Un retrait ne doit pas être écrasé par un ancien grant arrivé plus tard. Définir version, séquence ou règle de résolution côté serveur.

## 8. Cache de lecture

Les listes, fiches et ressources pédagogiques peuvent être mises en cache par langue et paramètres. Afficher les données périmées, permettre lecture hors ligne et ne jamais transformer une proposition en donnée acceptée. Ne pas mettre en cache une URL signée comme une adresse permanente.

## 9. Tests de résilience

Offline avant envoi, retour réseau, coupure après session, coupure après PATCH, fermeture forcée, redémarrage, offset serveur différent, ticket expiré, réponse finale perdue, retry multiple, changement de compte, retrait de consentement, stockage plein et fichier manquant/altéré.
