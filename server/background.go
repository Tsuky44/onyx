package main

import (
	"context"

	"project-player/server/handlers"
	"project-player/server/indexer"
	"project-player/server/safego"
)

// startBackground lance les boucles de fond du serveur, qui tournent jusqu'à
// l'annulation de ctx. dataDir est le dossier de la base. Aucune ne se termine
// sur une panique : safego.Forever la journalise et relance la boucle.
func startBackground(ctx context.Context, dataDir string) {
	go safego.Forever("handlers.PlaybackTickets.RunReaper", func() { handlers.PlaybackTickets.RunReaper(ctx) })
	go safego.Forever("handlers.RunFederation", func() { handlers.RunFederation(ctx) })
	go safego.Forever("handlers.RunEmbySync", func() { handlers.RunEmbySync(ctx) })
	go safego.Forever("handlers.RunPlaybackActivity", func() { handlers.RunPlaybackActivity(ctx) })
	// Qui a l'app ouverte, et le journal des connexions.
	go safego.Forever("handlers.RunPresence", func() { handlers.RunPresence(ctx) })
	go safego.Forever("handlers.RunWatchParties", func() { handlers.RunWatchParties(ctx) })
	go safego.Forever("handlers.RunRemoteControl", func() { handlers.RunRemoteControl(ctx) })
	go safego.Forever("handlers.RunPush", func() { handlers.RunPush(ctx) })
	// La cloche, le suivi des demandes et ce qui s'annonce de lui-même.
	go safego.Forever("handlers.RunNotices", func() { handlers.RunNotices(ctx) })
	// L'idée du soir, en notification.
	go safego.Forever("handlers.RunTonight", func() { handlers.RunTonight(ctx) })
	// Les genres des titres, lus après le scan pour « Mes stats ».
	go safego.Forever("indexer.RunGenreFiller", func() { indexer.RunGenreFiller(ctx) })
	// Leur âge conseillé, pour les profils enfants. Lu même quand il n'y en a
	// aucun : le premier ne doit pas s'ouvrir sur une bibliothèque vide.
	go safego.Forever("indexer.RunAgeFiller", func() { indexer.RunAgeFiller(ctx) })
	// Leur équipe, leurs sujets et leur note, pour les idées du soir.
	go safego.Forever("indexer.RunTraitFiller", func() { indexer.RunTraitFiller(ctx) })
	// Les titres connus de TMDB, pour compléter la recherche des demandes (ADR-0135).
	handlers.StartRequestTitleIndex(ctx, dataDir)
	// Les affiches qu'un compagnon ne donne pas avec ses demandes.
	handlers.StartRequestPosters()
}
