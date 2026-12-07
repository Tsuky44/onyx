package watchlists

import (
	"errors"
	"testing"

	"project-player/server/models"
)

// Qui administre les comptes du serveur gère les listes qu'il voit (ADR
// 2026-12-07-fytroz-un-administrateur-gere-les-listes-qu-il-voit).

// promote donne à un compte le droit qui garde les listes des autres.
func promote(t *testing.T, s *Store, userID int, column string) {
	t.Helper()
	if _, err := s.db.Exec(`UPDATE users SET `+column+` = 1 WHERE id = ?`, userID); err != nil {
		t.Fatal(err)
	}
}

func TestAnAdministratorManagesTheSharedListsOfOthers(t *testing.T) {
	for _, column := range []string{"perm_manage_users", "is_owner"} {
		t.Run(column, func(t *testing.T) {
			s := newTeamStore(t)
			promote(t, s, 2, column)
			list := mustCreate(t, s, 1, "Marvel", true)

			lists, err := s.Lists(2, nil)
			if err != nil {
				t.Fatal(err)
			}
			if len(lists.Shared) != 1 || !lists.Shared[0].CanManage || !lists.Shared[0].CanEdit ||
				lists.Shared[0].IsMine || lists.Shared[0].IsMember {
				t.Fatalf("la liste d'alice vue par l'administrateur = %+v", lists.Shared)
			}

			renamed, err := s.Update(2, list.ID, ListParams{Name: "MCU", IsShared: true})
			if err != nil || renamed.Name != "MCU" || renamed.Owner.ID != 1 {
				t.Fatalf("Update par l'administrateur = %+v, %v", renamed, err)
			}
			item, err := s.AddServerMedia(2, list.ID, 10)
			if err != nil {
				t.Fatalf("AddServerMedia par l'administrateur: %v", err)
			}
			if err := s.RemoveItem(2, list.ID, item.ID); err != nil {
				t.Fatalf("RemoveItem par l'administrateur: %v", err)
			}
			if _, err := s.CreateSection(2, list.ID, "Phase 1"); err != nil {
				t.Fatalf("CreateSection par l'administrateur: %v", err)
			}
			members, err := s.AddMember(2, list.ID, 3, models.WatchListRoleEditor)
			if err != nil || len(members) != 1 || members[0].ID != 3 {
				t.Fatalf("AddMember par l'administrateur = %+v, %v", members, err)
			}
			if err := s.RemoveMember(2, list.ID, 3); err != nil {
				t.Fatalf("RemoveMember par l'administrateur: %v", err)
			}
			if err := s.Delete(2, list.ID); err != nil {
				t.Fatalf("Delete par l'administrateur: %v", err)
			}
			if _, err := s.Get(1, list.ID); !errors.Is(err, ErrNotFound) {
				t.Fatalf("la liste supprimée répond encore: %v", err)
			}
		})
	}
}

func TestAPrivateListDoesNotExistForAnAdministrator(t *testing.T) {
	s := newTeamStore(t)
	promote(t, s, 2, "perm_manage_users")
	list := mustCreate(t, s, 1, "Secrète", false)

	lists, err := s.Lists(2, nil)
	if err != nil || len(lists.Shared) != 0 {
		t.Fatalf("Lists de l'administrateur = %+v, %v", lists.Shared, err)
	}
	if _, err := s.Get(2, list.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Get = %v, attendu ErrNotFound", err)
	}
	if _, err := s.Update(2, list.ID, ListParams{Name: "Vue", IsShared: true}); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Update = %v, attendu ErrNotFound", err)
	}
	if _, err := s.AddServerMedia(2, list.ID, 10); !errors.Is(err, ErrNotFound) {
		t.Fatalf("AddServerMedia = %v, attendu ErrNotFound", err)
	}
	if err := s.Delete(2, list.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Delete = %v, attendu ErrNotFound", err)
	}

	// Invité à la voir, il la voit : il la gère alors comme les autres.
	mustInviteAs(t, s, 1, list.ID, 2, models.WatchListRoleViewer)
	got, err := s.Get(2, list.ID)
	if err != nil || !got.CanManage || !got.CanEdit {
		t.Fatalf("Get de l'administrateur invité = %+v, %v", got.WatchList, err)
	}
}

func TestAnAdministratorWhoHidesAListLosesIt(t *testing.T) {
	s := newTeamStore(t)
	promote(t, s, 2, "perm_manage_users")
	list := mustCreate(t, s, 1, "Marvel", true)

	hidden, err := s.Update(2, list.ID, ListParams{Name: "Marvel", IsShared: false})
	if err != nil || hidden.IsShared || hidden.CanManage || hidden.CanEdit {
		t.Fatalf("Update = %+v, %v : la liste rendue privée ne se gère plus", hidden, err)
	}
	if _, err := s.Get(2, list.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("Get = %v, attendu ErrNotFound", err)
	}
	if got, err := s.Get(1, list.ID); err != nil || got.IsShared {
		t.Fatalf("la liste d'alice = %+v, %v", got.WatchList, err)
	}
}

func TestAnAdministratorKeepsTheOwnersPlace(t *testing.T) {
	s := newTeamStore(t)
	promote(t, s, 2, "perm_manage_users")
	list := mustCreate(t, s, 1, "Marvel", true)

	// Le propriétaire n'est pas l'invité de sa propre liste.
	if _, err := s.AddMember(2, list.ID, 1, models.WatchListRoleEditor); !errors.Is(err, ErrInvalid) {
		t.Fatalf("inviter le propriétaire = %v, attendu ErrInvalid", err)
	}
	// « À regarder plus tard » d'un autre ne se supprime pas davantage.
	later := watchLaterOf(t, s, 1)
	if _, err := s.Update(1, later.ID, ListParams{IsShared: true}); err != nil {
		t.Fatal(err)
	}
	if err := s.Delete(2, later.ID); !errors.Is(err, ErrFixed) {
		t.Fatalf("Delete = %v, attendu ErrFixed", err)
	}
	// Un compte sans le droit reste lecteur.
	if _, err := s.Update(3, list.ID, ListParams{Name: "À moi"}); !errors.Is(err, ErrNotOwner) {
		t.Fatalf("Update par un compte ordinaire = %v, attendu ErrNotOwner", err)
	}
	lists, err := s.Lists(3, nil)
	if err != nil || len(lists.Shared) == 0 || lists.Shared[0].CanManage || lists.Shared[0].CanEdit {
		t.Fatalf("Lists d'un compte ordinaire = %+v, %v", lists.Shared, err)
	}
}
