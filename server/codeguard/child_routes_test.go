package codeguard

import (
	"os"
	"regexp"
	"testing"
)

// Une route ouverte à tout compte (RequireAuth) l'est aussi à un profil enfant
// (ADR 2026-12-18-fytroz-profil-enfant). Chacune dit donc ici comment elle
// tient la limite d'âge. Les autres gardes n'ont rien à dire :
// RequireVisibleMedia la vérifie, RefuseChild refuse, et RequirePermission
// aussi, puisqu'un profil enfant n'a aucun droit.
const (
	filters  = "filtre par parental.Limit dans le handler"
	ownData  = "ne rend que ce que le compte a lui-même fait, réglé ou écrit"
	noTitle  = "ne montre aucun titre"
	noReturn = "enregistre par identifiant, sans rien montrer du titre"
)

var childReviewed = map[string]string{
	"Me": ownData, "ChangePassword": ownData, "DeleteOwnAccount": ownData,
	"GetOTPStatus": ownData, "StartOTPSetup": ownData, "EnableOTP": ownData,
	"DisableOTP": ownData, "RegenerateOTPRecoveryCodes": ownData,
	"LookupDevicePairing": noTitle, "ApproveDevicePairing": noTitle, "DenyDevicePairing": noTitle,
	"CreateDeviceSession": noTitle, "ListMyDevices": ownData, "RevokeMyDevice": ownData,
	"SetMyAvatar": ownData, "UploadMyAvatarPhoto": ownData, "GetUserAvatar": noTitle,
	"GetNoticeSettings": ownData, "SaveNoticeSettings": ownData, "SetNoticeDevice": ownData,
	"SendNoticeSample": noTitle, "MarkNoticesRead": noReturn, "SaveLiveActivity": noTitle,
	"GetNoticeBell": "ses notifications ; chaque annonce d'un titre passe par parental.Limit avant d'être écrite (notices_library.go)",
	"GetPushKey":    noTitle, "SavePushSubscription": noTitle, "DeletePushSubscription": noTitle,
	"RenameMe": ownData, "SetProfilePin": ownData, "VerifyProfilePin": ownData,
	"GetPlaybackPreferences": ownData, "UpdatePlaybackPreferences": ownData,
	"GetMyScreenTime": ownData, "ListAccountLinks": ownData, "CreateAccountLink": ownData, "CreateLinkCode": ownData, "DeleteAccountLink": ownData,
	"ListSuggestedPeerServers": noTitle,
	"GetEmbyLink":              ownData, "LinkEmby": ownData, "UnlinkEmby": ownData, "SyncEmbyNow": ownData,

	"GetPendingAnnouncement": "mot de l'administrateur, adressé à tous les comptes", "MarkAnnouncementSeen": noTitle,
	"GetScanStatus": "avancement des analyses ; l'app n'en montre le détail que dans l'administration",

	"CreatePlaybackTicket": filters, "UpdatePlaybackTicket": filters,
	"Home": filters, "GetTonight": filters, "NextTonight": filters, "SetMyTonight": filters, "GetMovies": filters, "GetShows": filters, "ListLibraries": filters,
	"GetPersonDetails": filters, "GetCollectionDetails": filters, "SearchCollections": filters,
	"CompleteCollection":  "listAssistantFor répond non à un profil enfant",
	"GetLibraryTMDBIndex": filters, "GetLibraryShowEpisodes": filters, "ResolveMedia": filters,
	"GetMediaIdentities": "numéros TMDB seuls : ni titre, ni affiche",
	"GetCalendar":        filters, "FollowCalendarShow": noReturn, "UnfollowCalendarShow": noReturn,

	"ListWatchLists": filters, "GetWatchList": filters, "AddWatchListItem": filters, "ListWatchListSeasons": filters,
	"CreateWatchList": ownData, "UpdateWatchList": ownData, "DeleteWatchList": ownData,
	"RemoveWatchListItem": noReturn, "ArrangeWatchListItems": noReturn, "UndoWatchListBatch": noReturn,
	"CreateWatchListSection": ownData, "OrderWatchListSections": ownData, "RenameWatchListSection": ownData,
	"DeleteWatchListSection": ownData, "ListWatchListPeople": noTitle,
	"AddWatchListMember": noTitle, "RemoveWatchListMember": noTitle,
	"GetListAssistantAccess": "listAssistantFor répond non à un profil enfant",
	"AskListAssistant":       "listAssistantFor répond non à un profil enfant",
	"AskRecommendations":     "listAssistantFor répond non à un profil enfant",

	"ExportProgress": ownData, "ImportProgress": noReturn, "GetProgress": ownData, "UpdateProgress": noReturn,
	"GetProgressRevision": noTitle, "HideFromContinueWatching": noReturn, "SetMediaWatchedBatch": noReturn,
	"ReportPlayback": ownData, "GetPlaybackHandoff": ownData, "GetMyRemotePlaybacks": filters, "AttachPlaybackLogs": ownData,
	"GetMyPlaybackStats": ownData, "GetMyRetroStatus": ownData, "MarkMyRetroSeen": ownData,
	"GetMyRetro": "ses lectures ; le titre le plus vu du serveur, celui des autres, est vidé",

	"CreateWatchParty": filters, "PollWatchParty": filters, "JoinWatchParty": filters, "UpdateWatchParty": filters,
	"LeaveWatchParty": noTitle, "ListWatchPartyInvitees": filters, "InviteToWatchParty": noTitle,
	"PollWatchPartyInvites": filters, "DeclineWatchPartyInvite": noTitle,

	"PollRemoteInbox": ownData, "ListRemoteDevices": ownData, "GetRemoteDevice": ownData,
	"SendRemoteCommand": filters, "PublishRemoteState": ownData, "WaitRemoteDeviceState": ownData,
}

var openRoute = regexp.MustCompile(`handlers\.RequireAuth\((?:handlers\.NotifiesProgress\()?handlers\.(\w+)\)`)

func TestEveryOpenRouteSaysHowItHoldsTheChildLimit(t *testing.T) {
	source, err := os.ReadFile("../main.go")
	if err != nil {
		t.Fatal(err)
	}
	more, err := os.ReadFile("../notice_routes.go")
	if err != nil {
		t.Fatal(err)
	}
	source = append(source, more...)
	found := map[string]bool{}
	for _, match := range openRoute.FindAllStringSubmatch(string(source), -1) {
		found[match[1]] = true
		if childReviewed[match[1]] == "" {
			t.Errorf("%s est ouverte aux profils enfants sans dire ce qu'ils y voient : la filtrer "+
				"(parental.Limit), prendre RequireVisibleMedia ou RefuseChild, puis l'ajouter à childReviewed.", match[1])
		}
	}
	if len(found) < 50 {
		t.Fatalf("%d routes trouvées dans main.go : l'expression ne les reconnaît plus", len(found))
	}
	for name := range childReviewed {
		if !found[name] {
			t.Errorf("%s n'est plus une route ouverte : la retirer de childReviewed", name)
		}
	}
}
