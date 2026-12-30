package handlers

import (
	"context"
	"maps"
	"time"

	"project-player/server/config"
	"project-player/server/notify"
	"project-player/server/push"
)

// downloads dit si cette étape se suit sur la carte en direct de l'iPhone.
func downloads(kind notify.Kind) bool {
	return kind == notify.RequestProgress || kind == notify.RequestStalled || kind == notify.RequestImporting
}

// followLive montre l'étape d'une demande sur la carte en direct des iPhone du
// compte, et la lance où il n'y en a pas. À appeler avant notices.Post : il
// retient dans n les téléphones qui viennent de l'apprendre par la carte.
func followLive(ctx context.Context, n *notify.Notice, when outlook, urgent bool, now time.Time) error {
	state, ok := liveState(*n, when.ready)
	if !ok || !config.PushEnabled() {
		return nil
	}
	rings, err := notices.Rings(*n)
	if err != nil {
		return err
	}
	cards, err := notices.LiveCards(*n)
	if err != nil {
		return err
	}
	if when.stage != nil {
		end := when.stage.Unix()
		for language, card := range cards {
			card.StageEnd = &end
			cards[language] = card
		}
	}
	news := push.LiveNews{Thread: n.Thread, State: state, Cards: cards, Rings: rings, Urgent: urgent}
	if n.OnCard, err = pushSender.FollowLive(ctx, n.UserID, news, now); err != nil {
		return err
	}
	if !downloads(n.Kind) || n.Kind == notify.RequestStalled {
		return nil
	}
	fresh, err := notices.StartCards(ctx, *n)
	if err != nil {
		return err
	}
	maps.Copy(n.OnCard, fresh)
	return nil
}
