# Plus de Dependabot

- **Statut :** accepté.
- **Date :** 2026-12-07
- **Portée :** `.github/dependabot.yml` (supprimé). Remplace la ligne « Dependabot propose les
  mises à jour chaque semaine » de l'ADR-0051.

## Contexte

Dependabot ouvrait chaque semaine des PR de montée de version (Go, pub, actions, Docker). Elles
restaient ouvertes sans être lues et gênaient plus qu'elles n'aidaient. Les paquets sensibles de
l'app (media_kit, AetherEngine) sont de toute façon épinglés à la main, avec leur raison.

## Décision

`.github/dependabot.yml` est supprimé et les PR ouvertes (#21, #22, #24) sont fermées avec leurs
branches. Les dépendances se montent à la main, quand un besoin le demande.

## Conséquences

- Plus de PR automatiques. Une faille connue dans une dépendance ne sera plus signalée par une PR :
  il faut monter les versions de temps en temps soi-même.
- GitHub lit cette configuration sur la branche par défaut (`master`) : Dependabot ne s'arrête
  qu'une fois cette suppression arrivée sur `master`.
