# Hlang — e-mails de récupération de compte

La récupération de mot de passe utilise Supabase Auth pour générer un OTP de type `recovery`, puis Resend pour livrer ce code. La vérification du code et la modification du mot de passe restent effectuées par Supabase Auth.

## Variables à configurer sur Render

Dans le service Render qui exécute l'API Go Hlang, ajoute :

| Variable | Valeur |
| --- | --- |
| `RESEND_API_KEY` | Clé API privée Resend (`re_...`) |
| `HLANG_EMAIL_FROM` | Expéditeur validé dans Resend, par exemple `Hlang <noreply@ton-domaine-verifie.com>` |

L'API utilise aussi les variables serveur Supabase déjà nécessaires au stockage :

- `SUPABASE_URL` : URL HTTPS du projet Supabase.
- `SUPABASE_SERVICE_ROLE_KEY` : clé administrative serveur.

Ne copie jamais `SUPABASE_SERVICE_ROLE_KEY` ou `RESEND_API_KEY` dans Flutter, dans GitHub, dans une variable `--dart-define`, ni dans un dépôt. Elles doivent rester dans l'environnement privé du service Render.

Le domaine utilisé dans `HLANG_EMAIL_FROM` doit avoir été vérifié dans Resend et ses enregistrements DNS (SPF/DKIM) doivent être validés. Utilise une adresse d'expédition appartenant à ce domaine.

## Parcours utilisateur

1. Dans l'écran Compte, l'utilisateur choisit « Mot de passe oublié ? ».
2. Flutter envoie l'adresse à `POST /v1/auth/password-reset`.
3. L'API demande à Supabase Auth de générer un OTP `recovery`, puis envoie ce code par Resend.
4. L'application vérifie le code avec Supabase Auth et envoie le nouveau mot de passe à l'endpoint Auth de mise à jour de l'utilisateur.
5. La nouvelle session est conservée dans le stockage sécurisé de l'appareil.

L'API renvoie le même message d'acceptation même si l'adresse n'est associée à aucun compte, afin de ne pas révéler l'existence des comptes. Les demandes répétées pour la même adresse sont limitées à une par minute par instance API.

## Après configuration

- Déployer/redémarrer le service Render après l'ajout des variables.
- Vérifier `GET /readyz` pour la disponibilité générale de l'API.
- Tester avec un compte Hlang dont l'adresse e-mail est accessible.
- Vérifier l'arrivée du code dans la boîte de réception et dans les indésirables.
- Vérifier qu'un code invalide/expiré est refusé et qu'un code valide permet de se reconnecter avec le nouveau mot de passe.

L'API n'expose jamais le code OTP ni les clés dans ses réponses ou ses journaux.
