package listassistant

import (
	"context"
	"errors"
	"io"
	"net/http"
	"strings"
	"testing"
	"time"
)

// La vraie cause de chaque échec (ADR
// 2026-12-17-fytroz-l-assistant-dit-la-vraie-cause). Chaque ligne est une
// réponse qu'un fournisseur fait réellement, ou la forme qu'il documente.

func providerClient(t *testing.T, id string, transport roundTrip) Client {
	t.Helper()
	p, ok := ParseProvider(id)
	if !ok {
		t.Fatalf("fournisseur %q inconnu", id)
	}
	c := Client{HTTP: &http.Client{Transport: transport}, Provider: p}
	if !p.Keyless() {
		c.Key, c.Model = secretKey, "un-modele"
	}
	return c
}

func answerWith(status int, header http.Header, body string) *http.Response {
	r := answer(status, body)
	r.Header = header
	return r
}

func TestEachProviderFailureIsNamedByItsRealCause(t *testing.T) {
	previous := downRetryAfter
	downRetryAfter = 0
	t.Cleanup(func() { downRetryAfter = previous })
	for _, c := range []struct {
		name     string
		provider string
		status   int
		header   http.Header
		body     string
		want     error
		detail   string // ce que Describe doit citer
	}{
		{"200 qui n'est pas du JSON", "gemini", 200, nil, `<html>Bad gateway</html>`, ErrBadAnswer, "HTTP 200"},
		{"200 sans choix", "groq", 200, nil, `{"id":"x","choices":[]}`, ErrBadAnswer, "no choices"},
		{"200 vide : le modèle a épuisé ses jetons à réfléchir", "gemini", 200, nil,
			`{"choices":[{"message":{"role":"assistant","content":null},"finish_reason":"length"}]}`, ErrBadAnswer, "finish_reason=length"},
		{"200 d'OpenRouter qui porte un 429", "openrouter", 200, nil,
			`{"error":{"code":429,"message":"Rate limit exceeded: free-models-per-day"}}`, ErrQuota, "free-models-per-day"},
		{"404 de modèle chez Gemini", "gemini", 404, nil,
			`[{"error":{"code":404,"message":"models/gemini-9 is not found for API version v1beta","status":"NOT_FOUND"}}]`, ErrModel, "HTTP 404 · models/gemini-9 is not found"},
		{"400 de modèle retiré chez Groq", "groq", 400, nil,
			`{"error":{"message":"The model llama-3.3-70b-versatile has been decommissioned","type":"invalid_request_error"}}`, ErrModel, "decommissioned"},
		{"400 de clé inconnue chez Gemini", "gemini", 400, nil,
			`[{"error":{"code":400,"message":"API key not valid. Please pass a valid API key.","status":"INVALID_ARGUMENT"}}]`, ErrInvalidKey, "API key not valid"},
		{"400 d'une demande trop longue", "groq", 400, nil,
			`{"error":{"message":"Please reduce the length of the messages or completion.","type":"invalid_request_error"}}`, ErrRejected, "reduce the length"},
		{"429 avec Retry-After", "gemini", 429, http.Header{"Retry-After": {"30"}},
			`[{"error":{"code":429,"message":"Resource has been exhausted","status":"RESOURCE_EXHAUSTED"}}]`, ErrQuota, "HTTP 429"},
		{"503 surchargé", "gemini", 503, nil,
			`{"error":{"code":503,"message":"The model is overloaded. Please try again later.","status":"UNAVAILABLE"}}`, ErrDown, "overloaded"},
		{"504 délai du fournisseur", "gemini", 504, nil, `{"error":{"code":504,"message":"Deadline expired"}}`, ErrTimeout, "HTTP 504"},
		// Pollinations ne laisse pas choisir de modèle, et ses erreurs le
		// citent : un 400 ou un 404 était lu « Modèle refusé ».
		{"400 de Pollinations qui cite son modèle", "pollinations", 400, nil,
			`{"error":"Bad Request","details":{"model":"openai-fast","message":"model returned an error"}}`, ErrRejected, "Bad Request"},
		// Mais un modèle qu'il ne trouve plus, lui qui le choisit seul, est sa
		// panne (le 2026-12-17, pour toute demande).
		{"404 de Pollinations", "pollinations", 404, nil, `{"error":"Model not found"}`, ErrDown, "HTTP 404"},
		{"400 de Pollinations dont le modèle par défaut est cassé", "pollinations", 400, nil,
			`{"success":false,"error":{"message":"Invalid model or alias: \"openai/gpt-6-luna:classic\". Must be a valid model name or alias.","code":"BAD_REQUEST"},"status":400}`,
			ErrDown, "Invalid model or alias"},
		{"413 de Pollinations : demande trop longue", "pollinations", 413, nil, `Prompt too long`, ErrRejected, "Prompt too long"},
		{"402 de Pollinations au-delà de sa limite", "pollinations", 402, http.Header{"Retry-After": {"45"}}, `{"error":"Payment Required"}`, ErrQuota, "HTTP 402"},
	} {
		t.Run(c.name, func(t *testing.T) {
			client := providerClient(t, c.provider, func(*http.Request) (*http.Response, error) {
				return answerWith(c.status, c.header, c.body), nil
			})
			_, err := client.Complete(context.Background(), []Message{{Role: "user", Content: "x"}}, false)
			if !errors.Is(err, c.want) {
				t.Fatalf("erreur = %v, veut %v", err, c.want)
			}
			if c.want != ErrModel && errors.Is(err, ErrModel) {
				t.Fatalf("%v : ce n'est pas le modèle", err)
			}
			if d := Describe(err); !strings.Contains(d, c.detail) {
				t.Fatalf("Describe = %q, veut %q", d, c.detail)
			}
			if strings.Contains(err.Error(), secretKey) {
				t.Fatalf("la clé est dans l'erreur : %v", err)
			}
		})
	}
}

