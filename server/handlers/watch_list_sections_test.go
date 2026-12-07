package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strconv"
	"strings"
	"testing"

	"project-player/server/models"

	"github.com/julienschmidt/httprouter"
)

func sectionParam(id int) httprouter.Param {
	return httprouter.Param{Key: "section", Value: strconv.Itoa(id)}
}

// Les catégories passent par les routes : on en crée, on y range des titres,
// la liste les rend dans leur ordre, et chaque refus a son code d'état.
func TestWatchListSectionRoutesArrangeAList(t *testing.T) {
	setupAuthDB(t)
	alice := createTestUser(t, "alice", false, models.Permissions{})
	bob := createTestUser(t, "bob", false, models.Permissions{})
	list := createList(t, alice, `{"name":"Marvel","is_shared":true}`)

	var itemIDs []int
	for i, title := range []string{"Iron Man", "Thor"} {
		rec := addToList(t, alice, list.ID, fmt.Sprintf(`{"tmdb_id":%d,"media_type":"movie","title":%q}`, i+1, title))
		var item models.WatchListItem
		if err := json.NewDecoder(rec.Body).Decode(&item); err != nil || item.ID == 0 {
			t.Fatalf("add %s: %d %v", title, rec.Code, err)
		}
		itemIDs = append(itemIDs, item.ID)
	}

	create := func(user int, body string) *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		CreateWatchListSection(rec, httptest.NewRequest(http.MethodPost, "/api/lists/x/sections", strings.NewReader(body)),
			listParams(list.ID), user)
		return rec
	}
	rec := create(alice, `{"name":"Phase 1"}`)
	if rec.Code != http.StatusCreated {
		t.Fatalf("create: %d %s", rec.Code, rec.Body.String())
	}
	var one models.WatchListSection
	if err := json.NewDecoder(rec.Body).Decode(&one); err != nil || one.ID == 0 || one.Name != "Phase 1" {
		t.Fatalf("section = %+v (%v)", one, err)
	}
	var two models.WatchListSection
	if err := json.NewDecoder(create(alice, `{"name":"Phase 2"}`).Body).Decode(&two); err != nil {
		t.Fatal(err)
	}
	if rec := create(alice, `{"name":"phase 1"}`); rec.Code != http.StatusConflict {
		t.Errorf("same name: %d, want 409", rec.Code)
	}
	if rec := create(alice, `{"name":" "}`); rec.Code != http.StatusBadRequest {
		t.Errorf("empty name: %d, want 400", rec.Code)
	}
	if rec := create(bob, `{"name":"Phase 3"}`); rec.Code != http.StatusForbidden {
		t.Errorf("reader of a shared list: %d, want 403", rec.Code)
	}

	arrange := func(body string) *httptest.ResponseRecorder {
		rec := httptest.NewRecorder()
		ArrangeWatchListItems(rec, httptest.NewRequest(http.MethodPut, "/api/lists/x/items", strings.NewReader(body)),
			listParams(list.ID), alice)
		return rec
	}
	if rec := arrange(fmt.Sprintf(`{"section_id":%d,"item_ids":[%d,%d]}`, one.ID, itemIDs[1], itemIDs[0])); rec.Code != http.StatusOK {
		t.Fatalf("arrange: %d %s", rec.Code, rec.Body.String())
	}
	if rec := arrange(`{"section_id":9999,"item_ids":[1]}`); rec.Code != http.StatusNotFound {
		t.Errorf("unknown section: %d, want 404", rec.Code)
	}
	if rec := arrange(fmt.Sprintf(`{"section_id":%d,"item_ids":[9999]}`, one.ID)); rec.Code != http.StatusBadRequest {
		t.Errorf("unknown item: %d, want 400", rec.Code)
	}

	rec = httptest.NewRecorder()
	OrderWatchListSections(rec, httptest.NewRequest(http.MethodPut, "/api/lists/x/sections",
		strings.NewReader(fmt.Sprintf(`{"section_ids":[%d,%d]}`, two.ID, one.ID))), listParams(list.ID), alice)
	if rec.Code != http.StatusOK {
		t.Fatalf("order: %d %s", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	RenameWatchListSection(rec, httptest.NewRequest(http.MethodPut, "/api/lists/x/sections/y",
		strings.NewReader(`{"name":"Saga"}`)), listParams(list.ID, sectionParam(two.ID)), alice)
	if rec.Code != http.StatusOK {
		t.Fatalf("rename: %d %s", rec.Code, rec.Body.String())
	}

	detail := func() models.WatchListDetail {
		rec := httptest.NewRecorder()
		GetWatchList(rec, httptest.NewRequest(http.MethodGet, "/api/lists/x", nil), listParams(list.ID), bob)
		var d models.WatchListDetail
		if err := json.NewDecoder(rec.Body).Decode(&d); err != nil {
			t.Fatalf("detail: %d %v", rec.Code, err)
		}
		return d
	}
	d := detail()
	if len(d.Sections) != 2 || d.Sections[0].Name != "Saga" || d.Sections[1].ID != one.ID {
		t.Fatalf("sections = %+v, want Saga then Phase 1", d.Sections)
	}
	positions := map[int]int{}
	for _, it := range d.Items {
		if it.SectionID != one.ID {
			t.Errorf("%s is in section %d, want %d", it.Title, it.SectionID, one.ID)
		}
		positions[it.ID] = it.Position
	}
	if positions[itemIDs[1]] >= positions[itemIDs[0]] {
		t.Errorf("positions = %v, want Thor before Iron Man", positions)
	}

	rec = httptest.NewRecorder()
	DeleteWatchListSection(rec, httptest.NewRequest(http.MethodDelete, "/api/lists/x/sections/y", nil),
		listParams(list.ID, sectionParam(one.ID)), alice)
	if rec.Code != http.StatusOK {
		t.Fatalf("delete: %d %s", rec.Code, rec.Body.String())
	}
	d = detail()
	if len(d.Sections) != 1 || len(d.Items) != 2 || d.Items[0].SectionID != 0 || d.Items[1].SectionID != 0 {
		t.Fatalf("after delete: sections=%+v items=%+v", d.Sections, d.Items)
	}
}
