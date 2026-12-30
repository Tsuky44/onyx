# Une transaction réserve l'écriture dès son début

- **Statut :** accepté.
- **Date :** 2026-12-30
- **Portée :** `server/database/database.go`, `server/safego/safego.go`, `server/database/dbtest/dbtest.go`,
  `server/handlers/mediahub_holdings.go`.

## Contexte

La release 244 s'est arrêtée sur `go test`. Un test acceptait une demande d'accès pendant qu'une annonce, lancée
en tâche de fond, écrivait dans la base : « database is locked », réponse 500.

Le défaut existe aussi en service. Une transaction SQLite ouverte par `BEGIN` commence en lecture. Si une autre
connexion écrit avant qu'elle n'écrive elle-même, SQLite la refuse aussitôt, sans attendre `busy_timeout`.

## Décision

1. La base s'ouvre avec `_txlock=immediate` : une transaction prend la place d'écriture dès `BEGIN`, ou attend son
   tour jusqu'à cinq secondes.
2. Une transaction qui ne fait que lire s'ouvre avec `sql.TxOptions{ReadOnly: true}` et n'attend personne.
3. Les handlers lancent leurs tâches de fond par `safego.Go`. `dbtest` les attend avant de fermer la base d'un test.

## Conséquences

- Deux transactions qui écrivent passent l'une après l'autre. Elles doivent rester courtes, sans appel réseau.
- Un garde (`codeguard/background_task_test.go`) refuse `go safego.Run(` dans `handlers`.
