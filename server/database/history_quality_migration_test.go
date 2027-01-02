package database

import (
	"database/sql"
	"testing"
)

// Les lectures qui ont encore leur journal disent tout de suite comment elles
// se sont passées ; les autres restent « pas mesurées », et non « sans coupure ».
func TestHistoryQualityIsReadFromTheLogsStillThere(t *testing.T) {
	openSeedDB(t)
	for _, stmt := range []string{
		`INSERT INTO users (id, username, password_hash) VALUES (1, 'lea', 'x')`,
		`INSERT INTO playback_history (id, user_id, started_at, ended_at) VALUES
			(1, 1, '2026-12-01', '2026-12-01'), (2, 1, '2026-12-01', '2026-12-01'),
			(3, 1, '2026-12-01', '2026-12-01'), (4, 1, '2026-12-01', '2026-12-01')`,
		`INSERT INTO playback_logs (history_id, has_error, stats) VALUES
			(1, 1, '{"sample_count": 9, "buffering_events": 2}'),
			(2, 0, '{"sample_count": 9}'), (3, 1, '')`,
	} {
		if _, err := DB.Exec(stmt); err != nil {
			t.Fatal(err)
		}
	}
	for _, m := range migrations {
		if m.name != "how each play went" {
			continue
		}
		for _, stmt := range m.stmts {
			if _, err := DB.Exec(stmt); err != nil && !isAlreadyAppliedColumn(stmt, err) {
				t.Fatal(err)
			}
		}
	}
	none := sql.NullInt64{}
	for id, want := range map[int]struct {
		hasError  bool
		buffering sql.NullInt64
	}{
		1: {true, sql.NullInt64{Int64: 2, Valid: true}},
		2: {false, sql.NullInt64{Int64: 0, Valid: true}},
		3: {true, none},
		4: {false, none},
	} {
		var hasError bool
		var buffering sql.NullInt64
		if err := DB.QueryRow(`SELECT has_error, buffering_events FROM playback_history WHERE id = ?`, id).
			Scan(&hasError, &buffering); err != nil {
			t.Fatal(err)
		}
		if hasError != want.hasError || buffering != want.buffering {
			t.Errorf("lecture %d : erreur %v, coupures %v ; attendu %+v", id, hasError, buffering, want)
		}
	}
}