// Un délai dépassé n'est pas une panne réseau : c'était l'erreur de Gemini
// le 2026-12-17, lue « vérifiez que le conteneur a accès à Internet ».
func TestATimeoutIsNotANetworkFailure(t *testing.T) {
	client := providerClient(t, "gemini", func(r *http.Request) (*http.Response, error) {
		<-r.Context().Done()
		return nil, r.Context().Err()
	})
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	_, err := client.Complete(ctx, []Message{{Role: "user", Content: "OK"}}, false)
	if !errors.Is(err, ErrTimeout) || errors.Is(err, ErrNetwork) || Cause(err) != CauseTimeout {
		t.Fatalf("délai : %v (%s), veut ErrTimeout", err, Cause(err))
	}
	if !strings.Contains(Describe(err), "no response after") {
		t.Fatalf("détail du délai = %q, veut où en était le fournisseur", Describe(err))
	}

	// Le délai tombe aussi pendant la lecture du corps.
	client = providerClient(t, "gemini", func(r *http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: 200, Body: io.NopCloser(blockingReader{r.Context()})}, nil
	})
	ctx2, cancel2 := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel2()
	if _, err := client.Complete(ctx2, []Message{{Role: "user", Content: "OK"}}, false); !errors.Is(err, ErrTimeout) ||
		!strings.Contains(Describe(err), "HTTP 200 received, body unfinished after") {
		t.Fatalf("délai pendant le corps : %v (%s), veut ErrTimeout détaillé", err, Describe(err))
	}

	client = providerClient(t, "gemini", func(*http.Request) (*http.Response, error) {
		return nil, errors.New("dial tcp: lookup generativelanguage.googleapis.com: no such host")
	})
	_, err = client.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, false)
	if !errors.Is(err, ErrNetwork) || !strings.Contains(Describe(err), "no such host") {
		t.Fatalf("DNS : %v, veut ErrNetwork avec sa cause", err)
	}

	// La personne partie : ce n'est l'échec de personne.
	client = providerClient(t, "gemini", func(r *http.Request) (*http.Response, error) {
		return nil, r.Context().Err()
	})
	cancelled, stop := context.WithCancel(context.Background())
	stop()
	_, err = client.Complete(cancelled, []Message{{Role: "user", Content: "OK"}}, false)
	if !errors.Is(err, context.Canceled) || errors.Is(err, ErrNetwork) {
		t.Fatalf("annulée : %v", err)
	}
}

