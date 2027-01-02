package database

import (
	"database/sql"
	"fmt"
	"log"
	"os"
	"strconv"
	"strings"
)

// Schema migrations.
//
// The schema used to be a single flat list of statements replayed in full on
// every start, with ALTER TABLE failures filtered by matching on the error
// string. That worked, but it left three real problems: nothing recorded what
// had run, so ordering was implicit and a statement could never be changed once
// shipped; a genuine failure whose message happened to contain "duplicate
// column name" was swallowed; and a half-applied change left no trace.
//
// Now each change is a numbered migration, applied once, inside a transaction,
// and recorded in schema_migrations. Adding a column is a new entry at the
// bottom of the list — never an edit to an existing one, because the installs
// in the wild have already run it.
type migration struct {
	id    int
	name  string
	stmts []string
	// run, quand il est là, s'exécute après stmts dans la même transaction :
	// pour une transformation des données que SQL seul ne sait pas faire.
	run func(*sql.Tx) error
}

// migrations must stay ordered by id, and ids must never be reused.
var migrations = []migration{
	{
		id:   1,
		name: "baseline",
		// Everything the flat list built, as it stood when migrations were
		// introduced. On an existing install every statement here is a no-op;
		// on a fresh one it builds the whole schema.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS users (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				username TEXT NOT NULL UNIQUE,
				password_hash TEXT NOT NULL
			);`,

			// Medias Table (Hierarchical: Show -> Season -> Episode, or Movie)
			`CREATE TABLE IF NOT EXISTS medias (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				type TEXT NOT NULL CHECK(type IN ('movie', 'show', 'season', 'episode')),
				title TEXT NOT NULL,
				file_path TEXT,
				duration INTEGER DEFAULT 0,
				parent_id INTEGER,
				poster_url TEXT,
				overview TEXT,
				release_date TEXT,
				tmdb_id INTEGER,
				created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
				FOREIGN KEY (parent_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_medias_parent_id ON medias(parent_id);`,
			`CREATE INDEX IF NOT EXISTS idx_medias_type ON medias(type);`,

			// Intro/outro timestamps.
			`ALTER TABLE medias ADD COLUMN intro_start INTEGER DEFAULT 0;`,
			`ALTER TABLE medias ADD COLUMN intro_end INTEGER DEFAULT 0;`,
			`ALTER TABLE medias ADD COLUMN outro_start INTEGER DEFAULT 0;`,
			`ALTER TABLE medias ADD COLUMN outro_end INTEGER DEFAULT 0;`,
			// imdb_id caches TheIntroDB lookups.
			`ALTER TABLE medias ADD COLUMN imdb_id TEXT;`,
			// Season/episode numbers for TMDB episode metadata.
			`ALTER TABLE medias ADD COLUMN season_number INTEGER DEFAULT 0;`,
			`ALTER TABLE medias ADD COLUMN episode_number INTEGER DEFAULT 0;`,
			// Streaming optimization columns.
			`ALTER TABLE medias ADD COLUMN file_size INTEGER DEFAULT 0;`,
			`ALTER TABLE medias ADD COLUMN tracks_json TEXT;`,
			`ALTER TABLE medias ADD COLUMN probed_at TIMESTAMP;`,
			`ALTER TABLE medias ADD COLUMN file_mod_time INTEGER DEFAULT 0;`,
			`ALTER TABLE medias ADD COLUMN gop_seconds REAL;`,

			`CREATE TABLE IF NOT EXISTS progressions (
				user_id INTEGER NOT NULL,
				media_id INTEGER NOT NULL,
				current_position_seconds INTEGER NOT NULL DEFAULT 0,
				is_finished BOOLEAN NOT NULL DEFAULT 0,
				updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (user_id, media_id),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
			// Ordering for the home "Continue Watching" row.
			`CREATE INDEX IF NOT EXISTS idx_progressions_updated_at ON progressions(updated_at DESC);`,

			`CREATE TABLE IF NOT EXISTS sessions (
				token TEXT PRIMARY KEY,
				user_id INTEGER NOT NULL,
				created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,

			// User-dismissed entries hidden from the home "Continue Watching" row only.
			`CREATE TABLE IF NOT EXISTS continue_watching_hidden (
				user_id INTEGER NOT NULL,
				entry_key TEXT NOT NULL,
				hidden_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (user_id, entry_key),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,

			// Pre-extracted external .vtt tracks discovered at scan time.
			`CREATE TABLE IF NOT EXISTS subtitles (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				media_id INTEGER NOT NULL,
				language TEXT NOT NULL,
				title TEXT,
				path TEXT NOT NULL,
				created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
				UNIQUE(media_id, language),
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_subtitles_media_id ON subtitles(media_id);`,
			// partial=1 means the .vtt only covers the beginning of the media: it is
			// written by the fast head pass so subtitles are usable within seconds on
			// a large remux, and replaced by the complete pass shortly after.
			`ALTER TABLE subtitles ADD COLUMN partial INTEGER NOT NULL DEFAULT 0;`,

			// App-wide settings (MediaHub, TMDB, library paths) — overrides env when set.
			`CREATE TABLE IF NOT EXISTS app_settings (
				key TEXT PRIMARY KEY,
				value TEXT NOT NULL,
				updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
			);`,

			// --- Administration rights (lot A) ---
			// The permission set is fixed by design (6 flags), so they live as columns
			// on users rather than in a join table: no join on the auth hot path.
			// is_owner is asymmetric and separate: the owner can demote any admin,
			// nobody can demote the owner. See docs/adr/0001-user-permissions.md.
			`ALTER TABLE users ADD COLUMN is_owner BOOLEAN NOT NULL DEFAULT 0;`,
			`ALTER TABLE users ADD COLUMN perm_manage_settings BOOLEAN NOT NULL DEFAULT 0;`,
			`ALTER TABLE users ADD COLUMN perm_manage_library BOOLEAN NOT NULL DEFAULT 0;`,
			`ALTER TABLE users ADD COLUMN perm_manage_users BOOLEAN NOT NULL DEFAULT 0;`,
			`ALTER TABLE users ADD COLUMN perm_delete_media BOOLEAN NOT NULL DEFAULT 0;`,
			`ALTER TABLE users ADD COLUMN perm_invite_users BOOLEAN NOT NULL DEFAULT 0;`,
			// request_media is the one permission a plain household account gets.
			`ALTER TABLE users ADD COLUMN perm_request_media BOOLEAN NOT NULL DEFAULT 1;`,
			// Invitation template: the permissions this user's links will grant. The
			// inviter never picks them — an admin sets them when granting invite_users,
			// which is what makes invite_users non-escalating.
			`ALTER TABLE users ADD COLUMN invite_grants TEXT NOT NULL DEFAULT '';`,

			// Single-use invitation links. grants is frozen at creation time; revoking
			// invite_users from the inviter cascades to their pending links.
			`CREATE TABLE IF NOT EXISTS invitations (
				token TEXT PRIMARY KEY,
				inviter_id INTEGER NOT NULL,
				grants TEXT NOT NULL DEFAULT '',
				status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending', 'used', 'revoked')),
				created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
				expires_at TEXT NOT NULL,
				used_at TIMESTAMP,
				used_by_user_id INTEGER,
				FOREIGN KEY (inviter_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (used_by_user_id) REFERENCES users(id) ON DELETE SET NULL
			);`,
			`CREATE INDEX IF NOT EXISTS idx_invitations_inviter_id ON invitations(inviter_id);`,

			// One-shot backfill for installs that predate permissions: the oldest
			// account is the one that set the server up, so it becomes the owner.
			// Guarded by NOT EXISTS so a later ownership transfer is never undone.
			`UPDATE users SET
				is_owner = 1,
				perm_manage_settings = 1,
				perm_manage_library = 1,
				perm_manage_users = 1,
				perm_delete_media = 1,
				perm_invite_users = 1,
				perm_request_media = 1
			WHERE id = (SELECT MIN(id) FROM users)
			  AND NOT EXISTS (SELECT 1 FROM users WHERE is_owner = 1);`,
		},
	},
	{
		id:   2,
		name: "hot path indexes",
		// Each of these backs a query that used to force a full scan of medias.
		stmts: []string{
			// The indexer asks "is this file already indexed?" once per video file
			// found on disk. Without an index that is one full table scan per file,
			// i.e. quadratic in library size — by far the dominant cost of a scan.
			//
			// Deliberately NOT unique: an existing install may already hold duplicate
			// rows (that is what DedupeDuplicateShows/Movies clean up), and a UNIQUE
			// index would fail to build and take the server down at startup.
			`CREATE INDEX IF NOT EXISTS idx_medias_file_path ON medias(file_path);`,

			// tmdb_id lookups: attachLocalIDs (person/collection screens), canonical
			// show/movie resolution, and duplicate detection.
			`CREATE INDEX IF NOT EXISTS idx_medias_tmdb_id ON medias(tmdb_id);`,

			// GetMovies/GetShows filter on type and order by title. The composite
			// serves both halves, so the sort is read off the index instead of being
			// materialised on every request.
			`CREATE INDEX IF NOT EXISTS idx_medias_type_title ON medias(type, title);`,

			// Season/episode tree walks are always "children of X of type Y".
			`CREATE INDEX IF NOT EXISTS idx_medias_parent_type ON medias(parent_id, type);`,

			// The two composites above start with the same column as the original
			// single-column indexes, so those are now dead weight: they cost writes
			// on every scan insert and are never chosen.
			`DROP INDEX IF EXISTS idx_medias_parent_id;`,
			`DROP INDEX IF EXISTS idx_medias_type;`,

			// The library screens all join progressions the other way round:
			//   LEFT JOIN progressions p ON p.media_id = m.id AND p.user_id = ?
			// medias drives that join, so the (user_id, media_id) primary key cannot
			// serve it — media_id is not its leading column — and SQLite falls back
			// to scanning progressions once per media row.
			`CREATE INDEX IF NOT EXISTS idx_progressions_media_id ON progressions(media_id, user_id);`,
		},
	},
	{
		id:   3,
		name: "session idle deadline",
		stmts: []string{
			// Sessions expire on inactivity, not on age. Bumping created_at would lie
			// about when the session was opened, so the sliding deadline gets its own
			// column; NULL means "never seen since login", and the expiry check falls
			// back to created_at for rows that predate this.
			`ALTER TABLE sessions ADD COLUMN last_seen_at TIMESTAMP;`,
			// Session lookups are by token (the primary key), but expiry sweeps read
			// by age and admin resets delete by user.
			`CREATE INDEX IF NOT EXISTS idx_sessions_user_id ON sessions(user_id);`,
		},
	},
	{
		id:   4,
		name: "device pairing",
		stmts: []string{
			// TV pairing. A television has no keyboard, so it never types a
			// password: it opens a pairing, shows the short code as a QR, and
			// polls until a phone that is already signed in approves it. The
			// row holds the session token created at approval, which the TV
			// then collects exactly once.
			`CREATE TABLE IF NOT EXISTS device_pairings (
				device_code TEXT PRIMARY KEY,
				user_code TEXT NOT NULL UNIQUE,
				device_name TEXT NOT NULL DEFAULT '',
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				expires_at TIMESTAMP NOT NULL,
				approved_user_id INTEGER,
				session_token TEXT,
				FOREIGN KEY (approved_user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			// The phone approves by short code, and the reaper sweeps by expiry.
			`CREATE INDEX IF NOT EXISTS idx_device_pairings_user_code ON device_pairings(user_code);`,
			`CREATE INDEX IF NOT EXISTS idx_device_pairings_expires_at ON device_pairings(expires_at);`,
		},
	},
	{
		id:   5,
		name: "access requests",
		stmts: []string{
			// Demandes d'accès : la sonnette du serveur. Quelqu'un qui possède
			// déjà un compte ailleurs — ou personne du tout — propose un
			// identifiant, et un administrateur décide. Tant que la demande est
			// en attente, aucun compte n'existe : la ligne porte le hash du mot
			// de passe proposé et rien d'autre, et un refus ne laisse rien
			// derrière lui.
			//
			// C'est le pendant tiré de l'invitation, qui est poussée : l'un part
			// de l'administrateur, l'autre du demandeur.
			`CREATE TABLE IF NOT EXISTS access_requests (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				request_code TEXT NOT NULL UNIQUE,
				username TEXT NOT NULL,
				password_hash TEXT NOT NULL,
				device_name TEXT NOT NULL DEFAULT '',
				message TEXT NOT NULL DEFAULT '',
				status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending', 'approved', 'denied')),
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				expires_at TIMESTAMP NOT NULL,
				decided_at TIMESTAMP,
				decided_by_user_id INTEGER,
				created_user_id INTEGER,
				session_token TEXT,
				FOREIGN KEY (decided_by_user_id) REFERENCES users(id) ON DELETE SET NULL,
				FOREIGN KEY (created_user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			// Le demandeur relève par son code privé ; l'administrateur liste
			// les demandes en attente ; le balayeur passe par l'échéance.
			`CREATE UNIQUE INDEX IF NOT EXISTS idx_access_requests_code ON access_requests(request_code);`,
			`CREATE INDEX IF NOT EXISTS idx_access_requests_status ON access_requests(status, created_at);`,
			`CREATE INDEX IF NOT EXISTS idx_access_requests_expires_at ON access_requests(expires_at);`,
		},
	},
	{
		id:   6,
		name: "server federation",
		stmts: []string{
			// Serveurs liés (ADR-0017). Une ligne par serveur distant, reconnu à
			// son identité et non à son adresse : le même serveur se joint parfois
			// par l'IP locale, parfois par un nom de domaine. Le secret est partagé
			// par la paire et présenté à chaque appel entre serveurs. Le lien n'a
			// cours que lorsque les deux administrateurs ont accepté.
			`CREATE TABLE IF NOT EXISTS peer_servers (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				server_id TEXT NOT NULL UNIQUE,
				name TEXT NOT NULL DEFAULT '',
				url TEXT NOT NULL,
				secret TEXT NOT NULL,
				local_approved INTEGER NOT NULL DEFAULT 0,
				remote_approved INTEGER NOT NULL DEFAULT 0,
				approval_sent INTEGER NOT NULL DEFAULT 1,
				last_error TEXT NOT NULL DEFAULT '',
				last_contact_at TIMESTAMP,
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
			);`,
			// Un compte d'ici et le compte de la même personne sur un serveur lié.
			// pushed_seq est ce qui a déjà été transmis de progress_changes.
			`CREATE TABLE IF NOT EXISTS account_links (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				user_id INTEGER NOT NULL,
				peer_id INTEGER NOT NULL,
				remote_user_id INTEGER NOT NULL,
				remote_username TEXT NOT NULL DEFAULT '',
				pushed_seq INTEGER NOT NULL DEFAULT 0,
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				UNIQUE(peer_id, user_id),
				UNIQUE(peer_id, remote_user_id),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (peer_id) REFERENCES peer_servers(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_account_links_user ON account_links(user_id);`,
			// La preuve qu'une personne détient ce compte, remise à l'autre serveur
			// par l'appareil : à usage unique et de courte durée.
			`CREATE TABLE IF NOT EXISTS link_codes (
				code TEXT PRIMARY KEY,
				user_id INTEGER NOT NULL,
				expires_at TIMESTAMP NOT NULL,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			// Le journal des progressions modifiées. Tenu par déclencheurs pour
			// que toute écriture — lecture, vu/non vu, rejeu hors ligne, import
			// d'un serveur lié — soit transmise sans qu'aucun handler n'ait à y
			// penser. Une ligne par (compte, média) : le numéro est repris à
			// chaque modification, donc la table ne grossit pas avec le temps.
			`CREATE TABLE IF NOT EXISTS progress_changes (
				seq INTEGER PRIMARY KEY AUTOINCREMENT,
				user_id INTEGER NOT NULL,
				media_id INTEGER NOT NULL,
				UNIQUE(user_id, media_id)
			);`,
			`CREATE TRIGGER IF NOT EXISTS trg_progress_changes_insert AFTER INSERT ON progressions BEGIN
				DELETE FROM progress_changes WHERE user_id = NEW.user_id AND media_id = NEW.media_id;
				INSERT INTO progress_changes(user_id, media_id) VALUES (NEW.user_id, NEW.media_id);
			END;`,
			`CREATE TRIGGER IF NOT EXISTS trg_progress_changes_update AFTER UPDATE ON progressions BEGIN
				DELETE FROM progress_changes WHERE (user_id = OLD.user_id AND media_id = OLD.media_id)
					OR (user_id = NEW.user_id AND media_id = NEW.media_id);
				INSERT INTO progress_changes(user_id, media_id) VALUES (NEW.user_id, NEW.media_id);
			END;`,
			`CREATE TRIGGER IF NOT EXISTS trg_progress_changes_delete AFTER DELETE ON progressions BEGIN
				DELETE FROM progress_changes WHERE user_id = OLD.user_id AND media_id = OLD.media_id;
			END;`,
			// L'historique existant entre au journal, pour qu'un premier lien
			// transmette tout ce qui a déjà été regardé.
			`INSERT OR IGNORE INTO progress_changes(user_id, media_id)
				SELECT user_id, media_id FROM progressions ORDER BY updated_at;`,
		},
	},
	{
		id:   7,
		name: "devices and playback history",
		stmts: []string{
			// Ce que l'appareil annonce de lui-même (en-têtes X-Onyx-Device et
			// X-Onyx-Client), pour que la liste des appareils connectés dise
			// « Salon · Android TV » plutôt qu'un jeton anonyme.
			`ALTER TABLE sessions ADD COLUMN device_name TEXT NOT NULL DEFAULT '';`,
			`ALTER TABLE sessions ADD COLUMN client TEXT NOT NULL DEFAULT '';`,

			// Une ligne par lecture : qui a regardé quoi, sur quel appareil, et
			// combien de temps réellement (les pauses ne comptent pas). Le titre
			// est figé à l'écriture — un média supprimé ou réindexé sous un autre
			// id ne doit pas effacer l'historique ni ses statistiques.
			`CREATE TABLE IF NOT EXISTS playback_history (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				user_id INTEGER NOT NULL,
				media_id INTEGER,
				media_type TEXT NOT NULL DEFAULT '',
				title TEXT NOT NULL DEFAULT '',
				subtitle TEXT NOT NULL DEFAULT '',
				show_id INTEGER,
				show_title TEXT NOT NULL DEFAULT '',
				device_name TEXT NOT NULL DEFAULT '',
				client TEXT NOT NULL DEFAULT '',
				play_method TEXT NOT NULL DEFAULT '',
				started_at TIMESTAMP NOT NULL,
				ended_at TIMESTAMP NOT NULL,
				watched_seconds INTEGER NOT NULL DEFAULT 0,
				position_seconds INTEGER NOT NULL DEFAULT 0,
				duration_seconds INTEGER NOT NULL DEFAULT 0,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE SET NULL
			);`,
			`CREATE INDEX IF NOT EXISTS idx_playback_history_started ON playback_history(started_at);`,
			`CREATE INDEX IF NOT EXISTS idx_playback_history_user ON playback_history(user_id, started_at);`,
		},
	},
	{
		id:   8,
		name: "scan attempt bookkeeping",
		stmts: []string{
			// Quand la détection du générique a été tentée sur un épisode. Sans
			// elle, un épisode sur lequel ni IntroDB ni les chapitres ne trouvent
			// rien — le cas le plus courant — était réanalysé à chaque scan, et
			// avec lui toute sa saison.
			`ALTER TABLE medias ADD COLUMN intro_checked_at TIMESTAMP;`,
			// Quand ffprobe a échoué sur un fichier présent. Même raison : un
			// fichier illisible était relu à chaque scan. Les deux marques sont
			// effacées quand le fichier change.
			`ALTER TABLE medias ADD COLUMN probe_failed_at TIMESTAMP;`,
		},
	},
	{
		id:   9,
		name: "emby progress sync",
		stmts: []string{
			// Un compte Emby par utilisateur, dont la progression est échangée
			// dans les deux sens. Le mot de passe n'est jamais gardé : seul le
			// jeton rendu par Emby l'est. pushed_seq suit progress_changes comme
			// account_links.pushed_seq.
			`CREATE TABLE IF NOT EXISTS emby_links (
				user_id INTEGER PRIMARY KEY,
				url TEXT NOT NULL,
				emby_user_id TEXT NOT NULL,
				emby_username TEXT NOT NULL DEFAULT '',
				access_token TEXT NOT NULL,
				device_id TEXT NOT NULL,
				pushed_seq INTEGER NOT NULL DEFAULT 0,
				last_sync_at TIMESTAMP,
				last_error TEXT NOT NULL DEFAULT '',
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   10,
		name: "per-play client logs",
		stmts: []string{
			// Ce que le client a écrit pendant une lecture, rattaché à la ligne
			// d'historique de cette lecture-là.
			//
			// Une seule ligne par lecture, remplacée en bloc : le client envoie
			// la tranche entière à la fin plutôt que ligne à ligne, ce qui évite
			// autant une accumulation à dédupliquer qu'un aller-retour toutes
			// les quelques secondes depuis un téléphone.
			//
			// has_error est extrait à l'écriture parce que c'est ce qui décide
			// si la ligne d'historique survit : une lecture de trois secondes
			// est normalement effacée comme une ouverture accidentelle, sauf
			// quand ces trois secondes sont précisément la panne qu'on cherche.
			`CREATE TABLE IF NOT EXISTS playback_logs (
				history_id INTEGER PRIMARY KEY,
				has_error INTEGER NOT NULL DEFAULT 0,
				line_count INTEGER NOT NULL DEFAULT 0,
				body TEXT NOT NULL DEFAULT '',
				updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				FOREIGN KEY (history_id) REFERENCES playback_history(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   11,
		name: "per-play client stats",
		stmts: []string{
			// Ce que la lecture a mesuré d'elle-même : cadence rendue, débit
			// moyen, décodeur retenu, images perdues, mises en tampon.
			//
			// Dans la même ligne que le journal parce que c'est la même chose
			// vue deux fois — ce que la séance a raconté, et ce qu'elle a fait —
			// et que les deux naissent et meurent ensemble. Une colonne plutôt
			// qu'une table : elles seraient toujours jointes.
			//
			// Le contenu est un objet JSON laissé libre. Les mesures
			// disponibles diffèrent d'un moteur à l'autre — mpv compte les
			// octets démuxés, ExoPlayer les octets chargés, le web ne compte
			// rien — et figer ça en colonnes obligerait à migrer la base
			// chaque fois qu'un moteur apprend à répondre une question de plus.
			`ALTER TABLE playback_logs ADD COLUMN stats TEXT NOT NULL DEFAULT '';`,
		},
	},
	{
		id:   12,
		name: "emby sync baselines",
		stmts: []string{
			// Le dernier état sur lequel Onyx et Emby étaient d'accord, par
			// contenu. C'est lui qui dit qui a bougé depuis : un seul côté
			// différent de cet accord, c'est lui qui a raison, quelles que
			// soient les dates. Les dates d'Emby ne peuvent pas le dire à sa
			// place — son LastPlayedDate est l'heure du début de la dernière
			// lecture, pas de sa dernière modification.
			`CREATE TABLE IF NOT EXISTS emby_baselines (
				user_id INTEGER NOT NULL,
				type TEXT NOT NULL,
				tmdb_id INTEGER NOT NULL,
				season INTEGER NOT NULL,
				episode INTEGER NOT NULL,
				position INTEGER NOT NULL,
				finished INTEGER NOT NULL,
				PRIMARY KEY (user_id, type, tmdb_id, season, episode),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   13,
		name: "hash session tokens",
		// Les jetons de connexion ne sont plus gardés qu'en empreinte : voir
		// SessionTokenDigest. Les appareils déjà connectés le restent, puisque
		// c'est le jeton qu'ils présentent qui est haché à chaque requête.
		run: hashStoredSessionTokens,
	},
	{
		id:   14,
		name: "media share links",
		// Voir ADR-0037 et le package sharelinks.
		stmts: []string{
			// Le droit de créer un lien public. Donné d'office à ceux qui
			// avaient déjà tous les droits, pour qu'un administrateur le reste
			// (models.Permissions.IsAdmin compare à l'ensemble complet).
			`ALTER TABLE users ADD COLUMN perm_share_media BOOLEAN NOT NULL DEFAULT 0;`,
			`UPDATE users SET perm_share_media = 1
			WHERE is_owner = 1
			   OR (perm_manage_settings = 1 AND perm_manage_library = 1
			       AND perm_manage_users = 1 AND perm_delete_media = 1
			       AND perm_invite_users = 1 AND perm_request_media = 1);`,
			// Le code du lien n'est gardé qu'en empreinte, comme les jetons de
			// session (ADR-0032) : une copie de la base n'ouvre aucun lien.
			// viewer_digest est l'empreinte du navigateur qui a réservé un lien
			// à usage unique ; consumed_at, le moment où il a été vu. Les dates
			// sont des secondes Unix : écrites et relues par le seul package
			// sharelinks, sans passer par les formats texte de SQLite.
			`CREATE TABLE IF NOT EXISTS media_shares (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				code_digest TEXT NOT NULL UNIQUE,
				media_id INTEGER NOT NULL,
				created_by INTEGER NOT NULL,
				password_hash TEXT NOT NULL DEFAULT '',
				single_use BOOLEAN NOT NULL DEFAULT 0,
				expires_at INTEGER,
				viewer_digest TEXT NOT NULL DEFAULT '',
				consumed_at INTEGER,
				views INTEGER NOT NULL DEFAULT 0,
				created_at INTEGER NOT NULL,
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE,
				FOREIGN KEY (created_by) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_media_shares_created_by ON media_shares(created_by);`,
			`CREATE INDEX IF NOT EXISTS idx_media_shares_media_id ON media_shares(media_id);`,
		},
	},
	{
		id:   15,
		name: "totp second factor",
		// Voir ADR-0041 et le package otp. Un secret vide veut dire « pas de
		// code configuré ». totp_last_step est la dernière période acceptée,
		// pour qu'un code ne serve qu'une fois ; totp_recovery, les empreintes
		// des codes de secours restants, séparées par des virgules.
		stmts: []string{
			`ALTER TABLE users ADD COLUMN totp_secret TEXT NOT NULL DEFAULT '';`,
			`ALTER TABLE users ADD COLUMN totp_last_step INTEGER NOT NULL DEFAULT 0;`,
			`ALTER TABLE users ADD COLUMN totp_recovery TEXT NOT NULL DEFAULT '';`,
		},
	},
	{
		id:   16,
		name: "account playback preferences",
		// Voir ADR-0043. Une ligne par compte, créée à la première écriture :
		// son absence veut dire « ce compte n'a encore rien choisi », et c'est
		// ce qui laisse le premier appareil y déposer ses réglages locaux.
		// Une colonne par réglage plutôt qu'un blob JSON : le serveur valide
		// ce qu'il range.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS user_playback_preferences (
				user_id INTEGER PRIMARY KEY,
				auto_skip_intro BOOLEAN NOT NULL DEFAULT 0,
				default_audio_lang TEXT NOT NULL DEFAULT '',
				updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   17,
		name: "show track preferences",
		// Voir ADR-0044. Une ligne par compte et par série, créée au premier
		// choix : son absence veut dire « rien de choisi pour cette série ».
		// subtitle_mode vaut '' (pas de choix), 'off' ou 'on'.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS user_show_track_preferences (
				user_id INTEGER NOT NULL,
				show_id INTEGER NOT NULL,
				audio_lang TEXT NOT NULL DEFAULT '',
				subtitle_mode TEXT NOT NULL DEFAULT '',
				subtitle_lang TEXT NOT NULL DEFAULT '',
				subtitle_key TEXT NOT NULL DEFAULT '',
				subtitle_forced BOOLEAN NOT NULL DEFAULT 0,
				subtitle_image BOOLEAN NOT NULL DEFAULT 0,
				updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (user_id, show_id),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (show_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   18,
		name: "still watching preferences",
		// Voir ADR-0045. Les DEFAULT sont ceux de
		// models.DefaultPlaybackPreferences : un compte déjà enregistré avant
		// cette migration lit les mêmes valeurs qu'un compte neuf. Les bornes
		// de la plage sont en minutes depuis minuit, -1 pour toute la journée.
		stmts: []string{
			`ALTER TABLE user_playback_preferences ADD COLUMN still_watching_enabled BOOLEAN NOT NULL DEFAULT 0;`,
			`ALTER TABLE user_playback_preferences ADD COLUMN still_watching_episodes INTEGER NOT NULL DEFAULT 3;`,
			`ALTER TABLE user_playback_preferences ADD COLUMN still_watching_from INTEGER NOT NULL DEFAULT -1;`,
			`ALTER TABLE user_playback_preferences ADD COLUMN still_watching_until INTEGER NOT NULL DEFAULT -1;`,
		},
	},
	{
		id:   19,
		name: "drop per-account player layouts",
		// Le lecteur n'a plus qu'un seul chrome, le même pour tous les comptes :
		// les dispositions enregistrées par compte ne sont plus lues par
		// personne. Une base neuve ne crée plus la table ; celle-ci la retire
		// des bases qui l'ont déjà.
		stmts: []string{
			`DROP INDEX IF EXISTS idx_user_player_layouts_user_id;`,
			`DROP TABLE IF EXISTS user_player_layouts;`,
		},
	},
	{
		id:   20,
		name: "media translations",
		// Voir ADR-0049. medias garde le titre et le synopsis dans la langue
		// des métadonnées du serveur ; cette table porte les mêmes textes dans
		// les autres langues de l'interface. source_tmdb_id est l'identité TMDB
		// dont la ligne a été tirée (celle de la série pour un épisode) : une
		// fiche ré-identifiée rend sa traduction caduque sans rien effacer.
		// Un texte vide veut dire « TMDB n'en a pas », pas « à refaire ».
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS media_translations (
				media_id INTEGER NOT NULL,
				language TEXT NOT NULL,
				source_tmdb_id INTEGER NOT NULL DEFAULT 0,
				title TEXT NOT NULL DEFAULT '',
				overview TEXT NOT NULL DEFAULT '',
				fetched_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (media_id, language),
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   21,
		name: "audio languages per media and awaited language",
		// Voir ADR-0057. tracks_json dit quelles langues un fichier porte, pas
		// depuis quand : media_audio_langs garde une ligne par média et par
		// langue, datée du jour où le serveur l'a vue pour la première fois.
		// C'est ce qui permet d'annoncer la VF d'un épisode présent depuis des
		// semaines en VO. `und` tient la place d'un fichier sans langue
		// déclarée, pour qu'il ne soit pas relu à chaque démarrage.
		// await_audio_lang vaut '' tant que le compte n'attend aucune langue
		// pour cette série.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS media_audio_langs (
				media_id INTEGER NOT NULL,
				lang TEXT NOT NULL,
				position INTEGER NOT NULL DEFAULT 0,
				first_seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (media_id, lang),
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
			`ALTER TABLE user_show_track_preferences ADD COLUMN await_audio_lang TEXT NOT NULL DEFAULT '';`,
		},
	},
	{
		id:   22,
		name: "libraries",
		// Voir ADR-0058. Une ligne par bibliothèque : un nom libre, un dossier
		// et la façon de le lire. Les médias n'y sont pas rattachés par une
		// clé : c'est leur chemin qui dit à quelle bibliothèque ils sont.
		// path est unique — un dossier, une bibliothèque.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS libraries (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				name TEXT NOT NULL,
				kind TEXT NOT NULL CHECK(kind IN ('movies', 'shows', 'other')),
				path TEXT NOT NULL UNIQUE,
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
			);`,
		},
		run: seedLibrariesFromLegacyDirs,
	},
	{
		id:   23,
		name: "auto skip recap preference",
		// Voir ADR-0043. Le saut automatique du récap, réglé à part de celui de
		// l'intro. Éteint par défaut, comme lui.
		stmts: []string{
			`ALTER TABLE user_playback_preferences ADD COLUMN auto_skip_recap BOOLEAN NOT NULL DEFAULT 0;`,
		},
	},
	{
		id:   24,
		name: "share link viewer progress",
		// Voir ADR-0066. Où en est chaque spectateur d'un lien de partage, sous
		// le prénom qu'il a donné : une ligne par lien, prénom et média. Les
		// clés étrangères la vident avec le lien (supprimé, ou son créateur)
		// et avec l'épisode ; le ménage de StartShareProgressReaper la vide
		// quand le lien expire. updated_at est en millisecondes Unix : deux
		// épisodes enchaînés dans la même seconde doivent garder leur ordre.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS media_share_progress (
				share_id INTEGER NOT NULL,
				viewer_key TEXT NOT NULL,
				viewer_name TEXT NOT NULL,
				media_id INTEGER NOT NULL,
				position_seconds INTEGER NOT NULL DEFAULT 0,
				finished BOOLEAN NOT NULL DEFAULT 0,
				updated_at INTEGER NOT NULL,
				PRIMARY KEY (share_id, viewer_key, media_id),
				FOREIGN KEY (share_id) REFERENCES media_shares(id) ON DELETE CASCADE,
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_media_share_progress_media_id ON media_share_progress(media_id);`,
		},
	},
	{
		id:   25,
		name: "active picture area",
		// Voir ADR-0067. Les bandes noires incrustées dans le fichier, mesurées
		// une fois par ffmpeg : active_area est la zone utile en JSON
		// (fractions du cadre), NULL quand le cadre entier est l'image. La
		// marque dit qu'on a regardé, pour ne pas redécoder à chaque passage ;
		// les deux sont effacées quand le fichier change.
		stmts: []string{
			`ALTER TABLE medias ADD COLUMN active_area TEXT;`,
			`ALTER TABLE medias ADD COLUMN active_area_checked_at TIMESTAMP;`,
		},
	},
	{
		id:   26,
		name: "chosen poster",
		// Voir ADR-0068. L'affiche choisie à la main parmi celles de TMDB ou
		// de Fanart.tv : tant que la marque est posée, l'enrichissement
		// automatique ne la remplace plus. Une ré-identification vers une
		// autre fiche TMDB la lève.
		stmts: []string{
			`ALTER TABLE medias ADD COLUMN poster_locked BOOLEAN NOT NULL DEFAULT 0;`,
		},
	},
	{
		id:   27,
		name: "server announcements",
		// Voir ADR-0069. Le message de l'administrateur à tous les comptes. Seule
		// la ligne la plus récente compte ; AUTOINCREMENT garantit qu'un
		// identifiant n'est jamais réutilisé, si bien qu'un message publié après
		// une suppression dépasse toujours celui qu'un compte a déjà fermé.
		// seen_announcement_id est le dernier message que le compte a fermé.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS announcements (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				title TEXT NOT NULL DEFAULT '',
				message TEXT NOT NULL,
				author_id INTEGER NOT NULL DEFAULT 0,
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
			);`,
			`ALTER TABLE users ADD COLUMN seen_announcement_id INTEGER NOT NULL DEFAULT 0;`,
		},
	},
	{
		id:   28,
		name: "watch lists",
		// Voir ADR-0070. Les listes d'un compte : « à regarder plus tard »,
		// une seule par compte (index unique partiel), et les siennes,
		// partagées ou non. Un élément est un film ou une série : tmdb_id le
		// rattache à la fiche du serveur qui porte le même, même arrivée après
		// l'ajout ; media_id le rattache quand la fiche n'a pas d'identité
		// TMDB. Titre, affiche et date sont l'instantané de l'ajout, pour ce
		// qui n'est pas ou plus sur le serveur. added_at est en millisecondes
		// Unix : deux ajouts dans la même seconde gardent leur ordre.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS watch_lists (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				owner_id INTEGER NOT NULL,
				kind TEXT NOT NULL DEFAULT 'custom' CHECK(kind IN ('watch_later', 'custom')),
				name TEXT NOT NULL,
				description TEXT NOT NULL DEFAULT '',
				is_shared BOOLEAN NOT NULL DEFAULT 0,
				created_at INTEGER NOT NULL,
				updated_at INTEGER NOT NULL,
				FOREIGN KEY (owner_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_watch_lists_owner ON watch_lists(owner_id);`,
			`CREATE UNIQUE INDEX IF NOT EXISTS ux_watch_lists_watch_later ON watch_lists(owner_id) WHERE kind = 'watch_later';`,
			`CREATE INDEX IF NOT EXISTS idx_watch_lists_shared ON watch_lists(is_shared) WHERE is_shared = 1;`,
			`CREATE TABLE IF NOT EXISTS watch_list_items (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				list_id INTEGER NOT NULL,
				media_type TEXT NOT NULL CHECK(media_type IN ('movie', 'show')),
				media_id INTEGER,
				tmdb_id INTEGER NOT NULL DEFAULT 0,
				title TEXT NOT NULL DEFAULT '',
				poster_url TEXT NOT NULL DEFAULT '',
				release_date TEXT NOT NULL DEFAULT '',
				added_at INTEGER NOT NULL,
				FOREIGN KEY (list_id) REFERENCES watch_lists(id) ON DELETE CASCADE,
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE SET NULL
			);`,
			`CREATE INDEX IF NOT EXISTS idx_watch_list_items_list ON watch_list_items(list_id, added_at DESC);`,
			`CREATE INDEX IF NOT EXISTS idx_watch_list_items_media ON watch_list_items(media_id);`,
			`CREATE UNIQUE INDEX IF NOT EXISTS ux_watch_list_items_tmdb ON watch_list_items(list_id, media_type, tmdb_id) WHERE tmdb_id > 0;`,
			`CREATE UNIQUE INDEX IF NOT EXISTS ux_watch_list_items_media ON watch_list_items(list_id, media_id) WHERE tmdb_id = 0 AND media_id IS NOT NULL;`,
		},
	},
	{
		id:   29,
		name: "user avatars",
		// Voir ADR-0078. L'image de profil d'un compte : vide (l'initiale),
		// « preset:<clé> » pour un avatar de la galerie de l'app, ou
		// « photo:<version> » quand une photo a été envoyée. La photo elle-même
		// vit dans sa propre table, pour que lire un compte ne charge jamais
		// ses octets ; la version change à chaque envoi et sert à périmer les
		// caches des apps.
		stmts: []string{
			`ALTER TABLE users ADD COLUMN avatar TEXT NOT NULL DEFAULT '';`,
			`CREATE TABLE IF NOT EXISTS user_avatar_photos (
				user_id INTEGER PRIMARY KEY,
				content_type TEXT NOT NULL,
				image BLOB NOT NULL,
				updated_at INTEGER NOT NULL,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   30,
		name: "watch list members",
		// Voir ADR-0127. Les comptes à qui le propriétaire d'une liste a donné
		// le droit d'y ajouter et d'y retirer des titres. Une ligne par couple
		// (liste, compte) ; supprimer la liste ou le compte efface la ligne.
		// L'index sur user_id sert à retrouver les listes d'un compte.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS watch_list_members (
				list_id INTEGER NOT NULL,
				user_id INTEGER NOT NULL,
				added_at INTEGER NOT NULL,
				PRIMARY KEY (list_id, user_id),
				FOREIGN KEY (list_id) REFERENCES watch_lists(id) ON DELETE CASCADE,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_watch_list_members_user ON watch_list_members(user_id);`,
		},
	},
	{
		id:   31,
		name: "watch list member roles",
		// Voir ADR-0129. Un invité peut ajouter des titres (« editor ») ou
		// seulement voir la liste (« viewer »). Les invitations d'avant
		// étaient toutes des droits d'écriture : elles restent « editor ».
		stmts: []string{
			`ALTER TABLE watch_list_members ADD COLUMN role TEXT NOT NULL DEFAULT 'editor';`,
		},
	},
	{
		id:   32,
		name: "setup completed for existing servers",
		// Voir ADR-0164. L'assistant du premier lancement ne s'adresse qu'à un
		// serveur neuf. Un serveur qui a déjà une bibliothèque (déclarée par
		// l'app, ou reprise de MOVIES_DIR / SERIES_DIR par la migration 22) est
		// déjà installé : l'assistant ne doit jamais se proposer à lui.
		stmts: []string{
			`INSERT OR IGNORE INTO app_settings (key, value)
				SELECT 'setup_completed', 'true' WHERE EXISTS (SELECT 1 FROM libraries);`,
		},
	},
	{
		id:   33,
		name: "media genres",
		// Voir l'ADR 2026-11-26-tsuky-statistiques-personnelles. Les genres TMDB
		// d'un film ou d'une série, pour « Mes genres » dans les statistiques.
		// On garde l'identifiant TMDB, qui ne dépend pas de la langue : l'app
		// le traduit. genres_checked_at dit que la fiche a été lue, même sans
		// genre, pour que la tâche de fond ne la redemande pas à chaque passe.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS media_genres (
				media_id INTEGER NOT NULL,
				genre_id INTEGER NOT NULL,
				PRIMARY KEY (media_id, genre_id),
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE
			);`,
			`ALTER TABLE medias ADD COLUMN genres_checked_at TIMESTAMP;`,
		},
	},
	{
		id:   34,
		name: "retro views",
		// Voir l'ADR 2026-11-26-tsuky-retro-annuel. Qui a ouvert son Rétro
		// de l'année : l'accueil retire alors la diapo et l'anneau, sur tous
		// les appareils du compte. Une ligne par compte et par an.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS retro_views (
				user_id INTEGER NOT NULL,
				year INTEGER NOT NULL,
				seen_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (user_id, year),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   35,
		name: "calendar follows",
		// Voir l'ADR 2026-11-27-tsuky-calendrier-sorties-serveur. Les choix
		// explicites d'un compte sur une série du calendrier « À venir » :
		// followed = 1 la suit à la main, followed = 0 la retire même si on la
		// regarde ou l'a demandée. Clé TMDB : une série demandée n'est pas
		// encore dans la bibliothèque.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS calendar_follows (
				user_id INTEGER NOT NULL,
				tmdb_id INTEGER NOT NULL,
				followed BOOLEAN NOT NULL,
				updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (user_id, tmdb_id),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   36,
		name: "progress carryover",
		// Voir l'ADR 2026-11-30-tsuky-progression-survit-au-remplacement-de-fichier.
		// La progression d'un fichier disparu, mise de côté sous l'identité du
		// média (série + numéro, ou film TMDB) jusqu'à ce que le fichier qui le
		// remplace soit indexé. Pas de clé vers medias : la ligne n'existe plus.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS progress_carryover (
				identity TEXT NOT NULL,
				user_id INTEGER NOT NULL,
				current_position_seconds INTEGER NOT NULL DEFAULT 0,
				is_finished BOOLEAN NOT NULL DEFAULT 0,
				updated_at TIMESTAMP,
				removed_at INTEGER NOT NULL,
				PRIMARY KEY (identity, user_id),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   37,
		name: "account profile",
		// Voir l'ADR 2026-12-02-tsuky-mon-compte-et-son-profil. created_at :
		// le jour où le compte est né, posé par un déclencheur pour que chaque
		// façon de créer un compte (inscription, demande d'accès approuvée…)
		// le date sans y penser — SQLite refuse CURRENT_TIMESTAMP en défaut
		// d'un ADD COLUMN. profile_pin : l'empreinte bcrypt du code du
		// profil, vide quand le profil n'en a pas.
		stmts: []string{
			`ALTER TABLE users ADD COLUMN created_at TIMESTAMP;`,
			`ALTER TABLE users ADD COLUMN profile_pin TEXT NOT NULL DEFAULT '';`,
			`CREATE TRIGGER IF NOT EXISTS users_created_at AFTER INSERT ON users
				FOR EACH ROW WHEN NEW.created_at IS NULL
				BEGIN
					UPDATE users SET created_at = CURRENT_TIMESTAMP WHERE id = NEW.id;
				END;`,
		},
		run: backfillAccountCreation,
	},
	{
		id:   38,
		name: "watch list sections",
		// Voir l'ADR 2026-12-06-fytroz-les-listes-se-rangent-par-categories.
		// Une liste se découpe en catégories nommées (« Phase 1 », « Phase 2 »),
		// rangées par position. section_id range un titre dans l'une d'elles,
		// NULL hors catégorie : supprimer la catégorie y renvoie ses titres.
		// position est l'ordre choisi à la main, dans la catégorie ; les titres
		// déjà là reprennent l'ordre de leur ajout (id croît avec lui).
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS watch_list_sections (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				list_id INTEGER NOT NULL,
				name TEXT NOT NULL,
				position INTEGER NOT NULL DEFAULT 0,
				created_at INTEGER NOT NULL,
				FOREIGN KEY (list_id) REFERENCES watch_lists(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_watch_list_sections_list ON watch_list_sections(list_id, position);`,
			`ALTER TABLE watch_list_items ADD COLUMN section_id INTEGER REFERENCES watch_list_sections(id) ON DELETE SET NULL;`,
			`ALTER TABLE watch_list_items ADD COLUMN position INTEGER NOT NULL DEFAULT 0;`,
			`UPDATE watch_list_items SET position = id WHERE position = 0;`,
			`CREATE INDEX IF NOT EXISTS idx_watch_list_items_section ON watch_list_items(section_id);`,
		},
	},
	{
		id:   39,
		name: "list assistant usage",
		// Voir l'ADR 2026-12-07-fytroz-un-assistant-compose-une-liste. Les
		// demandes à l'assistant de liste, par compte et par jour : la clé du
		// fournisseur est celle du serveur, la limite par personne empêche un
		// seul compte d'en vider le quota. day est la date locale
		// (« 2026-12-07 ») ; les jours passés sont effacés à la première
		// demande du jour.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS list_assistant_usage (
				user_id INTEGER NOT NULL,
				day TEXT NOT NULL,
				requests INTEGER NOT NULL DEFAULT 0,
				PRIMARY KEY (user_id, day),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		// 40 et non 39 : la branche fytroz a déjà pris 39 (assistant de
		// liste). Les migrations se jouent par id manquant, l'ordre de fusion
		// n'y change rien.
		id:   40,
		name: "show episode orders",
		// Voir l'ADR 2026-12-07-tsuky-ordre-des-episodes-d-une-serie. Le
		// groupe d'épisodes TMDB que suit une série (« Seasons » : Blue Box en
		// deux saisons comme Netflix), par identifiant TMDB de la série. Sans
		// ligne, la série suit l'ordre de diffusion de TMDB. source dit qui
		// l'a choisi : « manager » quand le gestionnaire qui nomme les
		// fichiers (sorraa) l'annonce.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS show_episode_orders (
				tmdb_id INTEGER PRIMARY KEY,
				group_id TEXT NOT NULL,
				source TEXT NOT NULL,
				updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
			);`,
		},
	},
	{
		// 41 et non 40 : la branche tsuky a pris 40 (ordre des épisodes) pendant
		// que celle-ci s'écrivait.
		id:   41,
		name: "watch list seasons",
		// Voir l'ADR 2026-12-07-fytroz-une-saison-se-range-dans-une-liste. Un
		// élément peut être une saison d'une série : season_number vaut son
		// numéro, 0 pour le titre entier. La série et chacune de ses saisons
		// sont des éléments distincts, donc les deux index uniques comptent
		// désormais la saison.
		stmts: []string{
			`ALTER TABLE watch_list_items ADD COLUMN season_number INTEGER NOT NULL DEFAULT 0;`,
			`DROP INDEX IF EXISTS ux_watch_list_items_tmdb;`,
			`CREATE UNIQUE INDEX IF NOT EXISTS ux_watch_list_items_tmdb ON watch_list_items(list_id, media_type, tmdb_id, season_number) WHERE tmdb_id > 0;`,
			`DROP INDEX IF EXISTS ux_watch_list_items_media;`,
			`CREATE UNIQUE INDEX IF NOT EXISTS ux_watch_list_items_media ON watch_list_items(list_id, media_id, season_number) WHERE tmdb_id = 0 AND media_id IS NOT NULL;`,
		},
	},
	{
		id:   42,
		name: "list assistant services",
		// Voir l'ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services.
		// L'assistant ne règle plus un service mais un classement : chaque
		// service garde sa clé et son modèle (list_assistant_services, en
		// JSON). Le service, la clé et le modèle d'avant y passent, puis
		// s'effacent. Les demandes que chaque service a reçues, par jour, sont
		// comptées à part de celles de chaque compte.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS list_assistant_provider_usage (
				provider TEXT NOT NULL,
				day TEXT NOT NULL,
				requests INTEGER NOT NULL DEFAULT 0,
				PRIMARY KEY (provider, day)
			);`,
		},
		run: migrateListAssistantServices,
	},
	{
		id:   43,
		name: "list assistant model totals",
		// Voir l'ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services.
		// Les réponses de chaque modèle depuis toujours, que l'administrateur
		// lit à côté de chaque service. model est vide pour un service sans
		// choix de modèle (Pollinations).
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS list_assistant_model_usage (
				provider TEXT NOT NULL,
				model TEXT NOT NULL,
				answers INTEGER NOT NULL DEFAULT 0,
				PRIMARY KEY (provider, model)
			);`,
		},
	},
	{
		id:   44,
		name: "media genres by genre",
		// Voir l'ADR 2026-12-15-tsuky-filtre-animation. Les listes de films
		// et de séries cherchent les titres d'un genre (Animation) à chaque
		// chargement ; la clé primaire commence par media_id et n'y sert pas.
		stmts: []string{
			`CREATE INDEX IF NOT EXISTS idx_media_genres_genre ON media_genres(genre_id, media_id);`,
		},
	},
	{
		id:   45,
		name: "child profiles",
		// Voir l'ADR 2026-12-18-fytroz-profil-enfant. child_max_age est l'âge
		// d'un profil enfant, 0 pour un compte ordinaire. title_ages garde
		// l'âge conseillé d'un titre par identité TMDB et non par fiche : une
		// fiche corrigée ne traîne pas l'âge de l'ancien titre. min_age est
		// NULL quand TMDB n'a aucune classification, et le titre reste alors
		// caché aux enfants. manual_age est le choix d'un administrateur, qui
		// l'emporte ; NULL tant qu'il n'a rien choisi.
		stmts: []string{
			`ALTER TABLE users ADD COLUMN child_max_age INTEGER NOT NULL DEFAULT 0;`,
			`CREATE TABLE IF NOT EXISTS title_ages (
				media_type TEXT NOT NULL CHECK(media_type IN ('movie', 'show')),
				tmdb_id INTEGER NOT NULL,
				min_age INTEGER,
				checked_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (media_type, tmdb_id)
			);`,
			`ALTER TABLE medias ADD COLUMN manual_age INTEGER;`,
		},
	},
	{
		id:   46,
		name: "child guardians and added titles",
		// Voir l'ADR 2026-12-18-fytroz-parent-d-un-profil-enfant. Un titre
		// ajouté se retient par son identité TMDB, comme title_ages ; media_id
		// ne sert qu'à un titre que TMDB ne connaît pas (tmdb_id vaut alors 0),
		// et part avec sa fiche.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS child_guardians (
				child_id INTEGER NOT NULL,
				guardian_id INTEGER NOT NULL,
				PRIMARY KEY (child_id, guardian_id),
				FOREIGN KEY (child_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (guardian_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_child_guardians_guardian ON child_guardians(guardian_id);`,
			`CREATE TABLE IF NOT EXISTS child_titles (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				child_id INTEGER NOT NULL,
				media_type TEXT NOT NULL CHECK(media_type IN ('movie', 'show')),
				tmdb_id INTEGER NOT NULL DEFAULT 0,
				media_id INTEGER,
				added_by INTEGER,
				added_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				FOREIGN KEY (child_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE,
				FOREIGN KEY (added_by) REFERENCES users(id) ON DELETE SET NULL
			);`,
			`CREATE UNIQUE INDEX IF NOT EXISTS idx_child_titles_tmdb ON child_titles(child_id, media_type, tmdb_id) WHERE tmdb_id > 0;`,
			`CREATE UNIQUE INDEX IF NOT EXISTS idx_child_titles_media ON child_titles(media_id, child_id) WHERE media_id IS NOT NULL;`,
		},
	},
	{
		id:   47,
		name: "child page: hidden titles, selection only, screen time",
		// Voir l'ADR 2026-12-18-fytroz-la-page-de-l-enfant. Un titre caché est
		// une ligne de child_titles avec hidden = 1 : un titre est ajouté ou
		// caché, jamais les deux, et les index uniques le garantissent déjà.
		// rules est le JSON de parental.ScreenRules, lu et écrit d'un bloc ;
		// free_until, en secondes Unix, la fin du temps accordé en plus.
		stmts: []string{
			`ALTER TABLE child_titles ADD COLUMN hidden INTEGER NOT NULL DEFAULT 0;`,
			`ALTER TABLE users ADD COLUMN child_selection_only INTEGER NOT NULL DEFAULT 0;`,
			`CREATE TABLE IF NOT EXISTS child_screen_time (
				child_id INTEGER PRIMARY KEY,
				rules TEXT NOT NULL DEFAULT '{}',
				free_until INTEGER NOT NULL DEFAULT 0,
				FOREIGN KEY (child_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   48,
		name: "push subscriptions",
		// Voir l'ADR 2026-12-24-tsuky-notifications-web-push-et-relais-iphone.
		// Un abonnement est celui d'une session : fermer la session l'emporte.
		// kinds : les sortes de notification voulues, séparées par des virgules.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS push_subscriptions (
				session_token TEXT PRIMARY KEY,
				user_id INTEGER NOT NULL,
				endpoint TEXT NOT NULL UNIQUE,
				p256dh TEXT NOT NULL,
				auth TEXT NOT NULL,
				language TEXT NOT NULL DEFAULT 'fr',
				kinds TEXT NOT NULL DEFAULT '',
				updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				FOREIGN KEY (session_token) REFERENCES sessions(token) ON DELETE CASCADE,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_push_subscriptions_user ON push_subscriptions(user_id);`,
		},
	},
	{
		id:   49,
		name: "tonight ideas",
		// Voir l'ADR 2026-12-25-fytroz-une-idee-pour-ce-soir. Les films proposés à
		// un compte, un jour donné. passed : il en a demandé une autre.
		// announced : la notification du soir est partie. L'index unique
		// garantit une seule idée en cours par jour.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS tonight_ideas (
				user_id INTEGER NOT NULL,
				day TEXT NOT NULL,
				media_id INTEGER NOT NULL,
				because_id INTEGER,
				passed INTEGER NOT NULL DEFAULT 0,
				announced INTEGER NOT NULL DEFAULT 0,
				PRIMARY KEY (user_id, day, media_id),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (media_id) REFERENCES medias(id) ON DELETE CASCADE,
				FOREIGN KEY (because_id) REFERENCES medias(id) ON DELETE SET NULL
			);`,
			`CREATE UNIQUE INDEX IF NOT EXISTS idx_tonight_ideas_open ON tonight_ideas(user_id, day) WHERE passed = 0;`,
			`CREATE INDEX IF NOT EXISTS idx_tonight_ideas_media ON tonight_ideas(media_id);`,
			`CREATE INDEX IF NOT EXISTS idx_tonight_ideas_because ON tonight_ideas(because_id);`,
		},
	},
	{
		id:   50,
		name: "notification groups and inbox",
		// Voir l'ADR 2026-12-25-fytroz-notifications-par-groupes. Un compte sans
		// ligne dans notification_members est dans le groupe par défaut.
		// push_subscriptions.follows_account : 0 pour une app d'avant, qui choisit
		// ses sortes elle-même. notification_inbox.rev croît à chaque écriture :
		// c'est le curseur de la cloche.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS notification_groups (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				name TEXT NOT NULL DEFAULT '',
				level INTEGER NOT NULL DEFAULT 2,
				overrides TEXT NOT NULL DEFAULT '{}',
				can_adjust INTEGER NOT NULL DEFAULT 1,
				is_default INTEGER NOT NULL DEFAULT 0
			);`,
			`INSERT INTO notification_groups (is_default) SELECT 1 WHERE NOT EXISTS (SELECT 1 FROM notification_groups);`,
			`CREATE TABLE IF NOT EXISTS notification_members (
				user_id INTEGER PRIMARY KEY,
				group_id INTEGER NOT NULL,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE,
				FOREIGN KEY (group_id) REFERENCES notification_groups(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_notification_members_group ON notification_members(group_id);`,
			`CREATE TABLE IF NOT EXISTS notification_settings (
				user_id INTEGER PRIMARY KEY,
				level INTEGER,
				overrides TEXT NOT NULL DEFAULT '{}',
				quiet_on INTEGER NOT NULL DEFAULT 0,
				quiet_from TEXT NOT NULL DEFAULT '23:00',
				quiet_to TEXT NOT NULL DEFAULT '08:00',
				not_during_film INTEGER NOT NULL DEFAULT 1,
				group_by_title INTEGER NOT NULL DEFAULT 1,
				utc_offset INTEGER,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE TABLE IF NOT EXISTS notification_inbox (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				user_id INTEGER NOT NULL,
				thread TEXT NOT NULL,
				kind TEXT NOT NULL,
				notice TEXT NOT NULL,
				rev INTEGER NOT NULL,
				shown INTEGER NOT NULL DEFAULT 1,
				alert INTEGER NOT NULL DEFAULT 0,
				held INTEGER NOT NULL DEFAULT 0,
				read INTEGER NOT NULL DEFAULT 0,
				updated_at INTEGER NOT NULL,
				UNIQUE (user_id, thread),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_notification_inbox_rev ON notification_inbox(rev);`,
			`CREATE INDEX IF NOT EXISTS idx_notification_inbox_held ON notification_inbox(user_id) WHERE held = 1;`,
			`CREATE TABLE IF NOT EXISTS notification_state (
				key TEXT PRIMARY KEY,
				value INTEGER NOT NULL
			);`,
			`ALTER TABLE push_subscriptions ADD COLUMN follows_account INTEGER NOT NULL DEFAULT 0;`,
			`ALTER TABLE push_subscriptions ADD COLUMN paused INTEGER NOT NULL DEFAULT 0;`,
			`CREATE TABLE IF NOT EXISTS push_live_activities (
				endpoint TEXT PRIMARY KEY,
				session_token TEXT NOT NULL,
				user_id INTEGER NOT NULL,
				thread TEXT NOT NULL,
				created_at INTEGER NOT NULL,
				FOREIGN KEY (session_token) REFERENCES sessions(token) ON DELETE CASCADE,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_push_live_activities_session ON push_live_activities(session_token);`,
			`CREATE INDEX IF NOT EXISTS idx_push_live_activities_user ON push_live_activities(user_id, thread);`,
		},
	},
	{
		id:   51,
		name: "tonight ideas by taste",
		// Trois idées par soir au lieu d'une : slot est la place de chacune à
		// l'écran, et l'index n'en laisse plus qu'une en cours par place.
		// title_traits : ce que TMDB dit d'un titre au-delà de ses genres (équipe,
		// rôles, sujets, note), par identité TMDB comme title_ages.
		stmts: []string{
			`ALTER TABLE tonight_ideas ADD COLUMN slot INTEGER NOT NULL DEFAULT 0;`,
			`DROP INDEX IF EXISTS idx_tonight_ideas_open;`,
			`CREATE UNIQUE INDEX IF NOT EXISTS idx_tonight_ideas_slot ON tonight_ideas(user_id, day, slot) WHERE passed = 0;`,
			`CREATE TABLE IF NOT EXISTS title_traits (
				media_type TEXT NOT NULL CHECK(media_type IN ('movie', 'show')),
				tmdb_id INTEGER NOT NULL,
				traits TEXT NOT NULL DEFAULT '{}',
				rating REAL NOT NULL DEFAULT 0,
				votes INTEGER NOT NULL DEFAULT 0,
				checked_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (media_type, tmdb_id)
			);`,
		},
	},
	{
		id:   52,
		name: "notification groups choose kinds",
		// Un groupe dit, sorte par sorte, ce que ses comptes reçoivent (ADR
		// 2026-12-26-fytroz-un-groupe-ses-notifications-ses-comptes). Le niveau et
		// les exceptions de la 1.3.15 deviennent ces réponses : une sorte était
		// reçue si elle arrivait sur le téléphone ou l'ordinateur. level, overrides
		// et can_adjust ne sont plus lus, ici ni dans notification_settings.
		stmts: []string{
			`ALTER TABLE notification_groups ADD COLUMN kinds TEXT NOT NULL DEFAULT '{}';`,
			`WITH catalog(kind, level) AS (VALUES
					('request_sent', 3), ('request_approved', 2), ('request_declined', 1), ('request_waiting', 3),
					('request_not_found', 3), ('request_found', 3), ('request_progress', 2), ('request_stalled', 2),
					('request_failed', 1), ('request_importing', 3), ('request_partial', 2), ('request_ready', 1),
					('new_episode', 1), ('list_arrival', 1), ('list_changed', 2), ('weekly_additions', 2),
					('tonight_idea', 3), ('party_invite', 1), ('share_opened', 3), ('retro_ready', 2),
					('new_login', 1), ('password_changed', 1), ('recovery_codes', 2), ('rights_changed', 2),
					('server_message', 1), ('child_time_up', 2), ('child_week', 3), ('new_request', 1),
					('requests_waiting', 2), ('access_request', 1), ('disk_low', 1), ('service_down', 1),
					('service_up', 2), ('login_attempts', 1), ('files_to_check', 2), ('day_summary', 3)
				)
				UPDATE notification_groups SET kinds = (
					SELECT json_group_object(kind, json(CASE WHEN COALESCE(
						json_extract(overrides, '$.' || kind || '.phone') OR json_extract(overrides, '$.' || kind || '.desktop'),
						catalog.level <= notification_groups.level) THEN 'true' ELSE 'false' END))
					FROM catalog);`,
		},
	},
	{
		id:   53,
		name: "notification groups name the server",
		stmts: []string{
			`ALTER TABLE notification_groups ADD COLUMN name_server INTEGER NOT NULL DEFAULT 0;`,
		},
	},
	{
		id:   54,
		name: "password resets",
		// Voir l'ADR 2026-12-26-fytroz-un-administrateur-relance-un-mot-de-passe.
		// Un compte n'a qu'une autorisation à la fois ; seule son empreinte est
		// gardée, et elle s'efface en servant. expires_at est en secondes Unix.
		// push_signed_out : les téléphones déconnectés que l'on sait encore
		// joindre, pour ce seul message. password_reset : l'app sait le montrer.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS password_resets (
				user_id INTEGER PRIMARY KEY,
				token_hash TEXT NOT NULL UNIQUE,
				expires_at INTEGER NOT NULL,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE TABLE IF NOT EXISTS push_signed_out (
				p256dh TEXT PRIMARY KEY,
				user_id INTEGER NOT NULL,
				endpoint TEXT NOT NULL,
				auth TEXT NOT NULL,
				language TEXT NOT NULL,
				device_name TEXT NOT NULL,
				client TEXT NOT NULL,
				signed_out_at INTEGER NOT NULL,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_push_signed_out_user ON push_signed_out(user_id);`,
			`ALTER TABLE push_subscriptions ADD COLUMN password_reset INTEGER NOT NULL DEFAULT 0;`,
		},
	},
	{
		id:   55,
		name: "tonight idea now and then",
		// background : le téléphone montre un autre compte. L'idée du soir ne part
		// plus chaque soir : notification_state garde quand la prochaine le peut.
		// Qui vient d'en recevoir une n'en a pas une autre dès la mise à jour.
		// tonight_ideas.announced n'est plus lu.
		stmts: []string{
			`ALTER TABLE push_subscriptions ADD COLUMN background INTEGER NOT NULL DEFAULT 0;`,
			`INSERT OR IGNORE INTO notification_state (key, value)
				SELECT 'tonight:' || user_id, CAST(strftime('%s', MAX(day), '+4 days') AS INTEGER)
				FROM tonight_ideas WHERE announced = 1 GROUP BY user_id;`,
		},
	},
	{
		id:   56,
		name: "tonight ideas can be turned off",
		// Voir l'ADR 2026-12-28-fytroz-couper-les-idees-du-soir. Vide : le compte
		// a ses idées ; 'self' : il les a coupées ; 'admin' : un administrateur.
		stmts: []string{
			`ALTER TABLE users ADD COLUMN tonight_off TEXT NOT NULL DEFAULT '';`,
		},
	},
	{
		id:   57,
		name: "collection extras",
		// Ce que l'assistant a ajouté autour d'une saga, gardé pour tout le
		// serveur (ADR 2026-12-30-fytroz-la-saga-dans-la-recherche). extras : les
		// catégories en JSON ; language : la langue de l'app et celle des titres.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS collection_extras (
				collection_id INTEGER NOT NULL,
				language TEXT NOT NULL,
				extras TEXT NOT NULL,
				created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
				PRIMARY KEY (collection_id, language)
			);`,
		},
	},
	{
		id:   58,
		name: "live activities start without the app",
		// Voir l'ADR 2026-12-29-tsuky-lancer-le-direct-iphone-sans-ouvrir-l-app.
		// push_live_starts : les cartes déjà lancées, une par téléphone et par
		// demande. code_hash est NULL quand l'app l'a lancée elle-même.
		stmts: []string{
			`ALTER TABLE push_subscriptions ADD COLUMN live_start TEXT NOT NULL DEFAULT '';`,
			`CREATE TABLE IF NOT EXISTS push_live_starts (
				session_token TEXT NOT NULL,
				user_id INTEGER NOT NULL,
				thread TEXT NOT NULL,
				code_hash TEXT UNIQUE,
				started_at INTEGER NOT NULL,
				PRIMARY KEY (session_token, thread),
				FOREIGN KEY (session_token) REFERENCES sessions(token) ON DELETE CASCADE,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_push_live_starts_user ON push_live_starts(user_id, thread);`,
		},
	},
	{
		id:   59,
		name: "one live card for every download",
		// Voir l'ADR 2026-12-30-fytroz-une-seule-carte-en-direct-pour-toutes-les-demandes.
		// push_live_items : ce que montre la carte d'un compte, le temps qu'elle
		// dure. En base, pour qu'un redémarrage ne la laisse pas allumée.
		stmts: []string{
			`ALTER TABLE push_subscriptions ADD COLUMN live_downloads INTEGER NOT NULL DEFAULT 0;`,
			`CREATE TABLE IF NOT EXISTS push_live_items (
				user_id INTEGER NOT NULL,
				thread TEXT NOT NULL,
				progress INTEGER NOT NULL,
				step TEXT NOT NULL,
				eta INTEGER,
				cards TEXT NOT NULL,
				done_at INTEGER,
				created_at INTEGER NOT NULL,
				updated_at INTEGER NOT NULL,
				PRIMARY KEY (user_id, thread),
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
		},
	},
	{
		id:   60,
		name: "phones that follow every percent",
		// Voir l'ADR 2026-12-30-tsuky-telechargement-suivi-en-direct-sur-android.
		// 0 pour une app d'avant : elle garde les paliers de 5 %.
		stmts: []string{
			`ALTER TABLE push_subscriptions ADD COLUMN live_progress INTEGER NOT NULL DEFAULT 0;`,
		},
	},
	{
		id:   61,
		name: "one subscription per phone",
		// Un iPhone reconnecté gardait l'inscription de son ancienne session, et
		// recevait la notification en plus de la carte. La dernière vaut.
		stmts: []string{
			`DELETE FROM push_subscriptions WHERE EXISTS (
				SELECT 1 FROM push_subscriptions AS newer
				WHERE newer.user_id = push_subscriptions.user_id AND newer.p256dh = push_subscriptions.p256dh
				  AND (newer.updated_at, newer.rowid) > (push_subscriptions.updated_at, push_subscriptions.rowid));`,
		},
	},
	{
		id:   62,
		name: "accounts that share a phone",
		// Voir l'ADR 2026-12-31-fytroz-un-telephone-une-annonce. Vide pour une app
		// d'avant : chacun de ses comptes continue d'annoncer.
		stmts: []string{
			`ALTER TABLE push_subscriptions ADD COLUMN phone TEXT NOT NULL DEFAULT '';`,
			`CREATE INDEX IF NOT EXISTS idx_push_subscriptions_phone ON push_subscriptions(phone) WHERE phone <> '';`,
		},
	},
	{
		id:   63,
		name: "how each play went",
		// Voir l'ADR 2027-01-02-fytroz-l-historique-en-fiche-et-liste. Sur la
		// ligne d'historique et non lu dans playback_logs : seuls les cinquante
		// derniers journaux sont gardés, et une lecture en échec redevenait
		// ordinaire une fois le sien effacé. NULL : rien n'a été mesuré.
		stmts: []string{
			`ALTER TABLE playback_history ADD COLUMN has_error INTEGER NOT NULL DEFAULT 0;`,
			`ALTER TABLE playback_history ADD COLUMN buffering_events INTEGER;`,
			`UPDATE playback_history SET
				has_error = (SELECT l.has_error FROM playback_logs l WHERE l.history_id = playback_history.id),
				buffering_events = (
					SELECT CASE WHEN json_valid(l.stats) AND COALESCE(json_extract(l.stats, '$.sample_count'), 0) > 0
						THEN COALESCE(json_extract(l.stats, '$.buffering_events'), 0) END
					FROM playback_logs l WHERE l.history_id = playback_history.id)
			WHERE id IN (SELECT history_id FROM playback_logs);`,
			`CREATE INDEX IF NOT EXISTS idx_playback_history_show ON playback_history(show_id);`,
			`CREATE INDEX IF NOT EXISTS idx_playback_history_media ON playback_history(media_id);`,
		},
	},
	{
		id:   64,
		name: "who had the app open, and when",
		// Voir l'ADR 2027-01-02-fytroz-qui-est-connecte-en-ce-moment. Pas de clé
		// étrangère vers sessions : le journal survit à la déconnexion. Pas
		// d'adresse : is_local suffit une fois la visite finie.
		stmts: []string{
			`CREATE TABLE IF NOT EXISTS app_visits (
				id INTEGER PRIMARY KEY AUTOINCREMENT,
				user_id INTEGER NOT NULL,
				session_digest TEXT NOT NULL,
				device_name TEXT NOT NULL DEFAULT '',
				client TEXT NOT NULL DEFAULT '',
				is_local INTEGER NOT NULL DEFAULT 0,
				new_session INTEGER NOT NULL DEFAULT 0,
				started_at INTEGER NOT NULL,
				last_seen_at INTEGER NOT NULL,
				FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
			);`,
			`CREATE INDEX IF NOT EXISTS idx_app_visits_session ON app_visits(session_digest, last_seen_at);`,
			`CREATE INDEX IF NOT EXISTS idx_app_visits_user ON app_visits(user_id, id);`,
			`CREATE INDEX IF NOT EXISTS idx_app_visits_seen ON app_visits(last_seen_at);`,
		},
	},
}

// backfillAccountCreation date les comptes nés avant created_at par leur
// première trace : l'invitation utilisée, la première lecture, la plus vieille
// session encore ouverte. Au jour près — on n'affiche que le mois. Un compte
// sans aucune trace reste sans date, et l'app n'en dit rien plutôt que
// d'inventer.
func backfillAccountCreation(tx *sql.Tx) error {
	_, err := tx.Exec(`
		UPDATE users SET created_at = (
			SELECT MIN(day) || ' 00:00:00' FROM (
				SELECT substr(CAST(used_at AS TEXT), 1, 10) AS day
				  FROM invitations WHERE used_by_user_id = users.id AND used_at IS NOT NULL
				UNION ALL
				SELECT substr(CAST(started_at AS TEXT), 1, 10)
				  FROM playback_history WHERE user_id = users.id
				UNION ALL
				SELECT substr(CAST(created_at AS TEXT), 1, 10)
				  FROM sessions WHERE user_id = users.id AND created_at IS NOT NULL
			)
		)
		WHERE created_at IS NULL`)
	if err != nil {
		return fmt.Errorf("backfill created_at: %w", err)
	}
	return nil
}

// applyMigrations brings the database up to the latest schema version.
func applyMigrations(db *sql.DB) error {
	if _, err := db.Exec(`
		CREATE TABLE IF NOT EXISTS schema_migrations (
			id INTEGER PRIMARY KEY,
			name TEXT NOT NULL,
			applied_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
		);`); err != nil {
		return fmt.Errorf("failed to create schema_migrations: %w", err)
	}

	applied, err := appliedMigrations(db)
	if err != nil {
		return err
	}

	if err := backupIfMigrating(db, applied); err != nil {
		return err
	}

	ran := 0
	for _, m := range migrations {
		if applied[m.id] {
			continue
		}
		if err := runMigration(db, m); err != nil {
			return err
		}
		log.Printf("Database: applied migration %04d %s", m.id, m.name)
		ran++
	}

	if ran == 0 {
		log.Printf("Database: schema up to date (%d migration(s) applied previously).", len(applied))
	}
	return nil
}

// backupIfMigrating copie la base quand une migration va la modifier et
// qu'elle contient déjà quelque chose. Une copie qui échoue arrête le
// démarrage : migrer sans filet est précisément ce qu'elle évite. Un disque
// trop plein pour la copie se contourne avec DB_SKIP_MIGRATION_BACKUP=true.
func backupIfMigrating(db *sql.DB, applied map[int]bool) error {
	next := 0
	for _, m := range migrations {
		if !applied[m.id] {
			next = m.id
			break
		}
	}
	if next == 0 {
		return nil
	}

	// Une base neuve n'a que la table que applyMigrations vient de créer.
	var tables int
	if err := db.QueryRow(`
		SELECT COUNT(*) FROM sqlite_master
		WHERE type = 'table' AND name != 'schema_migrations' AND name NOT LIKE 'sqlite_%'`).Scan(&tables); err != nil {
		return fmt.Errorf("failed to inspect the database before migrating: %w", err)
	}
	if tables == 0 {
		return nil
	}

	if skip, _ := strconv.ParseBool(strings.TrimSpace(os.Getenv("DB_SKIP_MIGRATION_BACKUP"))); skip {
		log.Printf("Database: DB_SKIP_MIGRATION_BACKUP is set — migrating from %04d without a backup.", next)
		return nil
	}
	dbPath, err := mainDatabaseFile(db)
	if err != nil {
		return fmt.Errorf("failed to locate the database file before migrating: %w", err)
	}
	target, err := backupBeforeMigrating(db, dbPath, next)
	if err != nil {
		return fmt.Errorf("%w (set DB_SKIP_MIGRATION_BACKUP=true to migrate without a copy)", err)
	}
	if target != "" {
		log.Printf("Database: backup written to %s before migrating.", target)
	}
	return nil
}

func appliedMigrations(db *sql.DB) (map[int]bool, error) {
	rows, err := db.Query(`SELECT id FROM schema_migrations`)
	if err != nil {
		return nil, fmt.Errorf("failed to read schema_migrations: %w", err)
	}
	defer rows.Close()

	applied := map[int]bool{}
	for rows.Next() {
		var id int
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		applied[id] = true
	}
	return applied, rows.Err()
}

// runMigration applies one migration atomically: either every statement lands
// and the version is recorded, or the database is left exactly as it was.
func runMigration(db *sql.DB, m migration) error {
	tx, err := db.Begin()
	if err != nil {
		return fmt.Errorf("migration %04d: begin: %w", m.id, err)
	}
	defer tx.Rollback() //nolint:errcheck // no-op once committed

	for _, stmt := range m.stmts {
		if _, err := tx.Exec(stmt); err != nil {
			if isAlreadyAppliedColumn(stmt, err) {
				continue
			}
			return fmt.Errorf("migration %04d (%s), statement [%s]: %w",
				m.id, m.name, firstLine(stmt), err)
		}
	}
	if m.run != nil {
		if err := m.run(tx); err != nil {
			return fmt.Errorf("migration %04d (%s): %w", m.id, m.name, err)
		}
	}

	if _, err := tx.Exec(
		`INSERT INTO schema_migrations (id, name) VALUES (?, ?)`, m.id, m.name,
	); err != nil {
		return fmt.Errorf("migration %04d: record: %w", m.id, err)
	}
	return tx.Commit()
}

// isAlreadyAppliedColumn reports whether the error is SQLite refusing an
// ADD COLUMN that is already there.
//
// This is the one error worth tolerating, and only on this one statement shape:
// a column that already exists means the migration's effect is present, which
// is exactly what it wanted. The old code applied the same string match to
// every statement, so an unrelated failure that happened to mention a duplicate
// column passed silently.
func isAlreadyAppliedColumn(stmt string, err error) bool {
	upper := strings.ToUpper(stmt)
	if !strings.HasPrefix(strings.TrimSpace(upper), "ALTER TABLE") ||
		!strings.Contains(upper, "ADD COLUMN") {
		return false
	}
	return strings.Contains(err.Error(), "duplicate column name")
}

func firstLine(stmt string) string {
	if i := strings.IndexByte(stmt, '\n'); i >= 0 {
		return strings.TrimSpace(stmt[:i]) + " …"
	}
	return strings.TrimSpace(stmt)
}
