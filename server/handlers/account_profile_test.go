package handlers

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"project-player/server/models"
)

func renameForTest(t *testing.T, userID int, name string) (int, models.User) {
	t.Helper()
	body, _ := json.Marshal(RenameRequest{Username: name})
	rec := httptest.NewRecorder()
	RenameMe(rec, httptest.NewRequest(http.MethodPut, "/api/me/username",
		strings.NewReader(string(body))), nil, userID)
	var user models.User
	if rec.Code == http.StatusOK {
		if err := json.NewDecoder(rec.Body).Decode(&user); err != nil {
			t.Fatalf("decode user: %v", err)
		}
	}
	return rec.Code, user
}

func pinRequestForTest(t *testing.T, verify bool, userID int, pin string) *httptest.ResponseRecorder {
	t.Helper()
	body, _ := json.Marshal(ProfilePinRequest{Pin: pin})
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodPut, "/api/me/profile-pin", strings.NewReader(string(body)))
	if verify {
		VerifyProfilePin(rec, req, nil, userID)
	} else {
		SetProfilePin(rec, req, nil, userID)
	}
	return rec
}

func TestANewAccountKnowsTheDayItWasCreated(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", false, models.Permissions{})

	user, err := LoadUser(lea)
	if err != nil {
		t.Fatalf("load user: %v", err)
	}
	if user.CreatedAt == nil {
		t.Fatal("created_at is empty: the trigger should date every new account")
	}
	if age := time.Since(*user.CreatedAt); age < -time.Minute || age > time.Hour {
		t.Errorf("created_at = %v, want about now", user.CreatedAt)
	}
}

func TestRenamingKeepsTheAccountAndItsSessions(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", false, models.Permissions{})

	code, user := renameForTest(t, lea, "  Léa  ")
	if code != http.StatusOK {
		t.Fatalf("rename: status %d", code)
	}
	if user.ID != lea || user.Username != "Léa" {
		t.Errorf("renamed user = %+v, want id %d named Léa", user, lea)
	}
	id, _, err := findLoginAccount("Léa")
	if err != nil || id != lea {
		t.Errorf("login under the new name finds %d (%v), want %d", id, err, lea)
	}
}

func TestRenamingRefusesAnotherAccountsNameWhateverTheCase(t *testing.T) {
	setupAuthDB(t)
	createTestUser(t, "mathis", true, models.AllPermissions())
	lea := createTestUser(t, "lea", false, models.Permissions{})

	if code, _ := renameForTest(t, lea, "MATHIS"); code != http.StatusConflict {
		t.Errorf("taking another account's name: status %d, want 409", code)
	}
	if code, _ := renameForTest(t, lea, "LEA"); code != http.StatusOK {
		t.Errorf("changing the case of one's own name: status %d, want 200", code)
	}
}

func TestRenamingRejectsAnEmptyOrOverlongName(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", false, models.Permissions{})

	for _, name := range []string{"", "   ", strings.Repeat("a", 33), "lea\nbis"} {
		if code, _ := renameForTest(t, lea, name); code != http.StatusBadRequest {
			t.Errorf("rename to %q: status %d, want 400", name, code)
		}
	}
}

func TestAProfileCodeLocksTheProfileUntilTheRightCode(t *testing.T) {
	setupAuthDB(t)
	saved := profilePinLimiter
	t.Cleanup(func() { profilePinLimiter = saved })
	profilePinLimiter = newRateLimiter(100, time.Second)
	lea := createTestUser(t, "lea", false, models.Permissions{})

	if rec := pinRequestForTest(t, true, lea, ""); rec.Code != http.StatusNoContent {
		t.Fatalf("a profile without a code: status %d, want 204", rec.Code)
	}
	rec := pinRequestForTest(t, false, lea, "4821")
	if rec.Code != http.StatusOK {
		t.Fatalf("set code: status %d", rec.Code)
	}
	var user models.User
	if err := json.NewDecoder(rec.Body).Decode(&user); err != nil {
		t.Fatalf("decode: %v", err)
	}
	if !user.ProfileLocked {
		t.Error("profile_locked = false after setting a code")
	}
	if rec := pinRequestForTest(t, true, lea, "0000"); rec.Code != http.StatusForbidden {
		t.Errorf("wrong code: status %d, want 403", rec.Code)
	}
	if rec := pinRequestForTest(t, true, lea, "4821"); rec.Code != http.StatusNoContent {
		t.Errorf("right code: status %d, want 204", rec.Code)
	}
	if rec := pinRequestForTest(t, false, lea, ""); rec.Code != http.StatusOK {
		t.Fatalf("clear code: status %d", rec.Code)
	}
	if user, _ := LoadUser(lea); user.ProfileLocked {
		t.Error("profile_locked = true after clearing the code")
	}
}

func TestAProfileCodeIsFourDigits(t *testing.T) {
	setupAuthDB(t)
	lea := createTestUser(t, "lea", false, models.Permissions{})
	for _, pin := range []string{"123", "12345", "abcd"} {
		if rec := pinRequestForTest(t, false, lea, pin); rec.Code != http.StatusBadRequest {
			t.Errorf("code %q: status %d, want 400", pin, rec.Code)
		}
	}
}

func TestGuessingAProfileCodeIsCutShort(t *testing.T) {
	setupAuthDB(t)
	saved := profilePinLimiter
	t.Cleanup(func() { profilePinLimiter = saved })
	profilePinLimiter = newRateLimiter(3, time.Hour)
	lea := createTestUser(t, "lea", false, models.Permissions{})
	pinRequestForTest(t, false, lea, "4821")

	for i := 0; i < 3; i++ {
		pinRequestForTest(t, true, lea, "0000")
	}
	if rec := pinRequestForTest(t, true, lea, "4821"); rec.Code != http.StatusTooManyRequests {
		t.Errorf("after 3 wrong codes, even the right one: status %d, want 429", rec.Code)
	}
}
