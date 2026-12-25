package notify

import (
	"encoding/json"
	"strings"
	"testing"
	"time"
)

func TestEverySortHasAnExampleInEveryLanguage(t *testing.T) {
	now := time.Date(2026, 12, 25, 20, 41, 0, 0, time.UTC)
	for _, entry := range Catalog() {
		sample, ok := Sample(entry.Kind, now)
		if !ok || sample.Kind != entry.Kind {
			t.Fatalf("%s : exemple de sorte %q", entry.Kind, sample.Kind)
		}
		for _, lang := range []string{"fr", "en"} {
			view := sample.ViewIn(lang, time.UTC)
			if view.Title == "" || view.Body == "" || strings.Contains(view.Title+view.Body, "{") {
				t.Errorf("%s en %s : %q / %q", entry.Kind, lang, view.Title, view.Body)
			}
		}
		raw, err := json.Marshal(sample.Message("fr", time.UTC))
		if err != nil || len(raw) > maxPushBytes {
			t.Errorf("%s : %d octets, %v", entry.Kind, len(raw), err)
		}
	}
}

func TestARequestKeepsTheHourOfEachStep(t *testing.T) {
	start := time.Date(2026, 12, 25, 18, 0, 0, 0, time.UTC)
	film := Title{Name: "Film", MediaType: "movie", TMDBID: 1}
	n := Request(RequestSent, film, RequestDetail{}, nil, start)
	// Acceptée n'a pas été vue passer : son heure reste vide.
	n = Request(RequestFound, film, RequestDetail{}, n.Steps, start.Add(time.Hour))
	n = Request(RequestReady, film, RequestDetail{}, n.Steps, start.Add(125*time.Minute))
	var hours []string
	view := n.ViewIn("fr", time.UTC)
	for _, step := range view.Steps {
		hours = append(hours, step.At)
	}
	if got := strings.Join(hours, "|"); got != "18:00||19:00||20:05" {
		t.Errorf("heures : %s", got)
	}
	if len(view.Facts) != 1 || view.Facts[0].Value != "2 h 05" {
		t.Errorf("durée : %+v", view.Facts)
	}
}

func TestALongNoticeStillFitsThePhone(t *testing.T) {
	n := Announcement(1, strings.Repeat("é", 100), strings.Repeat("é", 5000))
	raw, err := json.Marshal(n.Message("fr", time.UTC))
	if err != nil || len(raw) > maxPushBytes {
		t.Errorf("%d octets, %v", len(raw), err)
	}
}

func TestThePersonOnlyDepartsFromAGroupThatAllowsIt(t *testing.T) {
	idea, _ := Find(TonightIdea)
	all := All
	settings := Settings{Group: Group{Level: Essential, CanAdjust: true}, Personal: Personal{Level: &all}}
	if !settings.Channels(idea).Phone || !settings.Custom() {
		t.Error("le niveau choisi n'est pas suivi")
	}
	settings.Group.CanAdjust = false
	if settings.Channels(idea).Phone || settings.Custom() {
		t.Error("un groupe fermé laisse passer un réglage personnel")
	}
	settings = Settings{Group: Group{Level: Essential, CanAdjust: true, Overrides: Overrides{TonightIdea: {Phone: true}}}}
	if !settings.Channels(idea).Phone {
		t.Error("l'exception du groupe est perdue")
	}
}

func TestSilenceCrossesMidnightInThePersonsTime(t *testing.T) {
	offset := 120
	p := newPersonal()
	p.QuietOn, p.UTCOffset = true, &offset
	for hour, want := range map[int]bool{20: false, 21: true, 3: true, 5: true, 6: false} {
		if got := p.quietAt(time.Date(2026, 12, 25, hour, 30, 0, 0, time.UTC)); got != want {
			t.Errorf("%d h 30 UTC : %v", hour, got)
		}
	}
}