type blockingReader struct{ ctx context.Context }

func (b blockingReader) Read([]byte) (int, error) {
	<-b.ctx.Done()
	return 0, b.ctx.Err()
}

// Gemini reçoit un effort de réflexion bas ; un modèle qui le refuse reçoit
// la demande sans lui.
func TestGeminiAsksForALowReasoningEffortAndDropsItWhenRefused(t *testing.T) {
	var bodies []string
	client := providerClient(t, "gemini", func(r *http.Request) (*http.Response, error) {
		data, _ := io.ReadAll(r.Body)
		bodies = append(bodies, string(data))
		if strings.Contains(string(data), "reasoning_effort") {
			return answer(400, `{"error":{"message":"Unknown name \"reasoning_effort\""}}`), nil
		}
		return answer(200, completion("OK")), nil
	})
	got, err := client.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, true)
	if err != nil || got != "OK" {
		t.Fatalf("Complete = %q, %v", got, err)
	}
	if len(bodies) != 2 || !strings.Contains(bodies[0], `"reasoning_effort":"low"`) || strings.Contains(bodies[1], "reasoning_effort") {
		t.Fatalf("requêtes = %v", bodies)
	}
	groqClient := providerClient(t, "groq", func(r *http.Request) (*http.Response, error) {
		data, _ := io.ReadAll(r.Body)
		if strings.Contains(string(data), "reasoning_effort") {
			t.Errorf("Groq ne reçoit pas d'effort : %s", data)
		}
		return answer(200, completion("OK")), nil
	})
	if _, err := groqClient.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, false); err != nil {
		t.Fatal(err)
	}
}

// Gemini ne reçoit plus de température, que Google déclare obsolète et sous
// laquelle ses modèles bouclaient jusqu'au délai, et sa réponse est bornée ;
// les autres gardent leur température basse.
func TestGeminiGetsNoTemperatureAndABoundedAnswer(t *testing.T) {
	var body string
	client := providerClient(t, "gemini", func(r *http.Request) (*http.Response, error) {
		data, _ := io.ReadAll(r.Body)
		body = string(data)
		return answer(200, completion("OK")), nil
	})
	if _, err := client.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, true); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(body, "temperature") || !strings.Contains(body, `"max_tokens":4096`) {
		t.Fatalf("Gemini reçoit %s", body)
	}
	groq := providerClient(t, "groq", func(r *http.Request) (*http.Response, error) {
		data, _ := io.ReadAll(r.Body)
		body = string(data)
		return answer(200, completion("OK")), nil
	})
	if _, err := groq.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, true); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(body, `"temperature":0.2`) || strings.Contains(body, "max_tokens") {
		t.Fatalf("Groq reçoit %s", body)
	}
}

