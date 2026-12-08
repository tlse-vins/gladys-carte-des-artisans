# Gladys de test (poste de développement)

Un Gladys complet dans un conteneur Docker-in-Docker (`gladys-test`), avec
l'intégration construite depuis ce dossier et installée en mode développeur
(image locale `carte-des-artisans-gladys:dev`, manifest lu dans l'étiquette
`io.gladysassistant.manifest`). Rien ne touche les autres projets Docker ni
les réglages de Docker Desktop.

Pourquoi Docker-in-Docker : Gladys doit être en réseau « host » ; en réseau
bridge, le réseau `gladys-integrations` interdit les échanges entre conteneurs
et l'intégration ne joint pas Gladys. Docker Desktop n'active pas le réseau
host par défaut.

```powershell
powershell -ExecutionPolicy Bypass -File dev\lancer.ps1 -Installer   # construit, démarre, installe ou met à jour
powershell -ExecutionPolicy Bypass -File dev\lancer.ps1 -Arreter     # arrête (données gardées)
powershell -ExecutionPolicy Bypass -File dev\lancer.ps1 -Effacer     # efface tout
docker exec gladys-test docker logs -f gladys-ext-dev-carte-des-artisans   # journaux de l'intégration
```

- Gladys : <http://localhost:8800>, compte `test@example.com` /
  `gladys-test-1234`, maison « Maison test » à Toulouse (créés par
  `-Installer`, uniquement pour ce Gladys local).
- Après une modification du code : relancer avec `-Installer` (image
  reconstruite, conteneur de l'intégration recréé).
- Le premier démarrage télécharge l'image Gladys dans le démon interne
  (~quelques minutes) ; elle est gardée dans le volume `docker-interne`.
- Les données viennent du vrai site (`cartedesartisans.fr/donnees/export/`).
