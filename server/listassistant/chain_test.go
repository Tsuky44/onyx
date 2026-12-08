package listassistant

import (
	"context"
	"errors"
	"testing"
	"time"
)

// La chaîne des services (ADR 2026-12-08-fytroz-l-assistant-enchaine-plusieurs-services).

type fakeClock struct{ t time.Time }

func (c *fakeClock) now() time.Time          { return c.t }
func (c *fakeClock) advance(d time.Duration) { c.t = c.t.Add(d) }

func chainOf(t *testing.T, ids ...string) ([]Client, *Health, *fakeClock) {
	t.Helper()
	clock := &fakeClock{t: time.Date(2026, 12, 8, 12, 0, 0, 0, time.UTC)}
	var clients []Client
	for _, id := range ids {
		p, ok := ParseProvider(id)
		if !ok {
			t.Fatalf("fournisseur %q inconnu", id)
		}
		clients = append(clients, Client{Provider: p, Key: "cle-" + id, Model: "m"})
	}
	return clients, NewHealthClock(clock.now), clock
}

// answers fait répondre chaque service par l'erreur de la table (nil : il
// répond) et note qui a été appelé.
func answers(called *[]string, errs map[string]error) func(context.Context, Client) error {
	return func(_ context.Context, c Client) error {
		*called = append(*called, c.Provider.ID)
		return errs[c.Provider.ID]
	}
}

func TestTheChainTakesTheBestThatIsNotResting(t *testing.T) {
	clients, health, clock := chainOf(t, "groq", "gemini", "pollinations")
	chain := Chain{Clients: clients, Health: health}
	errs := map[string]error{"groq": QuotaError{RetryAfter: 10 * time.Minute}}

	var called []string
	used, err := chain.Do(context.Background(), answers(&called, errs))
	if err != nil || used.Provider.ID != "gemini" || len(called) != 2 {
		t.Fatalf("relais = %s, %v, appelés %v", used.Provider.ID, err, called)
	}
	called = nil
	if used, _ = chain.Do(context.Background(), answers(&called, errs)); used.Provider.ID != "gemini" || len(called) != 1 {
		t.Fatalf("Groq au repos rappelé : %v", called)
	}
	clock.advance(10*time.Minute + time.Second)
	delete(errs, "groq")
	called = nil
	if used, _ = chain.Do(context.Background(), answers(&called, errs)); used.Provider.ID != "groq" || len(called) != 1 {
		t.Fatalf("retour au meilleur : %s, %v", used.Provider.ID, called)
	}
}

func TestAQuotaWithoutRetryAfterRestsLongerEachTime(t *testing.T) {
	clients, health, clock := chainOf(t, "groq")
	for i, want := range []time.Duration{time.Minute, 2 * time.Minute, 4 * time.Minute} {
		health.Record(clients[0], ErrQuota)
		rest, resting := health.Resting(clients[0])
		if !resting || rest.Until.Sub(clock.t) != want {
			t.Fatalf("quota n°%d : repos %v, veut %v", i+1, rest.Until.Sub(clock.t), want)
		}
	}
	for i := 0; i < 20; i++ {
		health.Record(clients[0], ErrQuota)
	}
	if rest, _ := health.Resting(clients[0]); rest.Until.Sub(clock.t) != quotaMaxRest {
		t.Fatalf("plafond du repos : %v", rest.Until.Sub(clock.t))
	}
	health.Record(clients[0], nil)
	if _, resting := health.Resting(clients[0]); resting {
		t.Fatal("une réponse ne lève pas le repos")
	}
}

func TestPollinationsIsNotAskedDuringItsSpacing(t *testing.T) {
	clients, health, clock := chainOf(t, "pollinations")
	chain := Chain{Clients: clients, Health: health}
	var called []string
	if _, err := chain.Do(context.Background(), answers(&called, nil)); err != nil {
		t.Fatal(err)
	}
	_, err := chain.Do(context.Background(), answers(&called, nil))
	var quota QuotaError
	if !errors.As(err, &quota) || quota.RetryAfter != 45*time.Second || len(called) != 1 {
		t.Fatalf("pendant l'espacement : %v, appelés %v", err, called)
	}
	clock.advance(46 * time.Second)
	if _, err := chain.Do(context.Background(), answers(&called, nil)); err != nil || len(called) != 2 {
		t.Fatalf("après l'espacement : %v, %v", err, called)
	}
}

func TestABadAnswerTriesTheNextWithoutRest(t *testing.T) {
	clients, health, _ := chainOf(t, "groq", "gemini")
	chain := Chain{Clients: clients, Health: health}
	var called []string
	used, err := chain.Do(context.Background(), answers(&called, map[string]error{"groq": ErrBadAnswer}))
	if err != nil || used.Provider.ID != "gemini" {
		t.Fatalf("mauvaise réponse puis relais : %s, %v", used.Provider.ID, err)
	}
	if _, resting := health.Resting(clients[0]); resting {
		t.Fatal("une mauvaise réponse met le service au repos")
	}
}

func TestACancelledRequestStopsTheChain(t *testing.T) {
	clients, health, _ := chainOf(t, "groq", "gemini")
	ctx, cancel := context.WithCancel(context.Background())
	var called []string
	_, err := Chain{Clients: clients, Health: health}.Do(ctx, func(_ context.Context, c Client) error {
		called = append(called, c.Provider.ID)
		cancel()
		return context.Canceled
	})
	if !errors.Is(err, context.Canceled) || len(called) != 1 {
		t.Fatalf("demande abandonnée : %v, appelés %v", err, called)
	}
	if _, resting := health.Resting(clients[0]); resting {
		t.Fatal("un abandon met le service au repos")
	}
}

func TestANewKeyForgetsTheRestOfTheOldOne(t *testing.T) {
	clients, health, _ := chainOf(t, "groq")
	health.Record(clients[0], ErrInvalidKey)
	if rest, resting := health.Resting(clients[0]); !resting || rest.Reason != RestRefused {
		t.Fatalf("clé refusée = %+v", rest)
	}
	renewed := clients[0]
	renewed.Key = "nouvelle-cle"
	if _, resting := health.Resting(renewed); resting {
		t.Fatal("une nouvelle clé hérite du repos de l'ancienne")
	}
}

func TestTheDefaultOrderNamesEveryProviderOnce(t *testing.T) {
	order := DefaultOrder()
	if len(order) != len(providers) {
		t.Fatalf("classement par défaut %v, %d fournisseurs", order, len(providers))
	}
	seen := map[string]bool{}
	for _, id := range order {
		if _, ok := ParseProvider(id); !ok || seen[id] {
			t.Fatalf("classement par défaut %v", order)
		}
		seen[id] = true
	}
	if order[len(order)-1] != DefaultProvider {
		t.Fatalf("le service sans clé n'est pas le dernier recours : %v", order)
	}
}
