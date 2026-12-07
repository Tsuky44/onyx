package remotecast

import "testing"

func TestValidateKeepsOnlyWhatTheActionUses(t *testing.T) {
	cases := []struct {
		name string
		in   Command
		ok   bool
		want Command
	}{
		{"play", Command{Action: ActionPlay, MediaID: 4, Position: 30, FromStart: true, Track: "a1"}, true,
			Command{Action: ActionPlay, MediaID: 4, Position: 30, FromStart: true}},
		{"play without media", Command{Action: ActionPlay}, false, Command{}},
		{"play at a negative position", Command{Action: ActionPlay, MediaID: 4, Position: -1}, false, Command{}},
		{"pause drops a stray media", Command{Action: ActionPause, MediaID: 4}, true, Command{Action: ActionPause}},
		{"seek", Command{Action: ActionSeek, Position: 90}, true, Command{Action: ActionSeek, Position: 90}},
		{"seek past a week", Command{Action: ActionSeek, Position: maxPosition + 1}, false, Command{}},
		{"seek_by back", Command{Action: ActionSeekBy, Delta: -10}, true, Command{Action: ActionSeekBy, Delta: -10}},
		{"seek_by zero", Command{Action: ActionSeekBy}, false, Command{}},
		{"seek_by too far", Command{Action: ActionSeekBy, Delta: MaxSeekBy + 1}, false, Command{}},
		{"skip intro", Command{Action: ActionSkipIntro, Position: 3}, true, Command{Action: ActionSkipIntro}},
		{"next episode", Command{Action: ActionNextEpisode}, true, Command{Action: ActionNextEpisode}},
		{"previous episode", Command{Action: ActionPreviousEpisode}, true, Command{Action: ActionPreviousEpisode}},
		{"audio track", Command{Action: ActionSetAudio, Track: "audio:2"}, true, Command{Action: ActionSetAudio, Track: "audio:2"}},
		{"audio needs a track", Command{Action: ActionSetAudio}, false, Command{}},
		{"track with a space", Command{Action: ActionSetAudio, Track: "a 1"}, false, Command{}},
		{"subtitles off", Command{Action: ActionSetSubtitle}, true, Command{Action: ActionSetSubtitle}},
		{"answer next up", Command{Action: ActionAnswer, Prompt: PromptNextUp, Accept: true}, true,
			Command{Action: ActionAnswer, Prompt: PromptNextUp, Accept: true}},
		{"answer an unknown question", Command{Action: ActionAnswer, Prompt: "format_disk"}, false, Command{}},
		{"quality", Command{Action: ActionSetSetting, Setting: SettingQuality, Track: "1080p", MediaID: 4}, true,
			Command{Action: ActionSetSetting, Setting: SettingQuality, Track: "1080p"}},
		{"speed", Command{Action: ActionSetSetting, Setting: SettingSpeed, Track: "1.25"}, true,
			Command{Action: ActionSetSetting, Setting: SettingSpeed, Track: "1.25"}},
		{"setting needs a choice", Command{Action: ActionSetSetting, Setting: SettingSleep}, false, Command{}},
		{"unknown setting", Command{Action: ActionSetSetting, Setting: "volume", Track: "11"}, false, Command{}},
		{"unknown action", Command{Action: "shutdown"}, false, Command{}},
	}
	for _, c := range cases {
		got, err := Validate(c.in)
		if (err == nil) != c.ok {
			t.Errorf("%s: err = %v, want ok=%v", c.name, err, c.ok)
			continue
		}
		if c.ok && got != c.want {
			t.Errorf("%s: got %+v, want %+v", c.name, got, c.want)
		}
	}
}
