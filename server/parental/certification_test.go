package parental

import "testing"

func TestMinAge(t *testing.T) {
	cases := []struct {
		name  string
		certs []Certification
		adult bool
		age   int
		known bool
	}{
		{"tous publics", []Certification{{"FR", "U"}, {"US", "G"}}, false, 0, true},
		{"le plus strict l'emporte", []Certification{{"FR", "U"}, {"DE", "16"}, {"US", "R"}}, false, 16, true},
		{"une série pour adultes", []Certification{{"US", "TV-MA"}}, false, 17, true},
		{"rien de connu", nil, false, 0, false},
		{"un sigle inconnu n'est pas tous publics", []Certification{{"US", "NR"}, {"FR", ""}}, false, 0, false},
		{"un autre pays sert de repli", []Certification{{"US", "NR"}, {"AU", "R18+"}, {"NL", "12"}}, false, 18, true},
		{"une lettre seule ne se devine pas", []Certification{{"IN", "A"}}, false, 0, false},
		{"les autres pays ne durcissent pas les quatre", []Certification{{"FR", "TP"}, {"KR", "19"}}, false, 0, true},
		{"fiche adulte de TMDB", []Certification{{"FR", "U"}}, true, 18, true},
	}
	for _, c := range cases {
		age, known := MinAge(c.certs, c.adult)
		if age != c.age || known != c.known {
			t.Errorf("%s : %d, %v, attendu %d, %v", c.name, age, known, c.age, c.known)
		}
	}
}
