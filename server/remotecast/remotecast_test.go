package remotecast

import (
	"context"
	"testing"
	"time"
)

type clock struct{ t time.Time }

func (c *clock) now() time.Time { return c.t }

var device = Session{1}

// register fait attendre l'appareil une fois, sans rien à lire.
func register(s *Store) {
	s.wait(context.Background(), device, 7, 0, time.Millisecond)
}

func TestACommandOnlyReachesADeviceThatIsWaiting(t *testing.T) {
	c := &clock{t: time.Unix(1000, 0)}
	s := newStore(c.now)
	if _, err := s.Send(device, 7, Command{Action: ActionPause}); err != ErrOffline {
		t.Fatalf("send to an unknown device: got %v, want ErrOffline", err)
	}
	register(s)
	if _, err := s.Send(device, 8, Command{Action: ActionPause}); err != ErrOffline {
		t.Fatalf("send from another account: got %v, want ErrOffline", err)
	}
	if _, err := s.Send(device, 7, Command{Action: ActionPause}); err != nil {
		t.Fatalf("send: %v", err)
	}
	c.t = c.t.Add(staleAfter + time.Second)
	if _, err := s.Send(device, 7, Command{Action: ActionPause}); err != ErrOffline {
		t.Fatalf("send to a silent device: got %v, want ErrOffline", err)
	}
}

func TestAWaitingDeviceIsWokenByACommand(t *testing.T) {
	s := New()
	register(s)
	got := make(chan []Command)
	go func() { got <- s.wait(context.Background(), device, 7, 0, 5*time.Second) }()
	// L'envoi peut précéder l'attente : elle la lit alors aussitôt.
	seq, err := s.Send(device, 7, Command{Action: ActionPlay, MediaID: 42})
	if err != nil {
		t.Fatalf("send: %v", err)
	}
	select {
	case cmds := <-got:
		if len(cmds) != 1 || cmds[0].Seq != seq || cmds[0].MediaID != 42 {
			t.Fatalf("commands = %+v", cmds)
		}
	case <-time.After(2 * time.Second):
		t.Fatal("the wait never returned")
	}
}

func TestAReadCommandIsNotDeliveredAgain(t *testing.T) {
	s := New()
	register(s)
	seq, err := s.Send(device, 7, Command{Action: ActionPause})
	if err != nil {
		t.Fatalf("send: %v", err)
	}
	if cmds := s.wait(context.Background(), device, 7, seq, time.Millisecond); len(cmds) != 0 {
		t.Fatalf("replayed: %+v", cmds)
	}
}

func TestANewTitleReplacesPendingCommands(t *testing.T) {
	s := New()
	register(s)
	for _, action := range []string{ActionSeek, ActionPause, ActionPlay} {
		if _, err := s.Send(device, 7, Command{Action: action}); err != nil {
			t.Fatalf("send %s: %v", action, err)
		}
	}
	cmds := s.wait(context.Background(), device, 7, 0, time.Millisecond)
	if len(cmds) != 1 || cmds[0].Action != ActionPlay {
		t.Fatalf("commands = %+v", cmds)
	}
}

func TestAnExpiredCommandIsDropped(t *testing.T) {
	c := &clock{t: time.Unix(1000, 0)}
	s := newStore(c.now)
	register(s)
	if _, err := s.Send(device, 7, Command{Action: ActionPlay}); err != nil {
		t.Fatalf("send: %v", err)
	}
	c.t = c.t.Add(commandLifetime + time.Second)
	if cmds := s.wait(context.Background(), device, 7, 0, time.Millisecond); len(cmds) != 0 {
		t.Fatalf("expired command delivered: %+v", cmds)
	}
}

func TestAnAbandonedWaitTakesTheDeviceOffTheList(t *testing.T) {
	s := New()
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	s.wait(ctx, device, 7, 0, time.Second)
	if s.Reachable(device, 7) {
		t.Fatal("a device that gave up its wait is still reachable")
	}
}
