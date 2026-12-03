package remotecast

import (
	"context"
	"testing"
	"time"
)

// listen fait attendre sa boîte à l'appareil jusqu'à la fin du test.
func listen(t *testing.T, s *Store, shown bool) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		s.Wait(ctx, device, 7, 0, shown)
	}()
	t.Cleanup(func() {
		cancel()
		<-done
	})
	for {
		if reachable, isShown := s.Presence(device, 7); reachable && isShown == shown {
			return
		}
		time.Sleep(time.Millisecond)
	}
}

// waitStateAsync attend l'état suivant en arrière-plan.
func waitStateAsync(s *Store, since int64) <-chan Snapshot {
	got := make(chan Snapshot, 1)
	go func() { got <- s.waitState(context.Background(), device, 7, since, 5*time.Second) }()
	return got
}

func receive(t *testing.T, got <-chan Snapshot) Snapshot {
	t.Helper()
	select {
	case snap := <-got:
		return snap
	case <-time.After(2 * time.Second):
		t.Fatal("the remote was never woken")
		return Snapshot{}
	}
}

func TestAPublishedStateWakesTheRemote(t *testing.T) {
	s := New()
	listen(t, s, true)
	first := s.Publish(device, 7, []byte(`{"playback":"idle"}`))
	got := waitStateAsync(s, first)
	time.Sleep(10 * time.Millisecond)
	next := s.Publish(device, 7, []byte(`{"playback":"playing"}`))
	snap := receive(t, got)
	if snap.Version != next || string(snap.Payload) != `{"playback":"playing"}` || !snap.Reachable {
		t.Fatalf("snapshot = %+v", snap)
	}
	if next <= first {
		t.Fatalf("versions went backwards: %d then %d", first, next)
	}
}

func TestTheFirstReadAnswersAtOnce(t *testing.T) {
	s := New()
	listen(t, s, true)
	v := s.Publish(device, 7, []byte(`{}`))
	snap := receive(t, waitStateAsync(s, -1))
	if snap.Version != v || snap.Payload == nil {
		t.Fatalf("snapshot = %+v", snap)
	}
}

func TestAnotherPersonsStateStaysHidden(t *testing.T) {
	s := New()
	listen(t, s, true)
	s.Publish(device, 7, []byte(`{"playback":"playing"}`))
	// Une autre personne prend la télé : ce compte n'y est plus qu'en écoute.
	listen(t, s, false)
	snap := receive(t, waitStateAsync(s, -1))
	if !snap.Reachable || snap.Shown || snap.Payload != nil {
		t.Fatalf("snapshot = %+v, want reachable, not shown, no state", snap)
	}
}

func TestAnotherAccountNeverSeesTheState(t *testing.T) {
	s := New()
	listen(t, s, true)
	s.Publish(device, 7, []byte(`{"playback":"playing"}`))
	snap := s.waitState(context.Background(), device, 8, -1, time.Millisecond)
	if snap.Reachable || snap.Payload != nil {
		t.Fatalf("snapshot for another account = %+v", snap)
	}
}

func TestADeviceThatLeavesWakesTheRemote(t *testing.T) {
	s := New()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan struct{})
	go func() {
		defer close(done)
		s.Wait(ctx, device, 7, 0, true)
	}()
	for !s.Reachable(device, 7) {
		time.Sleep(time.Millisecond)
	}
	v := s.Publish(device, 7, []byte(`{}`))
	got := waitStateAsync(s, v)
	time.Sleep(10 * time.Millisecond)
	cancel() // l'app passe en arrière-plan
	<-done
	if snap := receive(t, got); snap.Reachable {
		t.Fatalf("snapshot = %+v, want the device gone", snap)
	}
}
