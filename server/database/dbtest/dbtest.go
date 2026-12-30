// Package dbtest donne aux tests une vraie base, au schéma à jour, sans rejouer
// les migrations à chaque fois.
//
// Les 600 tests des handlers repartaient chacun d'une base neuve et de toutes
// les migrations : les deux tiers de leur temps. Sous -race, le paquet frôlait
// les dix minutes que Go accorde à un paquet, et la release 243 est tombée
// dessus. Chaque migration ajoutée rapprochait la suivante de la limite.
package dbtest

import (
	"fmt"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"project-player/server/database"
	"project-player/server/safego"
)

// migrated est le contenu d'une base neuve passée par toutes les migrations,
// fabriqué une fois par binaire de test.
var migrated = sync.OnceValues(func() ([]byte, error) {
	dir, err := os.MkdirTemp("", "onyx-dbtest-")
	if err != nil {
		return nil, fmt.Errorf("template database folder: %w", err)
	}
	defer os.RemoveAll(dir)

	path := filepath.Join(dir, "template.db")
	db, err := database.InitDB(path)
	if err != nil {
		return nil, fmt.Errorf("template database: %w", err)
	}
	// Fermer la dernière connexion verse le journal WAL dans le fichier ; le
	// faire soi-même rend l'erreur, que la fermeture tairait.
	_, err = db.Exec(`PRAGMA wal_checkpoint(TRUNCATE)`)
	if closeErr := db.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return nil, fmt.Errorf("close the template database: %w", err)
	}
	return os.ReadFile(path)
})

// Open pose database.DB sur une base neuve, propre au test, et la referme à la
// fin : Windows refuse d'effacer le dossier d'une base ouverte.
//
// Avant de la refermer, elle attend les tâches de safego.Go. La release 244 est
// tombée sur l'une d'elles, partie d'un test et finie dans la base du suivant.
//
// Pas de t.Parallel() dans un test qui l'appelle : database.DB est global.
func Open(t testing.TB) {
	t.Helper()
	content, err := migrated()
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "test.db")
	if err := os.WriteFile(path, content, 0o600); err != nil {
		t.Fatalf("copy the template database: %v", err)
	}
	db, err := database.InitDB(path)
	if err != nil {
		t.Fatalf("InitDB: %v", err)
	}
	t.Cleanup(func() {
		if !safego.Wait(10 * time.Second) {
			t.Error("une tâche de fond tourne encore : elle toucherait la base du test suivant")
		}
		_ = db.Close()
	})
}
