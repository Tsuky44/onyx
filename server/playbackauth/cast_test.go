package playbackauth

import (
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestCastTicketStaysAliveWhileTheReceiverFetches(t *testing.T) {
	s := NewStore()
	now := time.Date(2026, 12, 8, 20, 0, 0, 0, time.UTC)
	s.now = func() time.Time { return now }
	token, ticket, err := s.IssueCast(1, 42)
	if err != nil {
		t.Fatal(err)
	}
	if got := ticket.ExpiresAt.Sub(now); got != CastIdle {
		t.Fatalf("cast ticket lifetime = %v, want %v", got, CastIdle)
	}
	// Une heure de segments, un toutes les vingt minutes au plus : personne
	// ne renouvelle, le ticket tient.
	for i := 0; i < 3; i++ {
		now = now.Add(20 * time.Minute)
		if _, ok := s.Validate(token, 42); !ok {
			t.Fatalf("cast ticket dropped after %d fetches", i)
		}
	}
	if !s.Holds(1, 42) {
		t.Fatal("a casting account must hold its media, for the duration it reports")
	}
	if _, ok := s.Validate(token, 43); ok {
		t.Fatal("cast ticket crossed media boundary")
	}
}

func TestCastTicketFallsAfterIdleAndNeverOutlivesItsLimit(t *testing.T) {
	s := NewStore()
	start := time.Date(2026, 12, 8, 20, 0, 0, 0, time.UTC)
	now := start
	s.now = func() time.Time { return now }
	idle, _, _ := s.IssueCast(1, 42)
	now = now.Add(CastIdle)
	if _, ok := s.Validate(idle, 42); ok {
		t.Fatal("cast ticket survived a silent receiver")
	}

	now = start
	busy, _, _ := s.IssueCast(1, 42)
	for now.Before(start.Add(CastLimit - 10*time.Minute)) {
		now = now.Add(10 * time.Minute)
		if _, ok := s.Validate(busy, 42); !ok {
			t.Fatalf("cast ticket dropped at %v", now.Sub(start))
		}
	}
	renewed, err := s.Renew(busy, 1)
	if err != nil {
		t.Fatal(err)
	}
	if renewed.ExpiresAt.After(start.Add(CastLimit)) {
		t.Fatalf("renewal pushed the cast ticket past its limit: %v", renewed.ExpiresAt.Sub(start))
	}
	now = start.Add(CastLimit)
	if _, ok := s.Validate(busy, 42); ok {
		t.Fatal("cast ticket outlived CastLimit")
	}
}

func TestCastTicketRevocationStopsTheReceiver(t *testing.T) {
	s := NewStore()
	token, _, _ := s.IssueCast(1, 42)
	r := httptest.NewRequest("GET", "/stream?ticket="+token, nil)
	rec := httptest.NewRecorder()
	w, ok := Protect(rec, r, s, 42)
	if !ok {
		t.Fatal("cast ticket refused")
	}
	if _, err := w.Write([]byte("a")); err != nil {
		t.Fatal(err)
	}
	s.Revoke(token, 1)
	if _, err := w.Write([]byte("b")); err == nil {
		t.Fatal("revoked cast ticket kept streaming")
	}
	if !strings.HasPrefix(rec.Body.String(), "a") {
		t.Fatal("first chunk lost")
	}
}

func TestLongCastResponseExtendsItsOwnTicket(t *testing.T) {
	s := NewStore()
	now := time.Date(2026, 12, 8, 20, 0, 0, 0, time.UTC)
	s.now = func() time.Time { return now }
	token, _, _ := s.IssueCast(1, 42)
	r := httptest.NewRequest("GET", "/stream?ticket="+token, nil)
	w, ok := Protect(httptest.NewRecorder(), r, s, 42)
	if !ok {
		t.Fatal("cast ticket refused")
	}
	// Une seule réponse Direct Play pendant une heure : ses écritures
	// reviennent au store chaque minute et repoussent l'échéance.
	for elapsed := time.Duration(0); elapsed < time.Hour; elapsed += 30 * time.Second {
		now = now.Add(30 * time.Second)
		if _, err := w.Write([]byte("x")); err != nil {
			t.Fatalf("long cast response cut after %v", elapsed)
		}
	}
}

func TestCastTicketNeedsAnAccount(t *testing.T) {
	if _, _, err := NewStore().IssueCast(0, 42); err == nil {
		t.Fatal("anonymous cast ticket issued")
	}
}