// La chaîne garde l'échec de chaque service, et l'état de chacun dit sa
// vraie cause : un service trop lent n'est ni « au quota » ni « injoignable ».
func TestTheChainKeepsEveryFailureAndItsCause(t *testing.T) {
	clients, health, clock := chainOf(t, "gemini", "pollinations")
	var logged []string
	chain := Chain{Clients: clients, Health: health, OnFailure: func(c Client, err error) {
		logged = append(logged, c.Provider.ID+": "+Cause(err))
	}}
	slow := &Failure{Kind: ErrTimeout, Op: "POST /chat/completions"}
	refused := &Failure{Kind: ErrRejected, Op: "POST /openai", Status: 400, Detail: "Bad Request"}
	var called []string
	_, err := chain.Do(context.Background(), answers(&called, map[string]error{"gemini": slow, "pollinations": refused}))
	var chainErr *ChainError
	if !errors.As(err, &chainErr) || len(chainErr.Attempts) != 2 {
		t.Fatalf("erreur = %v, veut les deux échecs", err)
	}
	if chainErr.Attempts[0].Provider.ID != "gemini" || !errors.Is(chainErr.Attempts[0].Err, ErrTimeout) {
		t.Fatalf("premier échec = %+v", chainErr.Attempts[0])
	}
	if !errors.Is(err, ErrRejected) || errors.Is(err, ErrModel) {
		t.Fatalf("l'erreur se lit comme le dernier service : %v", err)
	}
	if len(logged) != 2 {
		t.Fatalf("journal = %v : chaque service essayé y est", logged)
	}
	if rest, ok := health.Resting(clients[0]); !ok || rest.Reason != RestTimeout {
		t.Fatalf("Gemini trop lent : repos %+v, %v", rest, ok)
	}
	if _, ok := health.Resting(clients[1]); ok {
		t.Fatal("une demande refusée ne met pas le service au repos")
	}
	if _, last := health.LastFailure(clients[1]); !errors.Is(last, ErrRejected) {
		t.Fatalf("dernier échec de Pollinations = %v", last)
	}

	// Tous au repos, sans quota : la réponse dit pourquoi, pas « quota ».
	health.Record(clients[1], &Failure{Kind: ErrInvalidKey, Status: 403})
	_, err = chain.Do(context.Background(), answers(&called, nil))
	if errors.Is(err, ErrQuota) || !errors.As(err, &chainErr) || !errors.Is(chainErr.Attempts[0].Err, ErrTimeout) {
		t.Fatalf("tous au repos : %v", err)
	}

	// Une réponse efface le dernier échec.
	clock.advance(time.Hour)
	if _, err := chain.Do(context.Background(), answers(&called, nil)); err != nil {
		t.Fatal(err)
	}
	if _, last := health.LastFailure(clients[0]); last != nil {
		t.Fatalf("dernier échec après une réponse = %v", last)
	}
}

// Un modèle surchargé se réessaie une fois : le pic de Gemini était
// passager. Deux 503 de suite restent une panne ; un service sans clé n'est
// jamais réessayé.
func TestAnOverloadedModelIsTriedOnceMore(t *testing.T) {
	previous := downRetryAfter
	downRetryAfter = 0
	t.Cleanup(func() { downRetryAfter = previous })
	overloaded := `{"error":{"code":503,"message":"This model is currently experiencing high demand."}}`

	calls := 0
	client := providerClient(t, "gemini", func(*http.Request) (*http.Response, error) {
		calls++
		if calls == 1 {
			return answer(503, overloaded), nil
		}
		return answer(200, completion("OK")), nil
	})
	if got, err := client.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, false); err != nil || got != "OK" || calls != 2 {
		t.Fatalf("Complete = %q, %v, %d appels", got, err, calls)
	}

	calls = 0
	client = providerClient(t, "gemini", func(*http.Request) (*http.Response, error) {
		calls++
		return answer(503, overloaded), nil
	})
	_, err := client.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, false)
	if !errors.Is(err, ErrDown) || calls != 2 || !strings.Contains(Describe(err), "high demand") {
		t.Fatalf("deux 503 : %v, %d appels", err, calls)
	}

	calls = 0
	client = providerClient(t, "pollinations", func(*http.Request) (*http.Response, error) {
		calls++
		return answer(503, `{"error":"Service Unavailable"}`), nil
	})
	if _, err := client.Complete(context.Background(), []Message{{Role: "user", Content: "OK"}}, false); !errors.Is(err, ErrDown) || calls != 1 {
		t.Fatalf("Pollinations : %v, %d appels", err, calls)
	}
}
